// Int8 neural-network accelerator.
// 8-lane MAC array, A/B/C scratchpads, SRAM DMA, MMIO + custom-instruction ports.
module nna_top #(
    parameter int unsigned SPAD_A_BYTES = 8192,
    parameter int unsigned SPAD_B_BYTES = 8192,
    parameter int unsigned SPAD_C_WORDS = 4096
) (
    input  logic        clk,
    input  logic        rst_n,

    input  logic        reg_req,
    input  logic        reg_we,
    input  logic [7:0]  reg_addr,
    input  logic [31:0] reg_wdata,
    output logic [31:0] reg_rdata,

    input  logic        nn_req,
    input  logic        nn_we,
    input  logic [7:0]  nn_addr,
    input  logic [31:0] nn_wdata,
    output logic [31:0] nn_rdata,
    output logic        nn_busy,

    output logic        mem_req,
    output logic        mem_we,
    output logic [31:0] mem_addr,
    output logic [31:0] mem_wdata,
    output logic [3:0]  mem_wstrb,
    input  logic        mem_ready,
    input  logic [31:0] mem_rdata
);
  localparam int unsigned MACS         = 8;
  localparam int unsigned TILE_K_MAX   = 32;

  logic [7:0]  spad_a [0:SPAD_A_BYTES-1];
  logic [7:0]  spad_b [0:SPAD_B_BYTES-1];
  logic [31:0] spad_c [0:SPAD_C_WORDS-1];

  logic [31:0] ctrl, cmd, dim_m, dim_n, dim_k;
  logic [31:0] a_addr, b_addr, c_addr, out_addr, bias_addr;
  logic [31:0] scale, shift, zp, flags;
  logic [31:0] dma_src, dma_dst, dma_len, dma_sel;
  logic [31:0] cycles, relu_addr, relu_len;
  logic        busy, done, err;

  assign nn_busy = busy;

  function automatic [31:0] read_reg(input logic [7:0] addr);
    unique case (addr)
      8'h00: read_reg = 32'h4E4E_4131;
      8'h04: read_reg = ctrl;
      8'h08: read_reg = {29'h0, err, done, busy};
      8'h0C: read_reg = cmd;
      8'h10: read_reg = dim_m;
      8'h14: read_reg = dim_n;
      8'h18: read_reg = dim_k;
      8'h1C: read_reg = a_addr;
      8'h20: read_reg = b_addr;
      8'h24: read_reg = c_addr;
      8'h28: read_reg = out_addr;
      8'h2C: read_reg = bias_addr;
      8'h30: read_reg = scale;
      8'h34: read_reg = shift;
      8'h38: read_reg = zp;
      8'h3C: read_reg = flags;
      8'h40: read_reg = dma_src;
      8'h44: read_reg = dma_dst;
      8'h48: read_reg = dma_len;
      8'h4C: read_reg = dma_sel;
      8'h50: read_reg = cycles;
      8'h54: read_reg = relu_addr;
      8'h58: read_reg = relu_len;
      default: read_reg = 32'h0;
    endcase
  endfunction

  assign reg_rdata = read_reg(reg_addr);
  assign nn_rdata  = read_reg(nn_addr);

  logic        wr_en;
  logic [7:0]  wr_addr;
  logic [31:0] wr_data;
  always_comb begin
    wr_en   = 1'b0;
    wr_addr = 8'h0;
    wr_data = 32'h0;
    if (nn_req && nn_we) begin
      wr_en = 1'b1; wr_addr = nn_addr; wr_data = nn_wdata;
    end else if (reg_req && reg_we) begin
      wr_en = 1'b1; wr_addr = reg_addr; wr_data = reg_wdata;
    end
  end

  typedef enum logic [4:0] {
    S_IDLE,
    S_DMA_A, S_DMA_B, S_COMPUTE, S_STORE_C,
    S_RQ_ACC, S_RQ_BIAS, S_RQ_WR,
    S_RELU_RD, S_RELU_WR,
    S_DMA_IN, S_DMA_OUT,
    S_DONE
  } state_t;
  state_t state;

  logic [31:0] k0, tk;
  logic [31:0] dma_row, dma_col, dma_i;
  logic [31:0] ci, cj, ck, acc;
  logic        first_tile;
  logic [31:0] cycle_cnt;
  logic [31:0] rq_i, rq_acc, rq_bias;
  logic [31:0] elem;
  logic [7:0]  relu_q;
  logic        go;

  logic [31:0] tile_k_calc;
  always_comb begin
    tile_k_calc = TILE_K_MAX;
    if (dim_n != 32'h0 && (SPAD_B_BYTES / dim_n) < tile_k_calc)
      tile_k_calc = SPAD_B_BYTES / dim_n;
    if (dim_m != 32'h0 && (SPAD_A_BYTES / dim_m) < tile_k_calc)
      tile_k_calc = SPAD_A_BYTES / dim_m;
    if (tile_k_calc == 32'h0) tile_k_calc = 32'd1;
  end

  logic signed [7:0] mac_a [0:MACS-1];
  logic signed [7:0] mac_b [0:MACS-1];
  logic signed [31:0] mac_sum;
  integer mi;
  always_comb begin
    mac_sum = 32'sd0;
    for (mi = 0; mi < MACS; mi = mi + 1) begin
      mac_a[mi] = 8'sd0;
      mac_b[mi] = 8'sd0;
      if (state == S_COMPUTE && (ck + mi) < tk) begin
        mac_a[mi] = spad_a[ci * tk + ck + mi];
        mac_b[mi] = spad_b[(ck + mi) * dim_n + cj];
      end
      mac_sum = mac_sum + mac_a[mi] * mac_b[mi];
    end
  end

  logic [7:0] rd_byte;
  assign rd_byte = mem_rdata[8*mem_addr[1:0] +: 8];

  function automatic [7:0] requant_i8(
      input logic [31:0] acc_v,
      input logic [31:0] bias_v,
      input logic [31:0] scale_v,
      input logic [31:0] shift_v,
      input logic [31:0] zp_v,
      input logic        relu_v
  );
    logic signed [63:0] prod;
    logic signed [31:0] val;
    logic signed [31:0] rnd;
    prod = $signed(acc_v + bias_v) * $signed(scale_v);
    if (shift_v != 0) begin
      rnd = 32'sd1 <<< (shift_v - 1);
      val = (prod + rnd) >>> shift_v;
    end else begin
      val = prod[31:0];
    end
    val = val + $signed({{24{zp_v[7]}}, zp_v[7:0]});
    if (val > 127) val = 127;
    if (val < -128) val = -128;
    if (relu_v && val < $signed({{24{zp_v[7]}}, zp_v[7:0]}))
      val = $signed({{24{zp_v[7]}}, zp_v[7:0]});
    requant_i8 = val[7:0];
  endfunction

  logic [7:0] rq_byte;
  assign rq_byte = requant_i8(rq_acc, rq_bias, scale, shift, zp, flags[0]);

  logic [7:0] relu_out;
  always_comb begin
    if ($signed(relu_q) < $signed(zp[7:0])) relu_out = zp[7:0];
    else relu_out = relu_q;
  end

  always_comb begin
    mem_req   = 1'b0;
    mem_we    = 1'b0;
    mem_addr  = 32'h0;
    mem_wdata = 32'h0;
    mem_wstrb = 4'h0;
    unique case (state)
      S_DMA_A: begin
        mem_req  = 1'b1;
        mem_addr = a_addr + dma_row * dim_k + k0 + dma_col;
      end
      S_DMA_B: begin
        mem_req  = 1'b1;
        mem_addr = b_addr + (k0 + dma_row) * dim_n + dma_col;
      end
      S_STORE_C: begin
        mem_req   = 1'b1;
        mem_we    = 1'b1;
        mem_addr  = c_addr + (dma_i << 2);
        mem_wdata = spad_c[dma_i];
        mem_wstrb = 4'hF;
      end
      S_RQ_ACC: begin
        mem_req  = 1'b1;
        mem_addr = c_addr + (rq_i << 2);
      end
      S_RQ_BIAS: begin
        mem_req  = 1'b1;
        mem_addr = bias_addr + ((rq_i % dim_n) << 2);
      end
      S_RQ_WR: begin
        mem_req   = 1'b1;
        mem_we    = 1'b1;
        mem_addr  = out_addr + rq_i;
        mem_wdata = {4{rq_byte}};
        mem_wstrb = 4'b0001 << mem_addr[1:0];
      end
      S_RELU_RD: begin
        mem_req  = 1'b1;
        mem_addr = relu_addr + elem;
      end
      S_RELU_WR: begin
        mem_req   = 1'b1;
        mem_we    = 1'b1;
        mem_addr  = relu_addr + elem;
        mem_wdata = {4{relu_out}};
        mem_wstrb = 4'b0001 << mem_addr[1:0];
      end
      S_DMA_IN: begin
        mem_req  = 1'b1;
        mem_addr = dma_src + dma_i;
      end
      S_DMA_OUT: begin
        mem_req  = 1'b1;
        mem_we   = 1'b1;
        mem_addr = dma_dst + dma_i;
        unique case (dma_sel[1:0])
          2'd0: mem_wdata = {4{spad_a[dma_src + dma_i]}};
          2'd1: mem_wdata = {4{spad_b[dma_src + dma_i]}};
          default: mem_wdata = spad_c[(dma_src + dma_i) >> 2];
        endcase
        if (dma_sel[1:0] == 2'd2) mem_wstrb = 4'hF;
        else mem_wstrb = 4'b0001 << mem_addr[1:0];
      end
      default: ;
    endcase
  end

  integer si;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ctrl <= 32'h0; cmd <= 32'h0;
      dim_m <= 32'h0; dim_n <= 32'h0; dim_k <= 32'h0;
      a_addr <= 32'h0; b_addr <= 32'h0; c_addr <= 32'h0;
      out_addr <= 32'h0; bias_addr <= 32'h0;
      scale <= 32'd1; shift <= 32'h0; zp <= 32'h0; flags <= 32'h0;
      dma_src <= 32'h0; dma_dst <= 32'h0; dma_len <= 32'h0; dma_sel <= 32'h0;
      cycles <= 32'h0; relu_addr <= 32'h0; relu_len <= 32'h0;
      busy <= 1'b0; done <= 1'b0; err <= 1'b0;
      state <= S_IDLE; go <= 1'b0;
      k0 <= 32'h0; tk <= 32'h0;
      dma_row <= 32'h0; dma_col <= 32'h0; dma_i <= 32'h0;
      ci <= 32'h0; cj <= 32'h0; ck <= 32'h0; acc <= 32'h0;
      first_tile <= 1'b1; cycle_cnt <= 32'h0;
      rq_i <= 32'h0; rq_acc <= 32'h0; rq_bias <= 32'h0;
      elem <= 32'h0; relu_q <= 8'h0;
    end else begin
      go <= 1'b0;
      if (busy) cycle_cnt <= cycle_cnt + 32'd1;

      if (wr_en && !busy) begin
        unique case (wr_addr)
          8'h04: begin
            ctrl <= wr_data;
            if (wr_data[0]) begin
              go   <= 1'b1;
              busy <= 1'b1;
              done <= 1'b0;
            end
            if (wr_data[2]) begin
              busy <= 1'b0; done <= 1'b0; err <= 1'b0; state <= S_IDLE;
            end
          end
          8'h0C: cmd <= wr_data;
          8'h10: dim_m <= wr_data;
          8'h14: dim_n <= wr_data;
          8'h18: dim_k <= wr_data;
          8'h1C: a_addr <= wr_data;
          8'h20: b_addr <= wr_data;
          8'h24: c_addr <= wr_data;
          8'h28: out_addr <= wr_data;
          8'h2C: bias_addr <= wr_data;
          8'h30: scale <= wr_data;
          8'h34: shift <= wr_data;
          8'h38: zp <= wr_data;
          8'h3C: flags <= wr_data;
          8'h40: dma_src <= wr_data;
          8'h44: dma_dst <= wr_data;
          8'h48: dma_len <= wr_data;
          8'h4C: dma_sel <= wr_data;
          8'h54: relu_addr <= wr_data;
          8'h58: relu_len <= wr_data;
          default: ;
        endcase
      end

      unique case (state)
        S_IDLE: begin
          if (go) begin
            busy <= 1'b1;
            done <= 1'b0;
            err  <= 1'b0;
            cycle_cnt <= 32'h0;
            k0 <= 32'h0;
            first_tile <= 1'b1;
            dma_row <= 32'h0; dma_col <= 32'h0; dma_i <= 32'h0;
            ci <= 32'h0; cj <= 32'h0; ck <= 32'h0; acc <= 32'h0;
            rq_i <= 32'h0; elem <= 32'h0;
            unique case (cmd)
              32'd1: begin
                if (dim_m == 0 || dim_n == 0 || dim_k == 0 ||
                    dim_m > 32'd256 || dim_n > 32'd256 || dim_k > 32'd1024 ||
                    (dim_m * dim_n) > SPAD_C_WORDS) begin
                  err <= 1'b1; busy <= 1'b0; done <= 1'b1;
                end else begin
                  tk <= (tile_k_calc < dim_k) ? tile_k_calc : dim_k;
                  state <= S_DMA_A;
                end
              end
              32'd2: state <= S_RELU_RD;
              32'd3: state <= S_RQ_ACC;
              32'd4: state <= S_DMA_IN;
              32'd5: state <= S_DMA_OUT;
              32'd6: begin
                state <= S_DONE;
              end
              default: begin
                err <= 1'b1; busy <= 1'b0; done <= 1'b1;
              end
            endcase
          end
        end

        S_DMA_A: if (mem_ready) begin
          spad_a[dma_row * tk + dma_col] <= rd_byte;
          if (dma_col + 32'd1 == tk) begin
            dma_col <= 32'h0;
            if (dma_row + 32'd1 == dim_m) begin
              dma_row <= 32'h0;
              state <= S_DMA_B;
            end else dma_row <= dma_row + 32'd1;
          end else dma_col <= dma_col + 32'd1;
        end

        S_DMA_B: if (mem_ready) begin
          spad_b[dma_row * dim_n + dma_col] <= rd_byte;
          if (dma_col + 32'd1 == dim_n) begin
            dma_col <= 32'h0;
            if (dma_row + 32'd1 == tk) begin
              dma_row <= 32'h0;
              ci <= 32'h0; cj <= 32'h0; ck <= 32'h0; acc <= 32'h0;
              state <= S_COMPUTE;
            end else dma_row <= dma_row + 32'd1;
          end else dma_col <= dma_col + 32'd1;
        end

        S_COMPUTE: begin
          if (ck + MACS >= tk) begin
            if (first_tile) spad_c[ci * dim_n + cj] <= acc + mac_sum;
            else spad_c[ci * dim_n + cj] <= spad_c[ci * dim_n + cj] + acc + mac_sum;
            acc <= 32'h0;
            ck  <= 32'h0;
            if (cj + 32'd1 == dim_n) begin
              cj <= 32'h0;
              if (ci + 32'd1 == dim_m) begin
                if (k0 + tk >= dim_k) begin
                  dma_i <= 32'h0;
                  state <= S_STORE_C;
                end else begin
                  k0 <= k0 + tk;
                  first_tile <= 1'b0;
                  if ((dim_k - (k0 + tk)) < tile_k_calc) tk <= dim_k - (k0 + tk);
                  else tk <= tile_k_calc;
                  dma_row <= 32'h0; dma_col <= 32'h0;
                  state <= S_DMA_A;
                end
              end else ci <= ci + 32'd1;
            end else cj <= cj + 32'd1;
          end else begin
            acc <= acc + mac_sum;
            ck  <= ck + MACS;
          end
        end

        S_STORE_C: if (mem_ready) begin
          if (dma_i + 32'd1 == dim_m * dim_n) state <= S_DONE;
          else dma_i <= dma_i + 32'd1;
        end

        S_RQ_ACC: if (mem_ready) begin
          rq_acc <= mem_rdata;
          if (bias_addr != 32'h0) state <= S_RQ_BIAS;
          else begin
            rq_bias <= 32'h0;
            state <= S_RQ_WR;
          end
        end

        S_RQ_BIAS: if (mem_ready) begin
          rq_bias <= mem_rdata;
          state <= S_RQ_WR;
        end

        S_RQ_WR: if (mem_ready) begin
          if (rq_i + 32'd1 == dim_m * dim_n) state <= S_DONE;
          else begin
            rq_i <= rq_i + 32'd1;
            state <= S_RQ_ACC;
          end
        end

        S_RELU_RD: if (mem_ready) begin
          relu_q <= rd_byte;
          state <= S_RELU_WR;
        end

        S_RELU_WR: if (mem_ready) begin
          if (elem + 32'd1 == relu_len) state <= S_DONE;
          else begin
            elem <= elem + 32'd1;
            state <= S_RELU_RD;
          end
        end

        S_DMA_IN: if (mem_ready) begin
          unique case (dma_sel[1:0])
            2'd0: if (dma_dst + dma_i < SPAD_A_BYTES) spad_a[dma_dst + dma_i] <= rd_byte;
            2'd1: if (dma_dst + dma_i < SPAD_B_BYTES) spad_b[dma_dst + dma_i] <= rd_byte;
            default: ;
          endcase
          if (dma_i + 32'd1 == dma_len) state <= S_DONE;
          else dma_i <= dma_i + 32'd1;
        end

        S_DMA_OUT: if (mem_ready) begin
          if (dma_i + 32'd1 == dma_len) state <= S_DONE;
          else dma_i <= dma_i + 32'd1;
        end

        S_DONE: begin
          busy <= 1'b0;
          done <= 1'b1;
          cycles <= cycle_cnt;
          state <= S_IDLE;
        end

        default: state <= S_IDLE;
      endcase
    end
  end
endmodule

// RV32M: combinational multiply and a 32-cycle restoring divider.
module muldiv (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        start,
    input  logic [2:0]  op,
    input  logic [31:0] a,
    input  logic [31:0] b,
    output logic        busy,
    output logic        done,
    output logic [31:0] result
);
  logic signed [32:0] a_s33, b_s33;
  logic [63:0] mul_ss, mul_su, mul_uu;
  logic [31:0] mul_result;

  assign a_s33 = {a[31], a};
  assign b_s33 = {b[31], b};
  assign mul_ss = $signed(a_s33) * $signed(b_s33);
  assign mul_su = $signed(a_s33) * $signed({1'b0, b});
  assign mul_uu = {32'h0, a} * {32'h0, b};

  always_comb begin
    unique case (op)
      3'b000:  mul_result = mul_ss[31:0];
      3'b001:  mul_result = mul_ss[63:32];
      3'b010:  mul_result = mul_su[63:32];
      3'b011:  mul_result = mul_uu[63:32];
      default: mul_result = 32'h0;
    endcase
  end

  function automatic [31:0] abs32(input logic [31:0] x);
    abs32 = x[31] ? ((~x) + 32'd1) : x;
  endfunction

  logic        running;
  logic [5:0]  step;
  logic [2:0]  op_q;
  logic [31:0] a_q, b_q;
  logic [31:0] dvd, dvs, quot, rem;
  logic        neg_q, neg_r;
  logic        special;
  logic [31:0] special_res;
  logic [31:0] div_result;
  logic        div_done;

  wire is_div_op = op[2];
  wire start_div = start && is_div_op && !running && !div_done;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      running     <= 1'b0;
      step        <= 6'd0;
      op_q        <= 3'd0;
      a_q         <= 32'h0;
      b_q         <= 32'h0;
      dvd         <= 32'h0;
      dvs         <= 32'h0;
      quot        <= 32'h0;
      rem         <= 32'h0;
      neg_q       <= 1'b0;
      neg_r       <= 1'b0;
      special     <= 1'b0;
      special_res <= 32'h0;
      div_result  <= 32'h0;
      div_done    <= 1'b0;
    end else begin
      if (div_done && !start) begin
        div_done <= 1'b0;
      end

      if (start_div) begin
        op_q    <= op;
        a_q     <= a;
        b_q     <= b;
        quot    <= 32'h0;
        rem     <= 32'h0;
        step    <= 6'd0;
        running <= 1'b1;
        div_done <= 1'b0;
        special <= 1'b0;

        if (b == 32'h0) begin
          special <= 1'b1;
          running <= 1'b0;
          div_done <= 1'b1;
          if (op == 3'b100 || op == 3'b101) special_res <= 32'hFFFF_FFFF;
          else special_res <= a;
        end else if ((op == 3'b100 || op == 3'b110) &&
                     a == 32'h8000_0000 && b == 32'hFFFF_FFFF) begin
          special <= 1'b1;
          running <= 1'b0;
          div_done <= 1'b1;
          special_res <= (op == 3'b100) ? 32'h8000_0000 : 32'h0;
        end else if (op == 3'b100 || op == 3'b110) begin
          dvd   <= abs32(a);
          dvs   <= abs32(b);
          neg_q <= a[31] ^ b[31];
          neg_r <= a[31];
        end else begin
          dvd   <= a;
          dvs   <= b;
          neg_q <= 1'b0;
          neg_r <= 1'b0;
        end
      end else if (running) begin
        logic [31:0] rem_shift;
        rem_shift = {rem[30:0], dvd[31]};
        dvd <= {dvd[30:0], 1'b0};
        if (rem_shift >= dvs) begin
          rem  <= rem_shift - dvs;
          quot <= {quot[30:0], 1'b1};
        end else begin
          rem  <= rem_shift;
          quot <= {quot[30:0], 1'b0};
        end
        step <= step + 6'd1;
        if (step == 6'd31) begin
          running  <= 1'b0;
          div_done <= 1'b1;
        end
      end

      if (div_done && special) begin
        div_result <= special_res;
      end else if (!running && div_done && !special) begin
        if (op_q == 3'b100 || op_q == 3'b101)
          div_result <= neg_q ? ((~quot) + 32'd1) : quot;
        else
          div_result <= neg_r ? ((~rem) + 32'd1) : rem;
      end
    end
  end

  // The last restoring step updates quot/rem on the same edge that clears running.
  // Sign correction uses those registered values on the following combinational read
  // after div_done is set; apply sign combinationally from quot/rem.
  logic [31:0] quot_s, rem_s;
  assign quot_s = neg_q ? ((~quot) + 32'd1) : quot;
  assign rem_s  = neg_r ? ((~rem) + 32'd1) : rem;

  always_comb begin
    if (!is_div_op) begin
      busy   = 1'b0;
      done   = 1'b1;
      result = mul_result;
    end else begin
      busy = running || start_div;
      done = div_done;
      if (special) result = special_res;
      else if (op_q[1:0] == 2'b00 || op_q[1:0] == 2'b01) result = quot_s; // DIV / DIVU
      else result = rem_s;
    end
  end
endmodule

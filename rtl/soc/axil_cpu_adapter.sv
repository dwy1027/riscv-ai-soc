// Convert the core's simple data port into an AXI4-Lite master.
module axil_cpu_adapter (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        dmem_req,
    input  logic        dmem_we,
    input  logic [31:0] dmem_addr,
    input  logic [31:0] dmem_wdata,
    input  logic [3:0]  dmem_wstrb,
    output logic        dmem_ready,
    output logic [31:0] dmem_rdata,

    output logic [31:0] awaddr,
    output logic        awvalid,
    input  logic        awready,
    output logic [31:0] wdata,
    output logic [3:0]  wstrb,
    output logic        wvalid,
    input  logic        wready,
    input  logic [1:0]  bresp,
    input  logic        bvalid,
    output logic        bready,
    output logic [31:0] araddr,
    output logic        arvalid,
    input  logic        arready,
    input  logic [31:0] rdata,
    input  logic [1:0]  rresp,
    input  logic        rvalid,
    output logic        rready
);
  typedef enum logic [2:0] {IDLE, WR, WR_RESP, RD, RD_RESP, DONE} st_t;
  st_t st;
  logic [31:0] addr_q, wdata_q, rdata_q;
  logic [3:0]  wstrb_q;
  logic        we_q;

  assign awaddr  = addr_q;
  assign wdata   = wdata_q;
  assign wstrb   = wstrb_q;
  assign araddr  = addr_q;
  assign awvalid = (st == WR);
  assign wvalid  = (st == WR);
  assign bready  = (st == WR_RESP);
  assign arvalid = (st == RD);
  assign rready  = (st == RD_RESP);
  assign dmem_ready = (st == DONE);
  assign dmem_rdata = rdata_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st <= IDLE;
      addr_q <= 32'h0;
      wdata_q <= 32'h0;
      wstrb_q <= 4'h0;
      we_q <= 1'b0;
      rdata_q <= 32'h0;
    end else begin
      unique case (st)
        IDLE: if (dmem_req) begin
          addr_q  <= dmem_addr;
          wdata_q <= dmem_wdata;
          wstrb_q <= dmem_wstrb;
          we_q    <= dmem_we;
          st      <= dmem_we ? WR : RD;
        end
        WR: if (awready && wready) st <= WR_RESP;
        WR_RESP: if (bvalid) st <= DONE;
        RD: if (arready) st <= RD_RESP;
        RD_RESP: if (rvalid) begin
          rdata_q <= rdata;
          st <= DONE;
        end
        DONE: st <= IDLE;
        default: st <= IDLE;
      endcase
    end
  end
endmodule

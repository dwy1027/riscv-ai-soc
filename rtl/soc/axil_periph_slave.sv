// AXI4-Lite slave wrapper around a simple req/we peripheral port.
module axil_periph_slave (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [31:0] awaddr,
    input  logic        awvalid,
    output logic        awready,
    input  logic [31:0] wdata,
    input  logic [3:0]  wstrb,
    input  logic        wvalid,
    output logic        wready,
    output logic [1:0]  bresp,
    output logic        bvalid,
    input  logic        bready,
    input  logic [31:0] araddr,
    input  logic        arvalid,
    output logic        arready,
    output logic [31:0] rdata,
    output logic [1:0]  rresp,
    output logic        rvalid,
    input  logic        rready,

    output logic        p_req,
    output logic        p_we,
    output logic [31:0] p_addr,
    output logic [31:0] p_wdata,
    output logic [3:0]  p_wstrb,
    input  logic [31:0] p_rdata
);
  logic        bvalid_q, rvalid_q;
  logic [31:0] rdata_q;

  assign awready = !bvalid_q;
  assign wready  = !bvalid_q;
  assign arready = !rvalid_q;
  assign bvalid  = bvalid_q;
  assign rvalid  = rvalid_q;
  assign bresp   = 2'b00;
  assign rresp   = 2'b00;
  assign rdata   = rdata_q;

  assign p_req   = (awvalid && wvalid && awready) || (arvalid && arready);
  assign p_we    = (awvalid && wvalid && awready);
  assign p_addr  = p_we ? awaddr : araddr;
  assign p_wdata = wdata;
  assign p_wstrb = wstrb;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      bvalid_q <= 1'b0;
      rvalid_q <= 1'b0;
      rdata_q  <= 32'h0;
    end else begin
      if (awvalid && wvalid && awready) bvalid_q <= 1'b1;
      else if (bvalid_q && bready) bvalid_q <= 1'b0;

      if (arvalid && arready) begin
        rvalid_q <= 1'b1;
        rdata_q  <= p_rdata;
      end else if (rvalid_q && rready) begin
        rvalid_q <= 1'b0;
      end
    end
  end
endmodule

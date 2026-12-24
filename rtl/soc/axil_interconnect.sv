// Small AXI4-Lite fabric: one master, five slaves.
// Ports are flattened (no unpacked arrays) so Yosys 0.33 can parse the SoC.
module axil_interconnect (
    input  logic        clk,
    input  logic        rst_n,

    input  logic [31:0] m_awaddr,
    input  logic        m_awvalid,
    output logic        m_awready,
    input  logic [31:0] m_wdata,
    input  logic [3:0]  m_wstrb,
    input  logic        m_wvalid,
    output logic        m_wready,
    output logic [1:0]  m_bresp,
    output logic        m_bvalid,
    input  logic        m_bready,
    input  logic [31:0] m_araddr,
    input  logic        m_arvalid,
    output logic        m_arready,
    output logic [31:0] m_rdata,
    output logic [1:0]  m_rresp,
    output logic        m_rvalid,
    input  logic        m_rready,

    output logic [31:0] s0_awaddr, s1_awaddr, s2_awaddr, s3_awaddr, s4_awaddr,
    output logic        s0_awvalid, s1_awvalid, s2_awvalid, s3_awvalid, s4_awvalid,
    input  logic        s0_awready, s1_awready, s2_awready, s3_awready, s4_awready,
    output logic [31:0] s0_wdata, s1_wdata, s2_wdata, s3_wdata, s4_wdata,
    output logic [3:0]  s0_wstrb, s1_wstrb, s2_wstrb, s3_wstrb, s4_wstrb,
    output logic        s0_wvalid, s1_wvalid, s2_wvalid, s3_wvalid, s4_wvalid,
    input  logic        s0_wready, s1_wready, s2_wready, s3_wready, s4_wready,
    input  logic [1:0]  s0_bresp, s1_bresp, s2_bresp, s3_bresp, s4_bresp,
    input  logic        s0_bvalid, s1_bvalid, s2_bvalid, s3_bvalid, s4_bvalid,
    output logic        s0_bready, s1_bready, s2_bready, s3_bready, s4_bready,
    output logic [31:0] s0_araddr, s1_araddr, s2_araddr, s3_araddr, s4_araddr,
    output logic        s0_arvalid, s1_arvalid, s2_arvalid, s3_arvalid, s4_arvalid,
    input  logic        s0_arready, s1_arready, s2_arready, s3_arready, s4_arready,
    input  logic [31:0] s0_rdata, s1_rdata, s2_rdata, s3_rdata, s4_rdata,
    input  logic [1:0]  s0_rresp, s1_rresp, s2_rresp, s3_rresp, s4_rresp,
    input  logic        s0_rvalid, s1_rvalid, s2_rvalid, s3_rvalid, s4_rvalid,
    output logic        s0_rready, s1_rready, s2_rready, s3_rready, s4_rready
);
  function automatic [2:0] decode(input logic [31:0] addr);
    if (addr[31:28] == 4'h0) decode = 3'd0;
    else if (addr[31:12] == 20'h10000) decode = 3'd1;
    else if (addr[31:12] == 20'h10001) decode = 3'd2;
    else if (addr[31:12] == 20'h10002) decode = 3'd3;
    else if (addr[31:28] == 4'h2) decode = 3'd4;
    else decode = 3'd0;
  endfunction

  logic [2:0] wsel, rsel, wsel_q, rsel_q;
  logic       wbusy, rbusy;

  logic [31:0] s_awaddr [0:4];
  logic        s_awvalid[0:4];
  logic        s_awready[0:4];
  logic [31:0] s_wdata  [0:4];
  logic [3:0]  s_wstrb  [0:4];
  logic        s_wvalid [0:4];
  logic        s_wready [0:4];
  logic [1:0]  s_bresp  [0:4];
  logic        s_bvalid [0:4];
  logic        s_bready [0:4];
  logic [31:0] s_araddr [0:4];
  logic        s_arvalid[0:4];
  logic        s_arready[0:4];
  logic [31:0] s_rdata  [0:4];
  logic [1:0]  s_rresp  [0:4];
  logic        s_rvalid [0:4];
  logic        s_rready [0:4];

  assign wsel = decode(m_awaddr);
  assign rsel = decode(m_araddr);

  assign s_awready[0] = s0_awready; assign s_awready[1] = s1_awready;
  assign s_awready[2] = s2_awready; assign s_awready[3] = s3_awready;
  assign s_awready[4] = s4_awready;
  assign s_wready[0] = s0_wready; assign s_wready[1] = s1_wready;
  assign s_wready[2] = s2_wready; assign s_wready[3] = s3_wready;
  assign s_wready[4] = s4_wready;
  assign s_bresp[0] = s0_bresp; assign s_bresp[1] = s1_bresp;
  assign s_bresp[2] = s2_bresp; assign s_bresp[3] = s3_bresp;
  assign s_bresp[4] = s4_bresp;
  assign s_bvalid[0] = s0_bvalid; assign s_bvalid[1] = s1_bvalid;
  assign s_bvalid[2] = s2_bvalid; assign s_bvalid[3] = s3_bvalid;
  assign s_bvalid[4] = s4_bvalid;
  assign s_arready[0] = s0_arready; assign s_arready[1] = s1_arready;
  assign s_arready[2] = s2_arready; assign s_arready[3] = s3_arready;
  assign s_arready[4] = s4_arready;
  assign s_rdata[0] = s0_rdata; assign s_rdata[1] = s1_rdata;
  assign s_rdata[2] = s2_rdata; assign s_rdata[3] = s3_rdata;
  assign s_rdata[4] = s4_rdata;
  assign s_rresp[0] = s0_rresp; assign s_rresp[1] = s1_rresp;
  assign s_rresp[2] = s2_rresp; assign s_rresp[3] = s3_rresp;
  assign s_rresp[4] = s4_rresp;
  assign s_rvalid[0] = s0_rvalid; assign s_rvalid[1] = s1_rvalid;
  assign s_rvalid[2] = s2_rvalid; assign s_rvalid[3] = s3_rvalid;
  assign s_rvalid[4] = s4_rvalid;

  assign s0_awaddr = s_awaddr[0]; assign s1_awaddr = s_awaddr[1];
  assign s2_awaddr = s_awaddr[2]; assign s3_awaddr = s_awaddr[3];
  assign s4_awaddr = s_awaddr[4];
  assign s0_awvalid = s_awvalid[0]; assign s1_awvalid = s_awvalid[1];
  assign s2_awvalid = s_awvalid[2]; assign s3_awvalid = s_awvalid[3];
  assign s4_awvalid = s_awvalid[4];
  assign s0_wdata = s_wdata[0]; assign s1_wdata = s_wdata[1];
  assign s2_wdata = s_wdata[2]; assign s3_wdata = s_wdata[3];
  assign s4_wdata = s_wdata[4];
  assign s0_wstrb = s_wstrb[0]; assign s1_wstrb = s_wstrb[1];
  assign s2_wstrb = s_wstrb[2]; assign s3_wstrb = s_wstrb[3];
  assign s4_wstrb = s_wstrb[4];
  assign s0_wvalid = s_wvalid[0]; assign s1_wvalid = s_wvalid[1];
  assign s2_wvalid = s_wvalid[2]; assign s3_wvalid = s_wvalid[3];
  assign s4_wvalid = s_wvalid[4];
  assign s0_bready = s_bready[0]; assign s1_bready = s_bready[1];
  assign s2_bready = s_bready[2]; assign s3_bready = s_bready[3];
  assign s4_bready = s_bready[4];
  assign s0_araddr = s_araddr[0]; assign s1_araddr = s_araddr[1];
  assign s2_araddr = s_araddr[2]; assign s3_araddr = s_araddr[3];
  assign s4_araddr = s_araddr[4];
  assign s0_arvalid = s_arvalid[0]; assign s1_arvalid = s_arvalid[1];
  assign s2_arvalid = s_arvalid[2]; assign s3_arvalid = s_arvalid[3];
  assign s4_arvalid = s_arvalid[4];
  assign s0_rready = s_rready[0]; assign s1_rready = s_rready[1];
  assign s2_rready = s_rready[2]; assign s3_rready = s_rready[3];
  assign s4_rready = s_rready[4];

  integer i;
  always @(*) begin
    for (i = 0; i < 5; i = i + 1) begin
      s_awaddr[i]  = m_awaddr;
      s_wdata[i]   = m_wdata;
      s_wstrb[i]   = m_wstrb;
      s_awvalid[i] = 1'b0;
      s_wvalid[i]  = 1'b0;
      s_bready[i]  = 1'b0;
      s_araddr[i]  = m_araddr;
      s_arvalid[i] = 1'b0;
      s_rready[i]  = 1'b0;
    end
    m_awready = 1'b0;
    m_wready  = 1'b0;
    m_bvalid  = 1'b0;
    m_bresp   = 2'b00;
    m_arready = 1'b0;
    m_rvalid  = 1'b0;
    m_rdata   = 32'h0;
    m_rresp   = 2'b00;

    if (!wbusy) begin
      s_awvalid[wsel] = m_awvalid && m_wvalid;
      s_wvalid[wsel]  = m_awvalid && m_wvalid;
      m_awready = s_awready[wsel] && m_wvalid;
      m_wready  = s_wready[wsel] && m_awvalid;
    end else begin
      s_bready[wsel_q] = m_bready;
      m_bvalid = s_bvalid[wsel_q];
      m_bresp  = s_bresp[wsel_q];
    end

    if (!rbusy) begin
      s_arvalid[rsel] = m_arvalid;
      m_arready = s_arready[rsel];
    end else begin
      s_rready[rsel_q] = m_rready;
      m_rvalid = s_rvalid[rsel_q];
      m_rdata  = s_rdata[rsel_q];
      m_rresp  = s_rresp[rsel_q];
    end
  end

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wbusy <= 1'b0;
      rbusy <= 1'b0;
      wsel_q <= 3'd0;
      rsel_q <= 3'd0;
    end else begin
      if (!wbusy && m_awvalid && m_wvalid && s_awready[wsel] && s_wready[wsel]) begin
        wbusy  <= 1'b1;
        wsel_q <= wsel;
      end else if (wbusy && m_bvalid && m_bready) begin
        wbusy <= 1'b0;
      end

      if (!rbusy && m_arvalid && s_arready[rsel]) begin
        rbusy  <= 1'b1;
        rsel_q <= rsel;
      end else if (rbusy && m_rvalid && m_rready) begin
        rbusy <= 1'b0;
      end
    end
  end
endmodule

// RV32IM SoC: core, AXI4-Lite interconnect, SRAM, UART, timer, tohost, NNA.
module soc_top #(
    parameter int unsigned SRAM_BYTES = 128 * 1024,
    parameter int unsigned SPAD_A_BYTES = 8192,
    parameter int unsigned SPAD_B_BYTES = 8192,
    parameter int unsigned SPAD_C_WORDS = 4096
) (
    input  logic        clk,
    input  logic        rst_n,
    output logic        uart_tx_valid,
    output logic [7:0]  uart_tx_data,
    output logic [31:0] tohost_val,
    output logic        tohost_done,
    output logic [31:0] dbg_pc
);
  logic [31:0] imem_addr, imem_rdata;
  logic        dmem_req, dmem_we, dmem_ready, dmem_err;
  logic [31:0] dmem_addr, dmem_wdata, dmem_rdata;
  logic [3:0]  dmem_wstrb;

  logic        nn_req, nn_we, nn_busy;
  logic [7:0]  nn_addr;
  logic [31:0] nn_wdata, nn_rdata;

  logic timer_irq;
  logic retire;

  rv32im_core u_core (
      .clk(clk),
      .rst_n(rst_n),
      .imem_addr(imem_addr),
      .imem_rdata(imem_rdata),
      .dmem_req(dmem_req),
      .dmem_we(dmem_we),
      .dmem_addr(dmem_addr),
      .dmem_wdata(dmem_wdata),
      .dmem_wstrb(dmem_wstrb),
      .dmem_ready(dmem_ready),
      .dmem_rdata(dmem_rdata),
      .dmem_err(dmem_err),
      .nn_req(nn_req),
      .nn_we(nn_we),
      .nn_addr(nn_addr),
      .nn_wdata(nn_wdata),
      .nn_rdata(nn_rdata),
      .nn_busy(nn_busy),
      .timer_irq(timer_irq),
      .dbg_pc(dbg_pc),
      .dbg_retire(retire)
  );
  assign dmem_err = 1'b0;

  // AXI wires
  logic [31:0] m_awaddr, m_wdata, m_araddr, m_rdata;
  logic [3:0]  m_wstrb;
  logic        m_awvalid, m_awready, m_wvalid, m_wready, m_bvalid, m_bready;
  logic        m_arvalid, m_arready, m_rvalid, m_rready;
  logic [1:0]  m_bresp, m_rresp;

  axil_cpu_adapter u_madapter (
      .clk(clk), .rst_n(rst_n),
      .dmem_req(dmem_req), .dmem_we(dmem_we), .dmem_addr(dmem_addr),
      .dmem_wdata(dmem_wdata), .dmem_wstrb(dmem_wstrb),
      .dmem_ready(dmem_ready), .dmem_rdata(dmem_rdata),
      .awaddr(m_awaddr), .awvalid(m_awvalid), .awready(m_awready),
      .wdata(m_wdata), .wstrb(m_wstrb), .wvalid(m_wvalid), .wready(m_wready),
      .bresp(m_bresp), .bvalid(m_bvalid), .bready(m_bready),
      .araddr(m_araddr), .arvalid(m_arvalid), .arready(m_arready),
      .rdata(m_rdata), .rresp(m_rresp), .rvalid(m_rvalid), .rready(m_rready)
  );


  logic [31:0] s0_awaddr, s1_awaddr, s2_awaddr, s3_awaddr, s4_awaddr;
  logic        s0_awvalid, s1_awvalid, s2_awvalid, s3_awvalid, s4_awvalid;
  logic        s0_awready, s1_awready, s2_awready, s3_awready, s4_awready;
  logic [31:0] s0_wdata, s1_wdata, s2_wdata, s3_wdata, s4_wdata;
  logic [3:0]  s0_wstrb, s1_wstrb, s2_wstrb, s3_wstrb, s4_wstrb;
  logic        s0_wvalid, s1_wvalid, s2_wvalid, s3_wvalid, s4_wvalid;
  logic        s0_wready, s1_wready, s2_wready, s3_wready, s4_wready;
  logic [1:0]  s0_bresp, s1_bresp, s2_bresp, s3_bresp, s4_bresp;
  logic        s0_bvalid, s1_bvalid, s2_bvalid, s3_bvalid, s4_bvalid;
  logic        s0_bready, s1_bready, s2_bready, s3_bready, s4_bready;
  logic [31:0] s0_araddr, s1_araddr, s2_araddr, s3_araddr, s4_araddr;
  logic        s0_arvalid, s1_arvalid, s2_arvalid, s3_arvalid, s4_arvalid;
  logic        s0_arready, s1_arready, s2_arready, s3_arready, s4_arready;
  logic [31:0] s0_rdata, s1_rdata, s2_rdata, s3_rdata, s4_rdata;
  logic [1:0]  s0_rresp, s1_rresp, s2_rresp, s3_rresp, s4_rresp;
  logic        s0_rvalid, s1_rvalid, s2_rvalid, s3_rvalid, s4_rvalid;
  logic        s0_rready, s1_rready, s2_rready, s3_rready, s4_rready;

  axil_interconnect u_xbar (
      .clk(clk), .rst_n(rst_n),
      .m_awaddr(m_awaddr), .m_awvalid(m_awvalid), .m_awready(m_awready),
      .m_wdata(m_wdata), .m_wstrb(m_wstrb), .m_wvalid(m_wvalid), .m_wready(m_wready),
      .m_bresp(m_bresp), .m_bvalid(m_bvalid), .m_bready(m_bready),
      .m_araddr(m_araddr), .m_arvalid(m_arvalid), .m_arready(m_arready),
      .m_rdata(m_rdata), .m_rresp(m_rresp), .m_rvalid(m_rvalid), .m_rready(m_rready),
      .s0_awaddr(s0_awaddr), .s1_awaddr(s1_awaddr), .s2_awaddr(s2_awaddr), .s3_awaddr(s3_awaddr), .s4_awaddr(s4_awaddr),
      .s0_awvalid(s0_awvalid), .s1_awvalid(s1_awvalid), .s2_awvalid(s2_awvalid), .s3_awvalid(s3_awvalid), .s4_awvalid(s4_awvalid),
      .s0_awready(s0_awready), .s1_awready(s1_awready), .s2_awready(s2_awready), .s3_awready(s3_awready), .s4_awready(s4_awready),
      .s0_wdata(s0_wdata), .s1_wdata(s1_wdata), .s2_wdata(s2_wdata), .s3_wdata(s3_wdata), .s4_wdata(s4_wdata),
      .s0_wstrb(s0_wstrb), .s1_wstrb(s1_wstrb), .s2_wstrb(s2_wstrb), .s3_wstrb(s3_wstrb), .s4_wstrb(s4_wstrb),
      .s0_wvalid(s0_wvalid), .s1_wvalid(s1_wvalid), .s2_wvalid(s2_wvalid), .s3_wvalid(s3_wvalid), .s4_wvalid(s4_wvalid),
      .s0_wready(s0_wready), .s1_wready(s1_wready), .s2_wready(s2_wready), .s3_wready(s3_wready), .s4_wready(s4_wready),
      .s0_bresp(s0_bresp), .s1_bresp(s1_bresp), .s2_bresp(s2_bresp), .s3_bresp(s3_bresp), .s4_bresp(s4_bresp),
      .s0_bvalid(s0_bvalid), .s1_bvalid(s1_bvalid), .s2_bvalid(s2_bvalid), .s3_bvalid(s3_bvalid), .s4_bvalid(s4_bvalid),
      .s0_bready(s0_bready), .s1_bready(s1_bready), .s2_bready(s2_bready), .s3_bready(s3_bready), .s4_bready(s4_bready),
      .s0_araddr(s0_araddr), .s1_araddr(s1_araddr), .s2_araddr(s2_araddr), .s3_araddr(s3_araddr), .s4_araddr(s4_araddr),
      .s0_arvalid(s0_arvalid), .s1_arvalid(s1_arvalid), .s2_arvalid(s2_arvalid), .s3_arvalid(s3_arvalid), .s4_arvalid(s4_arvalid),
      .s0_arready(s0_arready), .s1_arready(s1_arready), .s2_arready(s2_arready), .s3_arready(s3_arready), .s4_arready(s4_arready),
      .s0_rdata(s0_rdata), .s1_rdata(s1_rdata), .s2_rdata(s2_rdata), .s3_rdata(s3_rdata), .s4_rdata(s4_rdata),
      .s0_rresp(s0_rresp), .s1_rresp(s1_rresp), .s2_rresp(s2_rresp), .s3_rresp(s3_rresp), .s4_rresp(s4_rresp),
      .s0_rvalid(s0_rvalid), .s1_rvalid(s1_rvalid), .s2_rvalid(s2_rvalid), .s3_rvalid(s3_rvalid), .s4_rvalid(s4_rvalid),
      .s0_rready(s0_rready), .s1_rready(s1_rready), .s2_rready(s2_rready), .s3_rready(s3_rready), .s4_rready(s4_rready)
  );

  // SRAM: instruction port + data/DMA port
  logic        sram_d_req, sram_d_we;
  logic [31:0] sram_d_addr, sram_d_wdata, sram_d_rdata;
  logic [3:0]  sram_d_wstrb;

  logic        nna_mem_req, nna_mem_we, nna_mem_ready;
  logic [31:0] nna_mem_addr, nna_mem_wdata, nna_mem_rdata;
  logic [3:0]  nna_mem_wstrb;

  // CPU SRAM AXI slave
  logic        cpu_sram_req, cpu_sram_we;
  logic [31:0] cpu_sram_addr, cpu_sram_wdata, cpu_sram_rdata;
  logic [3:0]  cpu_sram_wstrb;

  axil_periph_slave u_sram_slave (
      .clk(clk), .rst_n(rst_n),
      .awaddr(s0_awaddr), .awvalid(s0_awvalid), .awready(s0_awready),
      .wdata(s0_wdata), .wstrb(s0_wstrb), .wvalid(s0_wvalid), .wready(s0_wready),
      .bresp(s0_bresp), .bvalid(s0_bvalid), .bready(s0_bready),
      .araddr(s0_araddr), .arvalid(s0_arvalid), .arready(s0_arready),
      .rdata(s0_rdata), .rresp(s0_rresp), .rvalid(s0_rvalid), .rready(s0_rready),
      .p_req(cpu_sram_req), .p_we(cpu_sram_we), .p_addr(cpu_sram_addr),
      .p_wdata(cpu_sram_wdata), .p_wstrb(cpu_sram_wstrb), .p_rdata(cpu_sram_rdata)
  );

  // DMA has priority on the SRAM data port.
  always_comb begin
    if (nna_mem_req) begin
      sram_d_req   = 1'b1;
      sram_d_we    = nna_mem_we;
      sram_d_addr  = nna_mem_addr;
      sram_d_wdata = nna_mem_wdata;
      sram_d_wstrb = nna_mem_wstrb;
    end else begin
      sram_d_req   = cpu_sram_req;
      sram_d_we    = cpu_sram_we;
      sram_d_addr  = cpu_sram_addr;
      sram_d_wdata = cpu_sram_wdata;
      sram_d_wstrb = cpu_sram_wstrb;
    end
  end
  assign nna_mem_ready = 1'b1;
  assign nna_mem_rdata = sram_d_rdata;
  assign cpu_sram_rdata = sram_d_rdata;

  sram #(.BYTES(SRAM_BYTES)) u_sram (
      .clk(clk),
      .i_addr(imem_addr),
      .i_rdata(imem_rdata),
      .d_req(sram_d_req),
      .d_we(sram_d_we),
      .d_addr(sram_d_addr),
      .d_wdata(sram_d_wdata),
      .d_wstrb(sram_d_wstrb),
      .d_rdata(sram_d_rdata)
  );

  // UART
  logic uart_req, uart_we;
  logic [31:0] uart_addr, uart_wdata, uart_rdata;
  logic [3:0] uart_wstrb;
  axil_periph_slave u_uart_slave (
      .clk(clk), .rst_n(rst_n),
      .awaddr(s1_awaddr), .awvalid(s1_awvalid), .awready(s1_awready),
      .wdata(s1_wdata), .wstrb(s1_wstrb), .wvalid(s1_wvalid), .wready(s1_wready),
      .bresp(s1_bresp), .bvalid(s1_bvalid), .bready(s1_bready),
      .araddr(s1_araddr), .arvalid(s1_arvalid), .arready(s1_arready),
      .rdata(s1_rdata), .rresp(s1_rresp), .rvalid(s1_rvalid), .rready(s1_rready),
      .p_req(uart_req), .p_we(uart_we), .p_addr(uart_addr),
      .p_wdata(uart_wdata), .p_wstrb(uart_wstrb), .p_rdata(uart_rdata)
  );
  uart u_uart (
      .clk(clk), .rst_n(rst_n),
      .req(uart_req), .we(uart_we), .addr(uart_addr),
      .wdata(uart_wdata), .wstrb(uart_wstrb), .rdata(uart_rdata),
      .tx_valid(uart_tx_valid), .tx_data(uart_tx_data)
  );

  // TIMER
  logic timer_req, timer_we;
  logic [31:0] timer_addr, timer_wdata, timer_rdata;
  logic [3:0] timer_wstrb;
  axil_periph_slave u_timer_slave (
      .clk(clk), .rst_n(rst_n),
      .awaddr(s2_awaddr), .awvalid(s2_awvalid), .awready(s2_awready),
      .wdata(s2_wdata), .wstrb(s2_wstrb), .wvalid(s2_wvalid), .wready(s2_wready),
      .bresp(s2_bresp), .bvalid(s2_bvalid), .bready(s2_bready),
      .araddr(s2_araddr), .arvalid(s2_arvalid), .arready(s2_arready),
      .rdata(s2_rdata), .rresp(s2_rresp), .rvalid(s2_rvalid), .rready(s2_rready),
      .p_req(timer_req), .p_we(timer_we), .p_addr(timer_addr),
      .p_wdata(timer_wdata), .p_wstrb(timer_wstrb), .p_rdata(timer_rdata)
  );
  timer u_timer (
      .clk(clk), .rst_n(rst_n),
      .req(timer_req), .we(timer_we), .addr(timer_addr),
      .wdata(timer_wdata), .rdata(timer_rdata), .irq(timer_irq)
  );

  // TOHOST
  logic th_req, th_we;
  logic [31:0] th_addr, th_wdata, th_rdata;
  logic [3:0] th_wstrb;
  axil_periph_slave u_th_slave (
      .clk(clk), .rst_n(rst_n),
      .awaddr(s3_awaddr), .awvalid(s3_awvalid), .awready(s3_awready),
      .wdata(s3_wdata), .wstrb(s3_wstrb), .wvalid(s3_wvalid), .wready(s3_wready),
      .bresp(s3_bresp), .bvalid(s3_bvalid), .bready(s3_bready),
      .araddr(s3_araddr), .arvalid(s3_arvalid), .arready(s3_arready),
      .rdata(s3_rdata), .rresp(s3_rresp), .rvalid(s3_rvalid), .rready(s3_rready),
      .p_req(th_req), .p_we(th_we), .p_addr(th_addr),
      .p_wdata(th_wdata), .p_wstrb(th_wstrb), .p_rdata(th_rdata)
  );
  tohost u_tohost (
      .clk(clk), .rst_n(rst_n),
      .req(th_req), .we(th_we), .wdata(th_wdata),
      .rdata(th_rdata), .tohost_val(tohost_val), .done(tohost_done)
  );

  // NNA registers
  logic nna_reg_req, nna_reg_we;
  logic [31:0] nna_reg_addr, nna_reg_wdata, nna_reg_rdata;
  logic [3:0] nna_reg_wstrb;
  axil_periph_slave u_nna_slave (
      .clk(clk), .rst_n(rst_n),
      .awaddr(s4_awaddr), .awvalid(s4_awvalid), .awready(s4_awready),
      .wdata(s4_wdata), .wstrb(s4_wstrb), .wvalid(s4_wvalid), .wready(s4_wready),
      .bresp(s4_bresp), .bvalid(s4_bvalid), .bready(s4_bready),
      .araddr(s4_araddr), .arvalid(s4_arvalid), .arready(s4_arready),
      .rdata(s4_rdata), .rresp(s4_rresp), .rvalid(s4_rvalid), .rready(s4_rready),
      .p_req(nna_reg_req), .p_we(nna_reg_we), .p_addr(nna_reg_addr),
      .p_wdata(nna_reg_wdata), .p_wstrb(nna_reg_wstrb), .p_rdata(nna_reg_rdata)
  );

  nna_top #(
      .SPAD_A_BYTES(SPAD_A_BYTES),
      .SPAD_B_BYTES(SPAD_B_BYTES),
      .SPAD_C_WORDS(SPAD_C_WORDS)
  ) u_nna (
      .clk(clk), .rst_n(rst_n),
      .reg_req(nna_reg_req), .reg_we(nna_reg_we),
      .reg_addr(nna_reg_addr[7:0]), .reg_wdata(nna_reg_wdata),
      .reg_rdata(nna_reg_rdata),
      .nn_req(nn_req), .nn_we(nn_we), .nn_addr(nn_addr),
      .nn_wdata(nn_wdata), .nn_rdata(nn_rdata), .nn_busy(nn_busy),
      .mem_req(nna_mem_req), .mem_we(nna_mem_we), .mem_addr(nna_mem_addr),
      .mem_wdata(nna_mem_wdata), .mem_wstrb(nna_mem_wstrb),
      .mem_ready(nna_mem_ready), .mem_rdata(nna_mem_rdata)
  );
endmodule

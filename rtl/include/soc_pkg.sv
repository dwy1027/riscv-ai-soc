// SoC-wide parameters and memory map.
package soc_pkg;
  localparam int unsigned XLEN = 32;

  localparam logic [31:0] SRAM_BASE   = 32'h0000_0000;
  localparam int unsigned SRAM_BYTES  = 128 * 1024;
  localparam logic [31:0] UART_BASE   = 32'h1000_0000;
  localparam logic [31:0] TIMER_BASE  = 32'h1000_1000;
  localparam logic [31:0] TOHOST_BASE = 32'h1000_2000;
  localparam logic [31:0] NNA_BASE    = 32'h2000_0000;

  localparam logic [31:0] NNA_ID_VALUE = 32'h4E4E_4131; // "NNA1"

  // NNA command encodings (CMD register).
  localparam logic [31:0] NNA_CMD_GEMM     = 32'd1;
  localparam logic [31:0] NNA_CMD_RELU     = 32'd2;
  localparam logic [31:0] NNA_CMD_REQUANT  = 32'd3;
  localparam logic [31:0] NNA_CMD_DMA_IN   = 32'd4;
  localparam logic [31:0] NNA_CMD_DMA_OUT  = 32'd5;
  localparam logic [31:0] NNA_CMD_CLEAR    = 32'd6;
endpackage

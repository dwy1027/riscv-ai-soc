// Dual-port on-chip SRAM. Port I is instruction fetch; port D is data/DMA.
// Combinational reads keep the 5-stage pipeline simple in simulation.
module sram #(
    parameter int unsigned BYTES = 128 * 1024
) (
    input  logic        clk,
    input  logic [31:0] i_addr,
    output logic [31:0] i_rdata,
    input  logic        d_req,
    input  logic        d_we,
    input  logic [31:0] d_addr,
    input  logic [31:0] d_wdata,
    input  logic [3:0]  d_wstrb,
    output logic [31:0] d_rdata
);
  localparam int unsigned WORDS = BYTES / 4;
  logic [31:0] mem [0:WORDS-1];

  wire [31:0] i_idx = i_addr[31:2];
  wire [31:0] d_idx = d_addr[31:2];

  always_comb begin
    if (i_idx < WORDS) i_rdata = mem[i_idx];
    else i_rdata = 32'h0000_0013;
    if (d_idx < WORDS) d_rdata = mem[d_idx];
    else d_rdata = 32'h0;
  end

`ifndef SYNTHESIS
  initial begin
    string hex_path;
    integer k;
    for (k = 0; k < WORDS; k = k + 1) mem[k] = 32'h0;
    if ($value$plusargs("HEX=%s", hex_path)) begin
      $readmemh(hex_path, mem);
    end
  end
`endif

  always_ff @(posedge clk) begin
    if (d_req && d_we && d_idx < WORDS) begin
      if (d_wstrb[0]) mem[d_idx][7:0]   <= d_wdata[7:0];
      if (d_wstrb[1]) mem[d_idx][15:8]  <= d_wdata[15:8];
      if (d_wstrb[2]) mem[d_idx][23:16] <= d_wdata[23:16];
      if (d_wstrb[3]) mem[d_idx][31:24] <= d_wdata[31:24];
    end
  end
endmodule

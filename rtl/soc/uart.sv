// Memory-mapped UART. TX is immediate in simulation (SIM_FAST=1).
// Offset 0x0: TXDATA (write byte), 0x4: STATUS (bit0 = tx ready), 0x8: RXDATA.
module uart #(
    parameter bit SIM_FAST = 1
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        req,
    input  logic        we,
    input  logic [31:0] addr,
    input  logic [31:0] wdata,
    input  logic [3:0]  wstrb,
    output logic [31:0] rdata,
    output logic        tx_valid,
    output logic [7:0]  tx_data
);
  logic tx_ready;
  assign tx_ready = 1'b1;

  always_comb begin
    unique case (addr[3:0])
      4'h0: rdata = 32'h0;
      4'h4: rdata = {31'h0, tx_ready};
      4'h8: rdata = 32'h0;
      default: rdata = 32'h0;
    endcase
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      tx_valid <= 1'b0;
      tx_data  <= 8'h0;
    end else begin
      tx_valid <= 1'b0;
      if (req && we && addr[3:0] == 4'h0 && wstrb[0]) begin
        tx_valid <= 1'b1;
        tx_data  <= wdata[7:0];
      end
    end
  end
endmodule

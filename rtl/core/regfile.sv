// 32x32 register file. x0 is hardwired to zero.
// Write occurs on the rising edge; reads are combinational with WB bypass.
module regfile (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [4:0]  rs1_addr,
    input  logic [4:0]  rs2_addr,
    output logic [31:0] rs1_data,
    output logic [31:0] rs2_data,
    input  logic        we,
    input  logic [4:0]  rd_addr,
    input  logic [31:0] rd_data
);
  logic [31:0] regs [1:31];

  integer i;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (i = 1; i < 32; i = i + 1) regs[i] <= 32'h0;
    end else if (we && rd_addr != 5'd0) begin
      regs[rd_addr] <= rd_data;
    end
  end

  always_comb begin
    if (rs1_addr == 5'd0) rs1_data = 32'h0;
    else if (we && rd_addr == rs1_addr) rs1_data = rd_data;
    else rs1_data = regs[rs1_addr];

    if (rs2_addr == 5'd0) rs2_data = 32'h0;
    else if (we && rd_addr == rs2_addr) rs2_data = rd_data;
    else rs2_data = regs[rs2_addr];
  end
endmodule

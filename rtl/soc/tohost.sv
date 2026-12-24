// Simulation control: write 1 to pass, any other non-zero value to fail.
module tohost (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        req,
    input  logic        we,
    input  logic [31:0] wdata,
    output logic [31:0] rdata,
    output logic [31:0] tohost_val,
    output logic        done
);
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      tohost_val <= 32'h0;
      done       <= 1'b0;
    end else if (req && we) begin
      tohost_val <= wdata;
      if (wdata != 32'h0) done <= 1'b1;
    end
  end
  assign rdata = tohost_val;
endmodule

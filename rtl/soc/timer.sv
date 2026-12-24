// Machine timer: 64-bit mtime and mtimecmp. Raises irq when mtime >= mtimecmp.
// 0x0 mtime_lo, 0x4 mtime_hi, 0x8 mtimecmp_lo, 0xC mtimecmp_hi.
module timer (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        req,
    input  logic        we,
    input  logic [31:0] addr,
    input  logic [31:0] wdata,
    output logic [31:0] rdata,
    output logic        irq
);
  logic [63:0] mtime, mtimecmp;

  assign irq = (mtime >= mtimecmp);

  always_comb begin
    unique case (addr[3:0])
      4'h0: rdata = mtime[31:0];
      4'h4: rdata = mtime[63:32];
      4'h8: rdata = mtimecmp[31:0];
      4'hC: rdata = mtimecmp[63:32];
      default: rdata = 32'h0;
    endcase
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      mtime    <= 64'h0;
      mtimecmp <= 64'hFFFF_FFFF_FFFF_FFFF;
    end else begin
      mtime <= mtime + 64'd1;
      if (req && we) begin
        unique case (addr[3:0])
          4'h0: mtime[31:0]     <= wdata;
          4'h4: mtime[63:32]    <= wdata;
          4'h8: mtimecmp[31:0]  <= wdata;
          4'hC: mtimecmp[63:32] <= wdata;
          default: ;
        endcase
      end
    end
  end
endmodule

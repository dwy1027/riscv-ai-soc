// Minimal machine-mode CSR file: mstatus, mie, mtvec, mscratch, mepc,
// mcause, mtval, mip, mcycle, minstret, mhartid, misa.
module csr_file (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        csr_en,
    input  logic [2:0]  csr_op,     // funct3
    input  logic [11:0] csr_addr,
    input  logic [31:0] csr_wdata,  // rs1 or zimm
    output logic [31:0] csr_rdata,
    output logic        csr_illegal,

    input  logic        trap,
    input  logic        mret,
    input  logic [31:0] trap_pc,
    input  logic [31:0] trap_cause,
    input  logic [31:0] trap_tval,
    output logic [31:0] mtvec_out,
    output logic [31:0] mepc_out,
    output logic        irq_pending,
    input  logic        timer_irq,
    input  logic        retire
);
  logic [31:0] mstatus, mie, mtvec, mscratch, mepc, mcause, mtval, mip;
  logic [63:0] mcycle, minstret;

  localparam logic [31:0] MISA = 32'h4000_1100; // RV32IM

  wire csr_read  = csr_en && (csr_op[1:0] != 2'b00 || csr_op == 3'b000);
  wire csr_write = csr_en && (
      (csr_op[1:0] == 2'b01) ||
      ((csr_op[1:0] == 2'b10 || csr_op[1:0] == 2'b11) && csr_wdata != 32'h0)
  );

  logic [31:0] wdata_final;
  always_comb begin
    unique case (csr_op[1:0])
      2'b01: wdata_final = csr_wdata;                 // CSRRW / CSRRWI
      2'b10: wdata_final = csr_rdata | csr_wdata;     // CSRRS / CSRRSI
      2'b11: wdata_final = csr_rdata & ~csr_wdata;    // CSRRC / CSRRCI
      default: wdata_final = csr_rdata;
    endcase
  end

  always_comb begin
    csr_illegal = 1'b0;
    unique case (csr_addr)
      12'h300: csr_rdata = mstatus;
      12'h301: csr_rdata = MISA;
      12'h304: csr_rdata = mie;
      12'h305: csr_rdata = mtvec;
      12'h340: csr_rdata = mscratch;
      12'h341: csr_rdata = mepc;
      12'h342: csr_rdata = mcause;
      12'h343: csr_rdata = mtval;
      12'h344: csr_rdata = mip;
      12'hB00, 12'hC00: csr_rdata = mcycle[31:0];
      12'hB80, 12'hC80: csr_rdata = mcycle[63:32];
      12'hB02, 12'hC02: csr_rdata = minstret[31:0];
      12'hB82, 12'hC82: csr_rdata = minstret[63:32];
      12'hF14: csr_rdata = 32'h0; // mhartid
      default: begin
        csr_rdata = 32'h0;
        csr_illegal = 1'b1;
      end
    endcase
  end

  assign mtvec_out = {mtvec[31:2], 2'b00};
  assign mepc_out  = mepc;
  assign irq_pending = mstatus[3] && mie[7] && mip[7]; // MTIE & MTIP & MIE

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      mstatus  <= 32'h0000_1800; // MPP = M
      mie      <= 32'h0;
      mtvec    <= 32'h0;
      mscratch <= 32'h0;
      mepc     <= 32'h0;
      mcause   <= 32'h0;
      mtval    <= 32'h0;
      mip      <= 32'h0;
      mcycle   <= 64'h0;
      minstret <= 64'h0;
    end else begin
      mcycle <= mcycle + 64'd1;
      if (retire) minstret <= minstret + 64'd1;

      mip[7] <= timer_irq;
      mip[11] <= 1'b0;
      mip[3]  <= 1'b0;

      if (trap) begin
        mepc   <= trap_pc;
        mcause <= trap_cause;
        mtval  <= trap_tval;
        // Save MIE into MPIE, clear MIE, MPP = M
        mstatus[7]  <= mstatus[3];
        mstatus[3]  <= 1'b0;
        mstatus[12:11] <= 2'b11;
      end else if (mret) begin
        mstatus[3]  <= mstatus[7];
        mstatus[7]  <= 1'b1;
        mstatus[12:11] <= 2'b11;
      end else if (csr_write && !csr_illegal) begin
        unique case (csr_addr)
          12'h300: begin
            mstatus[3]     <= wdata_final[3];
            mstatus[7]     <= wdata_final[7];
            mstatus[12:11] <= 2'b11;
          end
          12'h304: begin
            mie[7]  <= wdata_final[7];
            mie[11] <= wdata_final[11];
            mie[3]  <= wdata_final[3];
          end
          12'h305: mtvec    <= {wdata_final[31:2], 2'b00};
          12'h340: mscratch <= wdata_final;
          12'h341: mepc     <= {wdata_final[31:2], 2'b00};
          12'h342: mcause   <= wdata_final;
          12'h343: mtval    <= wdata_final;
          12'h344: begin
            // mip: software may write MSIP; timer bits are hardware
            mip[3] <= wdata_final[3];
          end
          12'hB00: mcycle[31:0]    <= wdata_final;
          12'hB80: mcycle[63:32]   <= wdata_final;
          12'hB02: minstret[31:0]  <= wdata_final;
          12'hB82: minstret[63:32] <= wdata_final;
          default: ;
        endcase
      end
    end
  end
endmodule

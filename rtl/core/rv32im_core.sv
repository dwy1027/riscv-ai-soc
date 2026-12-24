// RV32IM 5-stage pipeline: IF, ID, EX, MEM, WB.
// Features: forwarding, load-use stall, EX-stage branch resolution,
// multi-cycle divide, minimal machine-mode CSRs, custom-0 NN ops.
module rv32im_core (
    input  logic        clk,
    input  logic        rst_n,

    // Instruction port (combinational read).
    output logic [31:0] imem_addr,
    input  logic [31:0] imem_rdata,

    // Data port (simple valid/ready).
    output logic        dmem_req,
    output logic        dmem_we,
    output logic [31:0] dmem_addr,
    output logic [31:0] dmem_wdata,
    output logic [3:0]  dmem_wstrb,
    input  logic        dmem_ready,
    input  logic [31:0] dmem_rdata,
    input  logic        dmem_err,

    // Custom accelerator register port.
    output logic        nn_req,
    output logic        nn_we,
    output logic [7:0]  nn_addr,
    output logic [31:0] nn_wdata,
    input  logic [31:0] nn_rdata,
    input  logic        nn_busy,

    input  logic        timer_irq,
    output logic [31:0] dbg_pc,
    output logic        dbg_retire
);
  // ---------------------------------------------------------------------
  // Fetch
  // ---------------------------------------------------------------------
  logic [31:0] pc, pc_next;
  logic        stall_if, stall_id, stall_ex, stall_mem;
  logic        flush_if, flush_id, flush_ex;
  logic        redirect;
  logic [31:0] redirect_pc;

  assign imem_addr = pc;
  assign dbg_pc    = pc;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) pc <= 32'h0;
    else if (redirect || !stall_if) pc <= pc_next;
  end

  always_comb begin
    if (redirect) pc_next = redirect_pc;
    else pc_next = pc + 32'd4;
  end

  // ---------------------------------------------------------------------
  // IF/ID
  // ---------------------------------------------------------------------
  logic [31:0] ifid_pc, ifid_instr;
  logic        ifid_valid;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ifid_pc    <= 32'h0;
      ifid_instr <= 32'h0000_0013; // nop
      ifid_valid <= 1'b0;
    end else if (flush_if) begin
      ifid_valid <= 1'b0;
      ifid_instr <= 32'h0000_0013;
    end else if (!stall_id) begin
      ifid_pc    <= pc;
      ifid_instr <= imem_rdata;
      ifid_valid <= 1'b1;
    end
  end

  // ---------------------------------------------------------------------
  // Decode
  // ---------------------------------------------------------------------
  logic [6:0] opcode;
  logic [4:0] rd, rs1, rs2;
  logic [2:0] funct3;
  logic [6:0] funct7;
  logic [31:0] imm_i, imm_s, imm_b, imm_u, imm_j, imm;
  logic [31:0] rs1_data, rs2_data;

  assign opcode = ifid_instr[6:0];
  assign rd     = ifid_instr[11:7];
  assign funct3 = ifid_instr[14:12];
  assign rs1    = ifid_instr[19:15];
  assign rs2    = ifid_instr[24:20];
  assign funct7 = ifid_instr[31:25];

  assign imm_i = {{20{ifid_instr[31]}}, ifid_instr[31:20]};
  assign imm_s = {{20{ifid_instr[31]}}, ifid_instr[31:25], ifid_instr[11:7]};
  assign imm_b = {{19{ifid_instr[31]}}, ifid_instr[31], ifid_instr[7],
                  ifid_instr[30:25], ifid_instr[11:8], 1'b0};
  assign imm_u = {ifid_instr[31:12], 12'h0};
  assign imm_j = {{11{ifid_instr[31]}}, ifid_instr[31], ifid_instr[19:12],
                  ifid_instr[20], ifid_instr[30:21], 1'b0};

  logic        dec_reg_write, dec_mem_read, dec_mem_write;
  logic        dec_branch, dec_jal, dec_jalr, dec_alu_src_imm;
  logic        dec_lui, dec_auipc, dec_csr, dec_muldiv, dec_nn;
  logic        dec_ecall, dec_ebreak, dec_mret, dec_illegal;
  logic        dec_nn_wait;
  logic [3:0]  dec_alu_op;
  logic [1:0]  dec_wb_sel; // 0 alu, 1 mem, 2 pc+4, 3 csr
  logic [31:0] dec_imm;
  logic        dec_csr_imm;

  localparam logic [6:0] OP_LUI    = 7'b0110111;
  localparam logic [6:0] OP_AUIPC  = 7'b0010111;
  localparam logic [6:0] OP_JAL    = 7'b1101111;
  localparam logic [6:0] OP_JALR   = 7'b1100111;
  localparam logic [6:0] OP_BRANCH = 7'b1100011;
  localparam logic [6:0] OP_LOAD   = 7'b0000011;
  localparam logic [6:0] OP_STORE  = 7'b0100011;
  localparam logic [6:0] OP_IMM    = 7'b0010011;
  localparam logic [6:0] OP_REG    = 7'b0110011;
  localparam logic [6:0] OP_FENCE  = 7'b0001111;
  localparam logic [6:0] OP_SYSTEM = 7'b1110011;
  localparam logic [6:0] OP_CUST0  = 7'b0001011;
  localparam logic [6:0] OP_CUST1  = 7'b0101011;

  always_comb begin
    dec_reg_write  = 1'b0;
    dec_mem_read   = 1'b0;
    dec_mem_write  = 1'b0;
    dec_branch     = 1'b0;
    dec_jal        = 1'b0;
    dec_jalr       = 1'b0;
    dec_alu_src_imm= 1'b0;
    dec_lui        = 1'b0;
    dec_auipc      = 1'b0;
    dec_csr        = 1'b0;
    dec_muldiv     = 1'b0;
    dec_nn         = 1'b0;
    dec_nn_wait    = 1'b0;
    dec_ecall      = 1'b0;
    dec_ebreak     = 1'b0;
    dec_mret       = 1'b0;
    dec_illegal    = 1'b0;
    dec_alu_op     = 4'd0;
    dec_wb_sel     = 2'd0;
    dec_imm        = 32'h0;
    dec_csr_imm    = 1'b0;

    unique case (opcode)
      OP_LUI: begin
        dec_reg_write = 1'b1;
        dec_lui = 1'b1;
        dec_alu_op = 4'd10;
        dec_alu_src_imm = 1'b1;
        dec_imm = imm_u;
      end
      OP_AUIPC: begin
        dec_reg_write = 1'b1;
        dec_auipc = 1'b1;
        dec_alu_op = 4'd0;
        dec_alu_src_imm = 1'b1;
        dec_imm = imm_u;
      end
      OP_JAL: begin
        dec_reg_write = 1'b1;
        dec_jal = 1'b1;
        dec_wb_sel = 2'd2;
        dec_imm = imm_j;
      end
      OP_JALR: begin
        dec_reg_write = 1'b1;
        dec_jalr = 1'b1;
        dec_wb_sel = 2'd2;
        dec_alu_src_imm = 1'b1;
        dec_imm = imm_i;
        if (funct3 != 3'b000) dec_illegal = 1'b1;
      end
      OP_BRANCH: begin
        dec_branch = 1'b1;
        dec_imm = imm_b;
        if (funct3 == 3'b010 || funct3 == 3'b011) dec_illegal = 1'b1;
      end
      OP_LOAD: begin
        dec_reg_write = 1'b1;
        dec_mem_read = 1'b1;
        dec_alu_src_imm = 1'b1;
        dec_wb_sel = 2'd1;
        dec_imm = imm_i;
        if (funct3 == 3'b011 || funct3 == 3'b110 || funct3 == 3'b111)
          dec_illegal = 1'b1;
      end
      OP_STORE: begin
        dec_mem_write = 1'b1;
        dec_alu_src_imm = 1'b1;
        dec_imm = imm_s;
        if (funct3 != 3'b000 && funct3 != 3'b001 && funct3 != 3'b010)
          dec_illegal = 1'b1;
      end
      OP_IMM: begin
        dec_reg_write = 1'b1;
        dec_alu_src_imm = 1'b1;
        dec_imm = imm_i;
        unique case (funct3)
          3'b000: dec_alu_op = 4'd0;  // ADDI
          3'b010: dec_alu_op = 4'd3;  // SLTI
          3'b011: dec_alu_op = 4'd4;  // SLTIU
          3'b100: dec_alu_op = 4'd5;  // XORI
          3'b110: dec_alu_op = 4'd8;  // ORI
          3'b111: dec_alu_op = 4'd9;  // ANDI
          3'b001: begin
            dec_alu_op = 4'd2; // SLLI
            if (funct7 != 7'b0000000) dec_illegal = 1'b1;
          end
          3'b101: begin
            if (funct7 == 7'b0000000) dec_alu_op = 4'd6; // SRLI
            else if (funct7 == 7'b0100000) dec_alu_op = 4'd7; // SRAI
            else dec_illegal = 1'b1;
          end
        endcase
      end
      OP_REG: begin
        dec_reg_write = 1'b1;
        if (funct7 == 7'b0000001) begin
          dec_muldiv = 1'b1;
        end else begin
          unique case ({funct7, funct3})
            {7'b0000000, 3'b000}: dec_alu_op = 4'd0; // ADD
            {7'b0100000, 3'b000}: dec_alu_op = 4'd1; // SUB
            {7'b0000000, 3'b001}: dec_alu_op = 4'd2; // SLL
            {7'b0000000, 3'b010}: dec_alu_op = 4'd3; // SLT
            {7'b0000000, 3'b011}: dec_alu_op = 4'd4; // SLTU
            {7'b0000000, 3'b100}: dec_alu_op = 4'd5; // XOR
            {7'b0000000, 3'b101}: dec_alu_op = 4'd6; // SRL
            {7'b0100000, 3'b101}: dec_alu_op = 4'd7; // SRA
            {7'b0000000, 3'b110}: dec_alu_op = 4'd8; // OR
            {7'b0000000, 3'b111}: dec_alu_op = 4'd9; // AND
            default: dec_illegal = 1'b1;
          endcase
        end
      end
      OP_FENCE: begin
        // FENCE / FENCE.I treated as NOP in this uncached hart.
      end
      OP_SYSTEM: begin
        if (funct3 == 3'b000) begin
          if (ifid_instr[31:20] == 12'h000) dec_ecall = 1'b1;
          else if (ifid_instr[31:20] == 12'h001) dec_ebreak = 1'b1;
          else if (ifid_instr[31:20] == 12'h302) dec_mret = 1'b1;
          else if (ifid_instr[31:20] == 12'h105) begin
            // WFI as NOP
          end else dec_illegal = 1'b1;
        end else if (funct3 != 3'b100) begin
          dec_csr = 1'b1;
          dec_reg_write = 1'b1;
          dec_wb_sel = 2'd3;
          dec_csr_imm = funct3[2];
        end else dec_illegal = 1'b1;
      end
      OP_CUST0: begin
        // custom-0 NN ops, R-type
        dec_nn = 1'b1;
        unique case (funct3)
          3'b000: begin // nn.wr rd, rs1, rs2  (rd unused)
            dec_reg_write = 1'b0;
          end
          3'b001, 3'b011: begin // nn.rd / nn.wait
            dec_reg_write = 1'b1;
            if (funct3 == 3'b011) dec_nn_wait = 1'b1;
          end
          3'b010: begin // nn.go
          end
          default: dec_illegal = 1'b1;
        endcase
        if (funct7 != 7'b0000000) dec_illegal = 1'b1;
      end
      OP_CUST1: begin
        // custom-1: same NN register protocol as custom-0, reserved
        // as a second encoding window for software that already uses custom-0.
        dec_nn = 1'b1;
        unique case (funct3)
          3'b000: begin
            dec_reg_write = 1'b0;
          end
          3'b001, 3'b011: begin
            dec_reg_write = 1'b1;
            if (funct3 == 3'b011) dec_nn_wait = 1'b1;
          end
          3'b010: begin
          end
          default: dec_illegal = 1'b1;
        endcase
        if (funct7 != 7'b0000000) dec_illegal = 1'b1;
      end
      default: dec_illegal = 1'b1;
    endcase
  end

  logic wb_we;
  logic [4:0] wb_rd;
  logic [31:0] wb_data;

  regfile u_rf (
      .clk(clk),
      .rst_n(rst_n),
      .rs1_addr(rs1),
      .rs2_addr(rs2),
      .rs1_data(rs1_data),
      .rs2_data(rs2_data),
      .we(wb_we),
      .rd_addr(wb_rd),
      .rd_data(wb_data)
  );

  // ---------------------------------------------------------------------
  // ID/EX
  // ---------------------------------------------------------------------
  logic [31:0] idex_pc, idex_rs1_data, idex_rs2_data, idex_imm;
  logic [4:0]  idex_rs1, idex_rs2, idex_rd;
  logic [2:0]  idex_funct3;
  logic [6:0]  idex_funct7;
  logic [11:0] idex_csr_addr;
  logic        idex_valid;
  logic        idex_reg_write, idex_mem_read, idex_mem_write;
  logic        idex_branch, idex_jal, idex_jalr, idex_alu_src_imm;
  logic        idex_lui, idex_auipc, idex_csr, idex_muldiv, idex_nn, idex_nn_wait;
  logic        idex_ecall, idex_ebreak, idex_mret, idex_illegal, idex_csr_imm;
  logic [3:0]  idex_alu_op;
  logic [1:0]  idex_wb_sel;
  logic [2:0]  idex_csr_op;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      idex_valid <= 1'b0;
      idex_reg_write <= 1'b0;
      idex_mem_read <= 1'b0;
      idex_mem_write <= 1'b0;
      idex_branch <= 1'b0;
      idex_jal <= 1'b0;
      idex_jalr <= 1'b0;
      idex_csr <= 1'b0;
      idex_muldiv <= 1'b0;
      idex_nn <= 1'b0;
      idex_nn_wait <= 1'b0;
      idex_ecall <= 1'b0;
      idex_ebreak <= 1'b0;
      idex_mret <= 1'b0;
      idex_illegal <= 1'b0;
    end else if (flush_id) begin
      idex_valid <= 1'b0;
      idex_reg_write <= 1'b0;
      idex_mem_read <= 1'b0;
      idex_mem_write <= 1'b0;
      idex_branch <= 1'b0;
      idex_jal <= 1'b0;
      idex_jalr <= 1'b0;
      idex_csr <= 1'b0;
      idex_muldiv <= 1'b0;
      idex_nn <= 1'b0;
      idex_nn_wait <= 1'b0;
      idex_ecall <= 1'b0;
      idex_ebreak <= 1'b0;
      idex_mret <= 1'b0;
      idex_illegal <= 1'b0;
    end else if (!stall_ex) begin
      idex_pc         <= ifid_pc;
      idex_rs1_data   <= rs1_data;
      idex_rs2_data   <= rs2_data;
      idex_imm        <= dec_imm;
      idex_rs1        <= rs1;
      idex_rs2        <= rs2;
      idex_rd         <= rd;
      idex_funct3     <= funct3;
      idex_funct7     <= funct7;
      idex_csr_addr   <= ifid_instr[31:20];
      idex_valid      <= ifid_valid && !flush_if;
      idex_reg_write  <= dec_reg_write && ifid_valid;
      idex_mem_read   <= dec_mem_read && ifid_valid;
      idex_mem_write  <= dec_mem_write && ifid_valid;
      idex_branch     <= dec_branch && ifid_valid;
      idex_jal        <= dec_jal && ifid_valid;
      idex_jalr       <= dec_jalr && ifid_valid;
      idex_alu_src_imm<= dec_alu_src_imm;
      idex_lui        <= dec_lui;
      idex_auipc      <= dec_auipc;
      idex_csr        <= dec_csr && ifid_valid;
      idex_muldiv     <= dec_muldiv && ifid_valid;
      idex_nn         <= dec_nn && ifid_valid;
      idex_nn_wait    <= dec_nn_wait && ifid_valid;
      idex_ecall      <= dec_ecall && ifid_valid;
      idex_ebreak     <= dec_ebreak && ifid_valid;
      idex_mret       <= dec_mret && ifid_valid;
      idex_illegal    <= dec_illegal && ifid_valid;
      idex_alu_op     <= dec_alu_op;
      idex_wb_sel     <= dec_wb_sel;
      idex_csr_op     <= funct3;
      idex_csr_imm    <= dec_csr_imm;
    end
  end

  // Load-use hazard
  logic load_use;
  assign load_use = idex_valid && idex_mem_read && (idex_rd != 5'd0) && ifid_valid &&
                    ((idex_rd == rs1) || (idex_rd == rs2));

  // ---------------------------------------------------------------------
  // EX
  // ---------------------------------------------------------------------
  logic [31:0] exmem_alu, exmem_rs2_fwd;
  logic [4:0]  exmem_rd;
  logic        exmem_reg_write, exmem_mem_read;
  logic [31:0] memwb_data;
  logic [4:0]  memwb_rd;
  logic        memwb_reg_write;

  logic [31:0] fwd_rs1, fwd_rs2;
  always_comb begin
    fwd_rs1 = idex_rs1_data;
    fwd_rs2 = idex_rs2_data;
    if (exmem_reg_write && !exmem_mem_read && exmem_rd != 5'd0 && exmem_rd == idex_rs1)
      fwd_rs1 = exmem_alu;
    else if (memwb_reg_write && memwb_rd != 5'd0 && memwb_rd == idex_rs1)
      fwd_rs1 = memwb_data;

    if (exmem_reg_write && !exmem_mem_read && exmem_rd != 5'd0 && exmem_rd == idex_rs2)
      fwd_rs2 = exmem_alu;
    else if (memwb_reg_write && memwb_rd != 5'd0 && memwb_rd == idex_rs2)
      fwd_rs2 = memwb_data;
  end

  logic [31:0] alu_a, alu_b, alu_y;
  always_comb begin
    if (idex_lui) alu_a = 32'h0;
    else if (idex_auipc) alu_a = idex_pc;
    else alu_a = fwd_rs1;
    alu_b = idex_alu_src_imm ? idex_imm : fwd_rs2;
  end

  alu u_alu (.a(alu_a), .b(alu_b), .op(idex_alu_op), .y(alu_y));

  logic md_start, md_busy, md_done;
  logic [31:0] md_result;
  assign md_start = idex_valid && idex_muldiv && !stall_mem;

  muldiv u_md (
      .clk(clk),
      .rst_n(rst_n),
      .start(md_start && !md_done),
      .op(idex_funct3),
      .a(fwd_rs1),
      .b(fwd_rs2),
      .busy(md_busy),
      .done(md_done),
      .result(md_result)
  );

  logic [31:0] csr_rdata, csr_wdata;
  logic csr_illegal;
  logic take_trap, take_mret;
  logic [31:0] mtvec_out, mepc_out;
  logic irq_pending;
  logic retire;

  assign csr_wdata = idex_csr_imm ? {27'h0, idex_rs1} : fwd_rs1;

  csr_file u_csr (
      .clk(clk),
      .rst_n(rst_n),
      .csr_en(idex_valid && idex_csr && !stall_mem && !md_stall && !nn_wait_stall),
      .csr_op(idex_csr_op),
      .csr_addr(idex_csr_addr),
      .csr_wdata(csr_wdata),
      .csr_rdata(csr_rdata),
      .csr_illegal(csr_illegal),
      .trap(take_trap),
      .mret(take_mret),
      .trap_pc(idex_pc),
      .trap_cause(trap_cause),
      .trap_tval(trap_tval),
      .mtvec_out(mtvec_out),
      .mepc_out(mepc_out),
      .irq_pending(irq_pending),
      .timer_irq(timer_irq),
      .retire(retire)
  );

  logic [31:0] trap_cause, trap_tval;
  logic ex_misalign;
  logic [31:0] ex_addr;
  assign ex_addr = alu_y;

  always_comb begin
    ex_misalign = 1'b0;
    if (idex_valid && (idex_mem_read || idex_mem_write)) begin
      unique case (idex_funct3[1:0])
        2'b01: ex_misalign = ex_addr[0];
        2'b10: ex_misalign = |ex_addr[1:0];
        default: ex_misalign = 1'b0;
      endcase
    end
    if (idex_valid && (idex_jal || idex_branch || idex_jalr)) begin
      // target checked below
    end
  end

  logic branch_taken;
  always_comb begin
    branch_taken = 1'b0;
    if (idex_valid && idex_branch) begin
      unique case (idex_funct3)
        3'b000: branch_taken = (fwd_rs1 == fwd_rs2);
        3'b001: branch_taken = (fwd_rs1 != fwd_rs2);
        3'b100: branch_taken = ($signed(fwd_rs1) < $signed(fwd_rs2));
        3'b101: branch_taken = ($signed(fwd_rs1) >= $signed(fwd_rs2));
        3'b110: branch_taken = (fwd_rs1 < fwd_rs2);
        3'b111: branch_taken = (fwd_rs1 >= fwd_rs2);
        default: branch_taken = 1'b0;
      endcase
    end
  end

  logic [31:0] jalr_target, br_target;
  assign br_target   = idex_pc + idex_imm;
  assign jalr_target = (fwd_rs1 + idex_imm) & ~32'd1;

  logic nn_wait_stall;
  assign nn_wait_stall = idex_valid && idex_nn_wait && nn_busy;

  logic md_stall;
  assign md_stall = idex_valid && idex_muldiv && !md_done;

  always_comb begin
    take_trap = 1'b0;
    take_mret = 1'b0;
    trap_cause = 32'h0;
    trap_tval  = 32'h0;
    if (idex_valid && !stall_mem && !md_stall && !nn_wait_stall) begin
      if (irq_pending) begin
        take_trap = 1'b1;
        trap_cause = 32'h8000_0007;
      end else if (idex_illegal || (idex_csr && csr_illegal)) begin
        take_trap = 1'b1;
        trap_cause = 32'd2;
        trap_tval = 32'h0;
      end else if (idex_ecall) begin
        take_trap = 1'b1;
        trap_cause = 32'd11;
      end else if (idex_ebreak) begin
        take_trap = 1'b1;
        trap_cause = 32'd3;
      end else if (ex_misalign && idex_mem_read) begin
        take_trap = 1'b1;
        trap_cause = 32'd4;
        trap_tval = ex_addr;
      end else if (ex_misalign && idex_mem_write) begin
        take_trap = 1'b1;
        trap_cause = 32'd6;
        trap_tval = ex_addr;
      end else if ((idex_jal || branch_taken) && br_target[1:0] != 2'b00) begin
        take_trap = 1'b1;
        trap_cause = 32'd0;
        trap_tval = br_target;
      end else if (idex_jalr && jalr_target[1:0] != 2'b00) begin
        take_trap = 1'b1;
        trap_cause = 32'd0;
        trap_tval = jalr_target;
      end else if (idex_mret) begin
        take_mret = 1'b1;
      end
    end
  end

  always_comb begin
    redirect = 1'b0;
    redirect_pc = 32'h0;
    if (take_trap) begin
      redirect = 1'b1;
      redirect_pc = mtvec_out;
    end else if (take_mret) begin
      redirect = 1'b1;
      redirect_pc = mepc_out;
    end else if (idex_valid && !stall_mem && !md_stall && !nn_wait_stall && (idex_jal || branch_taken)) begin
      redirect = 1'b1;
      redirect_pc = br_target;
    end else if (idex_valid && !stall_mem && !md_stall && !nn_wait_stall && idex_jalr) begin
      redirect = 1'b1;
      redirect_pc = jalr_target;
    end
  end

  // NN custom ops in EX
  always_comb begin
    nn_req   = 1'b0;
    nn_we    = 1'b0;
    nn_addr  = 8'h0;
    nn_wdata = 32'h0;
    if (idex_valid && idex_nn && !stall_mem && !md_stall && !nn_wait_stall && !take_trap) begin
      unique case (idex_funct3)
        3'b000: begin // nn.wr: addr = rs2[7:0], data = rs1
          nn_req = 1'b1;
          nn_we  = 1'b1;
          nn_addr = fwd_rs2[7:0];
          nn_wdata = fwd_rs1;
        end
        3'b001: begin // nn.rd: addr = rs1[7:0]
          nn_req = 1'b1;
          nn_we  = 1'b0;
          nn_addr = fwd_rs1[7:0];
        end
        3'b010: begin // nn.go: write CTRL.GO
          nn_req = 1'b1;
          nn_we  = 1'b1;
          nn_addr = 8'h04;
          nn_wdata = 32'h1;
        end
        3'b011: begin // nn.wait: read STATUS
          nn_req = 1'b1;
          nn_we  = 1'b0;
          nn_addr = 8'h08;
        end
        default: ;
      endcase
    end
  end

  logic [31:0] ex_result;
  always_comb begin
    if (idex_muldiv) ex_result = md_result;
    else if (idex_nn) ex_result = nn_rdata;
    else if (idex_csr) ex_result = csr_rdata;
    else if (idex_jal || idex_jalr) ex_result = idex_pc + 32'd4;
    else ex_result = alu_y;
  end

  // ---------------------------------------------------------------------
  // EX/MEM
  // ---------------------------------------------------------------------
  logic [31:0] exmem_pc, exmem_wdata;
  logic [2:0]  exmem_funct3;
  logic        exmem_valid, exmem_mem_write;
  logic [1:0]  exmem_wb_sel;
  logic [31:0] exmem_csr;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      exmem_valid <= 1'b0;
      exmem_reg_write <= 1'b0;
      exmem_mem_read <= 1'b0;
      exmem_mem_write <= 1'b0;
    end else if (flush_ex) begin
      exmem_valid <= 1'b0;
      exmem_reg_write <= 1'b0;
      exmem_mem_read <= 1'b0;
      exmem_mem_write <= 1'b0;
    end else if (!stall_mem) begin
      exmem_pc        <= idex_pc;
      exmem_alu       <= ex_result;
      exmem_rs2_fwd   <= fwd_rs2;
      exmem_rd        <= idex_rd;
      exmem_funct3    <= idex_funct3;
      exmem_valid     <= idex_valid && !md_stall && !nn_wait_stall;
      exmem_reg_write <= idex_reg_write && idex_valid && !take_trap && !md_stall && !nn_wait_stall;
      exmem_mem_read  <= idex_mem_read && idex_valid && !take_trap && !ex_misalign;
      exmem_mem_write <= idex_mem_write && idex_valid && !take_trap && !ex_misalign;
      exmem_wb_sel    <= idex_wb_sel;
      exmem_csr       <= csr_rdata;
      exmem_wdata     <= fwd_rs2;
    end
  end

  // ---------------------------------------------------------------------
  // MEM
  // ---------------------------------------------------------------------
  logic [3:0] wstrb;
  logic [31:0] wdata_shifted;
  always_comb begin
    wstrb = 4'b0000;
    wdata_shifted = exmem_wdata;
    unique case (exmem_funct3[1:0])
      2'b00: begin
        wstrb = 4'b0001 << exmem_alu[1:0];
        wdata_shifted = {4{exmem_wdata[7:0]}};
      end
      2'b01: begin
        wstrb = exmem_alu[1] ? 4'b1100 : 4'b0011;
        wdata_shifted = {2{exmem_wdata[15:0]}};
      end
      default: begin
        wstrb = 4'b1111;
        wdata_shifted = exmem_wdata;
      end
    endcase
  end

  assign dmem_req   = exmem_valid && (exmem_mem_read || exmem_mem_write);
  assign dmem_we    = exmem_mem_write;
  assign dmem_addr  = exmem_alu;
  assign dmem_wdata = wdata_shifted;
  assign dmem_wstrb = wstrb;

  logic mem_wait;
  assign mem_wait = dmem_req && !dmem_ready;

  logic [31:0] load_data;
  logic [31:0] rshift;
  assign rshift = dmem_rdata >> (8 * exmem_alu[1:0]);
  always_comb begin
    unique case (exmem_funct3)
      3'b000: load_data = {{24{rshift[7]}}, rshift[7:0]};
      3'b001: load_data = {{16{rshift[15]}}, rshift[15:0]};
      3'b010: load_data = dmem_rdata;
      3'b100: load_data = {24'h0, rshift[7:0]};
      3'b101: load_data = {16'h0, rshift[15:0]};
      default: load_data = dmem_rdata;
    endcase
  end

  // ---------------------------------------------------------------------
  // MEM/WB
  // ---------------------------------------------------------------------
  logic        memwb_valid;
  logic [1:0]  memwb_wb_sel;
  logic [31:0] memwb_alu, memwb_mem;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      memwb_valid <= 1'b0;
      memwb_reg_write <= 1'b0;
    end else if (!stall_mem) begin
      memwb_valid     <= exmem_valid;
      memwb_reg_write <= exmem_reg_write && exmem_valid;
      memwb_rd        <= exmem_rd;
      memwb_alu       <= exmem_alu;
      memwb_mem       <= load_data;
      memwb_wb_sel    <= exmem_wb_sel;
    end
  end

  always_comb begin
    unique case (memwb_wb_sel)
      2'd1: memwb_data = memwb_mem;
      default: memwb_data = memwb_alu;
    endcase
  end

  assign wb_we   = memwb_reg_write && memwb_valid;
  assign wb_rd   = memwb_rd;
  assign wb_data = memwb_data;
  assign retire  = memwb_valid && !stall_mem;
  assign dbg_retire = retire;

  // ---------------------------------------------------------------------
  // Hazard / stall / flush
  // ---------------------------------------------------------------------
  assign stall_mem = mem_wait;
  assign stall_ex  = stall_mem || md_stall || nn_wait_stall;
  assign stall_id  = stall_ex || load_use;
  assign stall_if  = stall_id;
  assign flush_if  = redirect;
  assign flush_id  = redirect || (load_use && !stall_ex);
  assign flush_ex  = take_trap || take_mret;
endmodule

`include "defs.vh"
// Main controller (ID stage). Decodes the class instruction list
// ("MIPS Commands 10-29-17.xlsx") into the WB, MEM and EX control groups that
// ride down the pipeline, plus the ID-stage branch signals.
// Signal names in brackets are the spreadsheet's column names.
module control (
    input  wire [31:0] instr,
    // ID stage
    output reg  [1:0]  branch,     // [PC_src] PC_PLUS4 / PC_BRANCH / PC_JR / PC_JUMP
    output reg  [2:0]  br_cond,    // [Comp_op] to comparator
    // WB group
    output reg         reg_write,  // [RegWrite]
    output reg  [1:0]  mem_to_reg, // [MemtoReg]
    output reg         jal,        // [jal]
    // MEM group
    output reg         mem_read,   // [MemRead]
    output reg         mem_write,  // [MemWrite]
    // EX group
    output reg  [4:0]  alu_op,     // [ALUOp]
    output reg         alu_src_a,  // [ALUsrcA] mux 13: 0 = rs, 1 = rt
    output reg         alu_src_b,  // [ALUsrcB] mux 0:  0 = rt, 1 = immediate
    output reg         reg_dst,    // [RegDst]  mux 6:  0 = rt, 1 = rd
    output reg         hi_write,   // [HiUpdate]
    output reg         lo_write,   // [LoUpdate]
    output reg         hilo_sel,   // [HIorLO]    mux 8: 1 = HI, 0 = LO
    output reg         hilo_read,  // [AluOutput] mux 7: 1 = mfhi/mflo result
    output reg  [1:0]  store_sel,  // [DataSelWrite] mux 12-11
    output reg         mov,        // [mov]
    output reg         mov_nz,     // [n/z] 0 = movz, 1 = movn
    output reg         illegal
);
    wire [5:0] opc   = instr[31:26];
    wire [5:0] funct = instr[5:0];
    wire [4:0] rs    = instr[25:21];
    wire [4:0] rt    = instr[20:16];
    wire [4:0] sa    = instr[10:6];

    always @(*) begin
        branch = `PC_PLUS4; br_cond = `BR_NONE;
        reg_write = 1'b0; mem_to_reg = `WB_ALU; jal = 1'b0;
        mem_read = 1'b0; mem_write = 1'b0;
        alu_op = `ALU_ADD; alu_src_a = 1'b0; alu_src_b = 1'b0; reg_dst = 1'b0;
        hi_write = 1'b0; lo_write = 1'b0; hilo_sel = 1'b0; hilo_read = 1'b0;
        store_sel = `ST_WORD; mov = 1'b0; mov_nz = 1'b0; illegal = 1'b0;

        case (opc)
        6'h00: begin // SPECIAL
            reg_dst = 1'b1; reg_write = 1'b1;
            case (funct)
                6'h00: begin alu_op = `ALU_SLL; alu_src_a = 1; alu_src_b = 1; end   // sll (and nop)
                6'h02: begin alu_src_a = 1; alu_src_b = 1;                          // srl / rotr
                             alu_op = instr[21] ? `ALU_ROTR : `ALU_SRL; end
                6'h03: begin alu_op = `ALU_SRA; alu_src_a = 1; alu_src_b = 1; end
                6'h04: alu_op = `ALU_SLLV;
                6'h06: alu_op = instr[6] ? `ALU_ROTRV : `ALU_SRLV;                  // srlv / rotrv
                6'h07: alu_op = `ALU_SRAV;
                6'h08: begin reg_write = 0; branch = `PC_JR; br_cond = `BR_ALWAYS; end // jr
                6'h0A: begin alu_op = `ALU_PASSA; mov = 1; mov_nz = 0; end         // movz
                6'h0B: begin alu_op = `ALU_PASSA; mov = 1; mov_nz = 1; end         // movn
                6'h0D: reg_write = 0;                                                // break: test-bench halt marker only
                6'h10: begin hilo_read = 1; hilo_sel = 1; end                        // mfhi
                6'h11: begin reg_write = 0; alu_op = `ALU_MTHI;  hi_write = 1; end   // mthi
                6'h12: begin hilo_read = 1; hilo_sel = 0; end                        // mflo
                6'h13: begin reg_write = 0; alu_op = `ALU_PASSA; lo_write = 1; end   // mtlo
                6'h18: begin reg_write = 0; alu_op = `ALU_MULT;  hi_write = 1; lo_write = 1; end
                6'h19: begin reg_write = 0; alu_op = `ALU_MULTU; hi_write = 1; lo_write = 1; end
                6'h20, 6'h21: alu_op = `ALU_ADD;   // add, addu (no overflow trap)
                6'h22: alu_op = `ALU_SUB;
                6'h24: alu_op = `ALU_AND;
                6'h25: alu_op = `ALU_OR;
                6'h26: alu_op = `ALU_XOR;
                6'h27: alu_op = `ALU_NOR;
                6'h2A: alu_op = `ALU_SLT;
                6'h2B: alu_op = `ALU_SLTU;
                default: begin reg_write = 0; illegal = 1; end
            endcase
        end
        6'h1C: begin // SPECIAL2
            case (funct)
                6'h00: begin alu_op = `ALU_MADD; hi_write = 1; lo_write = 1; end
                6'h04: begin alu_op = `ALU_MSUB; hi_write = 1; lo_write = 1; end
                6'h02: begin alu_op = `ALU_MULTU; reg_dst = 1; reg_write = 1; end   // mul: low 32 bits
                default: illegal = 1;
            endcase
        end
        6'h1F: begin // SPECIAL3: seb / seh
            if (funct == 6'h20 && (sa == 5'h10 || sa == 5'h18)) begin
                reg_write = 1; reg_dst = 1; alu_src_a = 1;
                alu_op = (sa == 5'h10) ? `ALU_SEB : `ALU_SEH;
            end else illegal = 1;
        end
        6'h01: begin // REGIMM: bltz / bgez
            branch = `PC_BRANCH;
            br_cond = (rt == 5'd1) ? `BR_GEZ : `BR_LTZ;
            if (rt != 5'd0 && rt != 5'd1) begin branch = `PC_PLUS4; illegal = 1; end
        end
        6'h02: begin branch = `PC_JUMP; br_cond = `BR_ALWAYS; end                         // j
        6'h03: begin branch = `PC_JUMP; br_cond = `BR_ALWAYS; jal = 1; reg_write = 1; end // jal
        6'h04: begin branch = `PC_BRANCH; br_cond = `BR_EQ;  end            // beq
        6'h05: begin branch = `PC_BRANCH; br_cond = `BR_NE;  end            // bne
        6'h06: begin branch = `PC_BRANCH; br_cond = `BR_LEZ; end            // blez
        6'h07: begin branch = `PC_BRANCH; br_cond = `BR_GTZ; end            // bgtz
        6'h08, 6'h09: begin reg_write = 1; alu_src_b = 1; alu_op = `ALU_ADD;  end // addi, addiu
        6'h0A: begin reg_write = 1; alu_src_b = 1; alu_op = `ALU_SLT;  end  // slti
        6'h0B: begin reg_write = 1; alu_src_b = 1; alu_op = `ALU_SLTU; end  // sltiu
        6'h0C: begin reg_write = 1; alu_src_b = 1; alu_op = `ALU_ANDI; end  // andi
        6'h0D: begin reg_write = 1; alu_src_b = 1; alu_op = `ALU_ORI;  end  // ori
        6'h0E: begin reg_write = 1; alu_src_b = 1; alu_op = `ALU_XORI; end  // xori
        6'h0F: begin reg_write = 1; alu_src_b = 1; alu_op = `ALU_LUI;  end  // lui
        6'h20: begin reg_write = 1; alu_src_b = 1; mem_read = 1; mem_to_reg = `WB_BYTE; end // lb
        6'h21: begin reg_write = 1; alu_src_b = 1; mem_read = 1; mem_to_reg = `WB_HALF; end // lh
        6'h23: begin reg_write = 1; alu_src_b = 1; mem_read = 1; mem_to_reg = `WB_WORD; end // lw
        6'h28: begin alu_src_b = 1; mem_write = 1; store_sel = `ST_BYTE; end // sb
        6'h29: begin alu_src_b = 1; mem_write = 1; store_sel = `ST_HALF; end // sh
        6'h2B: begin alu_src_b = 1; mem_write = 1; store_sel = `ST_WORD; end // sw
        default: illegal = 1;
        endcase
    end
endmodule

`include "defs.vh"
// 5-stage pipelined MIPS processor (IF / ID / EX / MEM / WB), built from
// processor_brandonblack_test.png.
//  - Branches and jumps resolve in ID (comparator fed by ID forwarding muxes).
//  - A taken branch/jump squashes the one wrongly fetched instruction: its PC
//    choice is latched into ID/EX ("EX_BranchResult") and the hazard unit
//    bubbles the instruction in ID on the next cycle. No delay slot.
//  - HI/LO are written in EX from the 64-bit ALU output.
module mips_pipeline #(parameter IMEM_INIT = "program.hex") (
    input  wire        clk,
    input  wire        rst,
    // observation ports (handy for an FPGA board or a logic analyzer)
    output wire [31:0] dbg_pc,
    output wire        dbg_wb_en,
    output wire [4:0]  dbg_wb_reg,
    output wire [31:0] dbg_wb_value
);
    // ================================================================ IF
    reg  [31:0] pc;
    wire [31:0] pc_plus4 = pc + 32'd4;
    wire [31:0] if_instr;
    wire        pc_write, ifid_write, bubble;
    wire [1:0]  pc_src;
    wire [31:0] branch_target, jump_target, jr_target;
    reg  [31:0] next_pc;

    imem #(.INIT(IMEM_INIT)) u_imem (.addr(pc), .instr(if_instr));

    always @(*) begin
        case (pc_src)                     // 4-way next-PC mux
            `PC_PLUS4:  next_pc = pc_plus4;
            `PC_BRANCH: next_pc = branch_target;
            `PC_JR:     next_pc = jr_target;
            `PC_JUMP:   next_pc = jump_target;
        endcase
    end

    always @(posedge clk) begin
        if (rst)           pc <= 32'b0;
        else if (pc_write) pc <= next_pc;
    end

    // ================================================================ IF/ID
    reg [31:0] ifid_instr, ifid_pc4;
    always @(posedge clk) begin
        if (rst) begin
            ifid_instr <= 32'b0; ifid_pc4 <= 32'b0;
        end else if (ifid_write) begin
            ifid_instr <= if_instr; ifid_pc4 <= pc_plus4;
        end
    end

    // ================================================================ ID
    wire [4:0]  id_rs = ifid_instr[25:21];
    wire [4:0]  id_rt = ifid_instr[20:16];
    wire [4:0]  id_rd = ifid_instr[15:11];

    wire [1:0]  c_branch, c_mem_to_reg, c_store_sel;
    wire [2:0]  c_br_cond;
    wire [4:0]  c_alu_op;
    wire c_reg_write, c_jal, c_mem_read, c_mem_write;
    wire c_alu_src_a, c_alu_src_b, c_reg_dst, c_hi_write, c_lo_write;
    wire c_hilo_sel, c_hilo_read, c_mov, c_mov_nz, c_illegal;

    control u_ctrl (
        .instr(ifid_instr), .branch(c_branch), .br_cond(c_br_cond),
        .reg_write(c_reg_write), .mem_to_reg(c_mem_to_reg), .jal(c_jal),
        .mem_read(c_mem_read), .mem_write(c_mem_write),
        .alu_op(c_alu_op), .alu_src_a(c_alu_src_a), .alu_src_b(c_alu_src_b), .reg_dst(c_reg_dst),
        .hi_write(c_hi_write), .lo_write(c_lo_write), .hilo_sel(c_hilo_sel), .hilo_read(c_hilo_read),
        .store_sel(c_store_sel), .mov(c_mov), .mov_nz(c_mov_nz), .illegal(c_illegal));

    // register file (written from WB)
    wire        wb_reg_write;
    wire [4:0]  wb_reg_dst;
    wire [31:0] wb_value;
    wire [31:0] rf_rd1, rf_rd2;
    regfile u_rf (.clk(clk), .rst(rst), .ra1(id_rs), .ra2(id_rt), .rd1(rf_rd1), .rd2(rf_rd2),
                  .we(wb_reg_write), .wa(wb_reg_dst), .wd(wb_value));

    // sign extender (andi/ori/xori zero-extend inside the ALU)
    wire [31:0] id_imm = {{16{ifid_instr[15]}}, ifid_instr[15:0]};

    // ID forwarding muxes (green) -> comparator and jr target
    wire        fwd_id_a, fwd_id_b;
    wire [31:0] mem_fwd_value;                   // EX/MEM value for forwarding
    wire [31:0] id_a = fwd_id_a ? mem_fwd_value : rf_rd1;
    wire [31:0] id_b = fwd_id_b ? mem_fwd_value : rf_rd2;

    wire br_taken;
    comparator u_cmp (.cond(c_br_cond), .a(id_a), .b(id_b), .taken(br_taken));

    // branch adder: (PC+4) + (signext(imm) << 2)
    assign branch_target = ifid_pc4 + {{14{ifid_instr[15]}}, ifid_instr[15:0], 2'b00};
    // jump: instr[25:0] << 2, sign-extended to 32 bits (as drawn)
    assign jump_target   = {{4{ifid_instr[25]}}, ifid_instr[25:0], 2'b00};
    assign jr_target     = id_a;

    // "And" gate: ID_Branch gated by the comparator result; bubbles never redirect
    wire [1:0] id_branch = bubble ? `PC_PLUS4 : c_branch;
    assign pc_src = br_taken ? id_branch : `PC_PLUS4;

    // ================================================================ ID/EX
    // WB group (RegWrite, JAL, MemToReg[1:0]) + load sign; MEM group (MemWrite, MemRead)
    reg        idex_reg_write, idex_jal, idex_mem_read, idex_mem_write;
    reg [1:0]  idex_mem_to_reg;
    // EX group
    reg [4:0]  idex_alu_op;
    reg        idex_alu_src_a, idex_alu_src_b, idex_reg_dst, idex_hi_write, idex_lo_write;
    reg        idex_hilo_sel, idex_hilo_read, idex_mov, idex_mov_nz;
    reg [1:0]  idex_store_sel;
    reg [1:0]  idex_branch_result;
    // data
    reg [31:0] idex_pc4, idex_rd1, idex_rd2, idex_imm;
    reg [4:0]  idex_rs, idex_rt, idex_rd;
    reg [31:0] idex_instr;   // for tracing only

    always @(posedge clk) begin
        if (rst || bubble) begin                 // control mux selects 0
            idex_reg_write <= 0; idex_jal <= 0;
            idex_mem_read <= 0; idex_mem_write <= 0; idex_mem_to_reg <= 0;
            idex_alu_op <= 0; idex_alu_src_a <= 0; idex_alu_src_b <= 0; idex_reg_dst <= 0;
            idex_hi_write <= 0; idex_lo_write <= 0; idex_hilo_sel <= 0; idex_hilo_read <= 0;
            idex_mov <= 0; idex_mov_nz <= 0; idex_store_sel <= 0;
            idex_branch_result <= `PC_PLUS4;
            idex_instr <= 32'b0;
        end else begin
            idex_reg_write <= c_reg_write; idex_jal <= c_jal;
            idex_mem_read <= c_mem_read; idex_mem_write <= c_mem_write; idex_mem_to_reg <= c_mem_to_reg;
            idex_alu_op <= c_alu_op; idex_alu_src_a <= c_alu_src_a; idex_alu_src_b <= c_alu_src_b;
            idex_reg_dst <= c_reg_dst; idex_hi_write <= c_hi_write; idex_lo_write <= c_lo_write;
            idex_hilo_sel <= c_hilo_sel; idex_hilo_read <= c_hilo_read;
            idex_mov <= c_mov; idex_mov_nz <= c_mov_nz; idex_store_sel <= c_store_sel;
            idex_branch_result <= pc_src;
            idex_instr <= ifid_instr;
        end
        // data fields are don't-care in a bubble; keep them simple
        idex_pc4 <= ifid_pc4; idex_rd1 <= rf_rd1; idex_rd2 <= rf_rd2; idex_imm <= id_imm;
        idex_rs <= id_rs; idex_rt <= id_rt; idex_rd <= id_rd;
    end

    // ================================================================ EX
    wire [1:0]  fwd_a, fwd_b;
    reg  [31:0] ex_a, ex_b;                // outputs of the EX forwarding muxes
    reg  [31:0] mem_alu, mem_pc4;          // EX/MEM fields (declared early for forwarding)
    always @(*) begin
        case (fwd_a)
            2'd0: ex_a = idex_rd1;
            2'd1: ex_a = wb_value;
            2'd2: ex_a = mem_alu;
            2'd3: ex_a = mem_pc4;
        endcase
        case (fwd_b)
            2'd0: ex_b = idex_rd2;
            2'd1: ex_b = wb_value;
            2'd2: ex_b = mem_alu;
            2'd3: ex_b = mem_pc4;
        endcase
    end

    wire [31:0] alu_in_a = idex_alu_src_a ? ex_b : ex_a;       // mux 13
    wire [31:0] alu_in_b = idex_alu_src_b ? idex_imm : ex_b;   // mux 0

    reg  [31:0] hi, lo;
    wire [63:0] alu_y;
    alu u_alu (.op(idex_alu_op), .a(alu_in_a), .b(alu_in_b), .hi(hi), .lo(lo), .y(alu_y));

    always @(posedge clk) begin                                // muxes 10 / 9
        if (rst) begin hi <= 0; lo <= 0; end
        else begin
            if (idex_hi_write) hi <= alu_y[63:32];
            if (idex_lo_write) lo <= alu_y[31:0];
        end
    end
    wire [31:0] hilo_out   = idex_hilo_sel ? hi : lo;          // mux 8
    wire [31:0] ex_result  = idex_hilo_read ? hilo_out : alu_y[31:0];  // mux 7

    // store data (mux 12-11)
    reg [31:0] ex_store;
    always @(*) begin
        case (idex_store_sel)
            `ST_BYTE: ex_store = {24'b0, ex_b[7:0]};
            `ST_HALF: ex_store = {16'b0, ex_b[15:0]};
            default:  ex_store = ex_b;
        endcase
    end

    // destination register: mux 6 (rt/rd) then $31 for jal
    wire [4:0] ex_reg_dst = idex_jal ? 5'd31 : (idex_reg_dst ? idex_rd : idex_rt);

    // movz / movn: "= 0?" on rt, inverter, and the two RegWrite muxes
    wire rt_is_zero   = (ex_b == 32'b0);
    wire mov_cond     = idex_mov_nz ? !rt_is_zero : rt_is_zero;
    wire ex_reg_write = idex_mov ? mov_cond : idex_reg_write;

    // ================================================================ EX/MEM
    reg        mem_reg_write, mem_jal, mem_mem_read, mem_mem_write;
    reg [1:0]  mem_mem_to_reg, mem_store_sel;
    reg [31:0] mem_store;
    reg [4:0]  mem_reg_dst;
    reg [31:0] mem_instr;
    always @(posedge clk) begin
        if (rst) begin
            mem_reg_write <= 0; mem_jal <= 0;
            mem_mem_read <= 0; mem_mem_write <= 0; mem_mem_to_reg <= 0; mem_store_sel <= 0;
            mem_alu <= 0; mem_pc4 <= 0; mem_store <= 0; mem_reg_dst <= 0; mem_instr <= 0;
        end else begin
            mem_reg_write <= ex_reg_write; mem_jal <= idex_jal;
            mem_mem_read <= idex_mem_read; mem_mem_write <= idex_mem_write;
            mem_mem_to_reg <= idex_mem_to_reg; mem_store_sel <= idex_store_sel;
            mem_alu <= ex_result; mem_pc4 <= idex_pc4; mem_store <= ex_store;
            mem_reg_dst <= ex_reg_dst; mem_instr <= idex_instr;
        end
    end
    assign mem_fwd_value = mem_jal ? mem_pc4 : mem_alu;

    // ================================================================ MEM
    wire [31:0] mem_rdata;
    dmem u_dmem (.clk(clk), .mem_read(mem_mem_read), .mem_write(mem_mem_write),
                 .size(mem_store_sel), .addr(mem_alu), .wdata(mem_store), .rdata(mem_rdata));

    // ================================================================ MEM/WB
    reg        wb_reg_write_r, wb_jal;
    reg [1:0]  wb_mem_to_reg;
    reg [31:0] wb_rdata, wb_alu, wb_pc4;
    reg [4:0]  wb_reg_dst_r;
    reg [31:0] wb_instr;
    always @(posedge clk) begin
        if (rst) begin
            wb_reg_write_r <= 0; wb_jal <= 0; wb_mem_to_reg <= 0;
            wb_rdata <= 0; wb_alu <= 0; wb_pc4 <= 0; wb_reg_dst_r <= 0; wb_instr <= 0;
        end else begin
            wb_reg_write_r <= mem_reg_write; wb_jal <= mem_jal;
            wb_mem_to_reg <= mem_mem_to_reg; wb_rdata <= mem_rdata; wb_alu <= mem_alu;
            wb_pc4 <= mem_pc4; wb_reg_dst_r <= mem_reg_dst; wb_instr <= mem_instr;
        end
    end

    // ================================================================ WB
    wire [31:0] ext_b = {{24{wb_rdata[7]}},  wb_rdata[7:0]};    // lb
    wire [31:0] ext_h = {{16{wb_rdata[15]}}, wb_rdata[15:0]};   // lh
    reg  [31:0] wb_mem_mux;
    always @(*) begin
        case (wb_mem_to_reg)
            `WB_ALU:  wb_mem_mux = wb_alu;
            `WB_WORD: wb_mem_mux = wb_rdata;
            `WB_HALF: wb_mem_mux = ext_h;
            `WB_BYTE: wb_mem_mux = ext_b;
        endcase
    end
    assign wb_value     = wb_jal ? wb_pc4 : wb_mem_mux;
    assign wb_reg_write = wb_reg_write_r;
    assign wb_reg_dst   = wb_reg_dst_r;

    assign dbg_pc       = pc;
    assign dbg_wb_en    = wb_reg_write;
    assign dbg_wb_reg   = wb_reg_dst;
    assign dbg_wb_value = wb_value;

    // ================================================================ units
    hazard_unit u_hazard (
        .id_rs(id_rs), .id_rt(id_rt), .id_branch(c_branch),
        .ex_reg_write(ex_reg_write), .ex_reg_dst(ex_reg_dst), .mem_reg_dst(mem_reg_dst),
        .ex_mem_read(idex_mem_read), .mem_mem_read(mem_mem_read),
        .ex_branch_result(idex_branch_result),
        .pc_write(pc_write), .ifid_write(ifid_write), .bubble(bubble));

    forwarding_unit u_fwd (
        .id_rs(id_rs), .id_rt(id_rt), .ex_rs(idex_rs), .ex_rt(idex_rt),
        .mem_reg_write(mem_reg_write), .mem_mem_read(mem_mem_read), .mem_jal(mem_jal),
        .mem_reg_dst(mem_reg_dst), .wb_reg_write(wb_reg_write), .wb_reg_dst(wb_reg_dst),
        .fwd_a(fwd_a), .fwd_b(fwd_b), .fwd_id_a(fwd_id_a), .fwd_id_b(fwd_id_b));
endmodule

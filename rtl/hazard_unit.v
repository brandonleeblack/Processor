`include "defs.vh"
// Hazard detection unit (red on the schematic).
// Outputs drive the PC write enable, the IF/ID write enable and the control
// mux that turns the ID-stage instruction into a bubble.
module hazard_unit (
    input  wire [4:0] id_rs,
    input  wire [4:0] id_rt,
    input  wire [1:0] id_branch,        // ID_Branch (raw from controller)
    input  wire       ex_reg_write,     // EX_RegWrite (after the movz/movn mux)
    input  wire [4:0] ex_reg_dst,       // EX/MEM_RegDst (EX half)
    input  wire [4:0] mem_reg_dst,      //                (MEM half)
    input  wire       ex_mem_read,      // EX/MEM_MemRead (EX half)
    input  wire       mem_mem_read,     //                (MEM half)
    input  wire [1:0] ex_branch_result, // PC source chosen by the instruction now in EX
    output wire       pc_write,
    output wire       ifid_write,
    output wire       bubble            // 1 = feed zeros into ID/EX control
);
    // The instruction in EX redirected the PC last cycle, so the instruction now
    // in ID was fetched from the wrong path: squash it.
    wire squash = (ex_branch_result != `PC_PLUS4);

    wire ex_hit_rs  = (ex_reg_dst  != 5'd0) && (ex_reg_dst  == id_rs);
    wire ex_hit_rt  = (ex_reg_dst  != 5'd0) && (ex_reg_dst  == id_rt);
    wire mem_hit_rs = (mem_reg_dst != 5'd0) && (mem_reg_dst == id_rs);
    wire mem_hit_rt = (mem_reg_dst != 5'd0) && (mem_reg_dst == id_rt);

    // Load-use: a load in EX feeds the instruction in ID.
    wire load_use = ex_mem_read && (ex_hit_rs || ex_hit_rt);

    // Branches / jr resolve in ID, so they need their operands a stage earlier:
    //  - result still being computed in EX -> wait one cycle
    //  - load in MEM                        -> wait one cycle (data at end of MEM)
    wire uses_cmp = (id_branch == `PC_BRANCH) || (id_branch == `PC_JR);
    wire br_ex    = uses_cmp && ex_reg_write && (ex_hit_rs || ex_hit_rt);
    wire br_mem   = uses_cmp && mem_mem_read && (mem_hit_rs || mem_hit_rt);

    wire stall = !squash && (load_use || br_ex || br_mem);

    assign pc_write   = !stall;
    assign ifid_write = !stall;
    assign bubble     = stall || squash;
endmodule

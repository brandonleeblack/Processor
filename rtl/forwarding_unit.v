// Forwarding unit (green on the schematic).
// EX-stage forwarding mux select: 0 = register file value, 1 = MEM/WB writeback
// value, 2 = EX/MEM ALU result, 3 = EX/MEM PC+4 (a jal in MEM).
// ID-stage (comparator / jr) forwarding: 1 = EX/MEM value. MEM/WB values reach ID
// through the register file's write-then-read bypass.
module forwarding_unit (
    input  wire [4:0] id_rs,
    input  wire [4:0] id_rt,
    input  wire [4:0] ex_rs,
    input  wire [4:0] ex_rt,
    input  wire       mem_reg_write,
    input  wire       mem_mem_read,
    input  wire       mem_jal,
    input  wire [4:0] mem_reg_dst,
    input  wire       wb_reg_write,
    input  wire [4:0] wb_reg_dst,
    output reg  [1:0] fwd_a,
    output reg  [1:0] fwd_b,
    output wire       fwd_id_a,
    output wire       fwd_id_b
);
    wire mem_ok = mem_reg_write && !mem_mem_read && (mem_reg_dst != 5'd0);
    wire wb_ok  = wb_reg_write && (wb_reg_dst != 5'd0);
    wire [1:0] mem_src = mem_jal ? 2'd3 : 2'd2;

    always @(*) begin
        if      (mem_ok && mem_reg_dst == ex_rs) fwd_a = mem_src;
        else if (wb_ok  && wb_reg_dst  == ex_rs) fwd_a = 2'd1;
        else                                     fwd_a = 2'd0;
        if      (mem_ok && mem_reg_dst == ex_rt) fwd_b = mem_src;
        else if (wb_ok  && wb_reg_dst  == ex_rt) fwd_b = 2'd1;
        else                                     fwd_b = 2'd0;
    end
    assign fwd_id_a = mem_ok && (mem_reg_dst == id_rs);
    assign fwd_id_b = mem_ok && (mem_reg_dst == id_rt);
endmodule

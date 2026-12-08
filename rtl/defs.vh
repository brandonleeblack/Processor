// Shared encodings for the pipelined MIPS processor.
`ifndef MIPS_DEFS_VH
`define MIPS_DEFS_VH

// ALU operations (5-bit "ALUOp", label "5 - 1" on the schematic).
// Codes follow the class spreadsheet "MIPS Commands 10-29-17.xlsx" (ALU OP column).
`define ALU_OR     5'd1
`define ALU_ADD    5'd2
`define ALU_AND    5'd3
`define ALU_MULTU  5'd4   // 64-bit unsigned product (mul uses the low 32 bits)
`define ALU_SUB    5'd5
`define ALU_SLT    5'd6
`define ALU_MADD   5'd7   // {HI,LO} + A*B (signed)
`define ALU_MSUB   5'd8   // {HI,LO} - A*B (signed)
`define ALU_PASSA  5'd9   // A           (mtlo, movz, movn)
`define ALU_SLLV   5'd10  // B << A[4:0]
`define ALU_SRLV   5'd11  // B >> A[4:0]
`define ALU_MTHI   5'd12  // {A, 32'b0}
`define ALU_XORI   5'd13  // A ^ zero-extended B[15:0]   (not in the sheet, see README)
`define ALU_ROTRV  5'd14  // B rotated right by A[4:0]
`define ALU_XOR    5'd15
`define ALU_SEH    5'd16  // sign-extend A[15:0]
`define ALU_SLL    5'd17  // A << B[10:6]  (shamt from the immediate field)
`define ALU_SRL    5'd18
`define ALU_SEB    5'd19  // sign-extend A[7:0]
`define ALU_NOR    5'd20
`define ALU_ROTR   5'd21  // A rotated right by B[10:6]
`define ALU_SRAV   5'd22
`define ALU_SRA    5'd23
`define ALU_SLTU   5'd24
`define ALU_MULT   5'd25  // 64-bit signed product
`define ALU_ANDI   5'd26  // A & zero-extended B[15:0]
`define ALU_LUI    5'd27  // B << 16
`define ALU_ORI    5'd28  // A | zero-extended B[15:0]

// PC source (4-way next-PC mux)
`define PC_PLUS4   2'd0
`define PC_BRANCH  2'd1
`define PC_JR      2'd2
`define PC_JUMP    2'd3

// Comparator condition (Comp_op [2:0], codes from the class spreadsheet)
`define BR_NONE    3'd0
`define BR_ALWAYS  3'd1
`define BR_NE      3'd2
`define BR_EQ      3'd3
`define BR_GTZ     3'd4
`define BR_LEZ     3'd5
`define BR_GEZ     3'd6
`define BR_LTZ     3'd7

// Writeback select (MemToReg, 2 bits) -- matches the 4-input WB mux
`define WB_ALU     2'd0
`define WB_WORD    2'd1
`define WB_HALF    2'd2
`define WB_BYTE    2'd3

// Store data select (mux "12 - 11")
`define ST_WORD    2'd0
`define ST_BYTE    2'd1
`define ST_HALF    2'd2

`endif

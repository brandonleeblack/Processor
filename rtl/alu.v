`include "defs.vh"
// 64-bit output ALU. Upper half feeds HI, lower half feeds LO and the result path.
module alu (
    input  wire [4:0]  op,
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire [31:0] hi,   // current HI (for madd/msub)
    input  wire [31:0] lo,   // current LO
    output reg  [63:0] y
);
    wire signed [31:0] sa = a;
    wire signed [31:0] sb = b;
    wire signed [63:0] sprod = sa * sb;
    wire        [63:0] uprod = {32'b0, a} * {32'b0, b};
    wire        [63:0] acc   = {hi, lo};
    wire        [63:0] rot_i = {a, a} >> b[10:6];   // rotr
    wire        [63:0] rot_v = {b, b} >> a[4:0];    // rotrv

    always @(*) begin
        y = 64'b0;
        case (op)
            `ALU_OR:    y[31:0] = a | b;
            `ALU_ADD:   y[31:0] = a + b;
            `ALU_AND:   y[31:0] = a & b;
            `ALU_MULTU: y = uprod;
            `ALU_SUB:   y[31:0] = a - b;
            `ALU_SLT:   y[31:0] = {31'b0, sa < sb};
            `ALU_MADD:  y = acc + sprod;
            `ALU_MSUB:  y = acc - sprod;
            `ALU_PASSA: y = {32'b0, a};
            `ALU_SLLV:  y[31:0] = b << a[4:0];
            `ALU_SRLV:  y[31:0] = b >> a[4:0];
            `ALU_MTHI:  y = {a, 32'b0};
            `ALU_XORI:  y[31:0] = a ^ {16'b0, b[15:0]};
            `ALU_ROTRV: y[31:0] = rot_v[31:0];
            `ALU_XOR:   y[31:0] = a ^ b;
            `ALU_SEH:   y[31:0] = {{16{a[15]}}, a[15:0]};
            `ALU_SLL:   y[31:0] = a << b[10:6];
            `ALU_SRL:   y[31:0] = a >> b[10:6];
            `ALU_SEB:   y[31:0] = {{24{a[7]}}, a[7:0]};
            `ALU_NOR:   y[31:0] = ~(a | b);
            `ALU_ROTR:  y[31:0] = rot_i[31:0];
            `ALU_SRAV:  y[31:0] = sb >>> a[4:0];
            `ALU_SRA:   y[31:0] = sa >>> b[10:6];
            `ALU_SLTU:  y[31:0] = {31'b0, a < b};
            `ALU_MULT:  y = sprod;
            `ALU_ANDI:  y[31:0] = a & {16'b0, b[15:0]};
            `ALU_LUI:   y[31:0] = {b[15:0], 16'b0};
            `ALU_ORI:   y[31:0] = a | {16'b0, b[15:0]};
            default:    y = 64'b0;
        endcase
    end
endmodule

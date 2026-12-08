`include "defs.vh"
// Branch comparator in the ID stage. Operands come through the ID forwarding muxes.
module comparator (
    input  wire [2:0]  cond,
    input  wire [31:0] a,
    input  wire [31:0] b,
    output reg         taken
);
    always @(*) begin
        case (cond)
            `BR_ALWAYS: taken = 1'b1;
            `BR_EQ:     taken = (a == b);
            `BR_NE:     taken = (a != b);
            `BR_LEZ:    taken = a[31] || (a == 32'b0);
            `BR_GTZ:    taken = !a[31] && (a != 32'b0);
            `BR_LTZ:    taken = a[31];
            `BR_GEZ:    taken = !a[31];
            default:    taken = 1'b0;   // BR_NONE
        endcase
    end
endmodule

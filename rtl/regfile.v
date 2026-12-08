// 32 x 32 register file. $0 is hard-wired to zero.
// Write-then-read: a value being written back this cycle is seen by a read in
// the same cycle (the usual "write in the first half, read in the second half").
module regfile (
    input  wire        clk,
    input  wire        rst,
    input  wire [4:0]  ra1,
    input  wire [4:0]  ra2,
    output wire [31:0] rd1,
    output wire [31:0] rd2,
    input  wire        we,
    input  wire [4:0]  wa,
    input  wire [31:0] wd
);
    reg [31:0] r [0:31];
    integer i;
    always @(posedge clk) begin
        if (rst) begin
            for (i = 0; i < 32; i = i + 1) r[i] <= 32'b0;
        end else if (we && wa != 5'd0) begin
            r[wa] <= wd;
        end
    end
    assign rd1 = (ra1 == 5'd0) ? 32'b0 : (we && wa == ra1) ? wd : r[ra1];
    assign rd2 = (ra2 == 5'd0) ? 32'b0 : (we && wa == ra2) ? wd : r[ra2];
endmodule

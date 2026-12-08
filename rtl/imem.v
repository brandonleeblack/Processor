// Instruction memory: word-addressed ROM, loaded from a hex file.
module imem #(parameter WORDS = 1024, parameter INIT = "program.hex") (
    input  wire [31:0] addr,
    output wire [31:0] instr
);
    reg [31:0] mem [0:WORDS-1];
    integer i;
    initial begin
`ifndef SYNTHESIS
        for (i = 0; i < WORDS; i = i + 1) mem[i] = 32'b0;
`endif
        if (INIT != "") $readmemh(INIT, mem);
    end
    assign instr = mem[addr[31:2] % WORDS];
endmodule

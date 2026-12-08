`include "defs.vh"
// Data memory: byte-addressed, little-endian, word storage with byte enables.
// ReadData is the addressed word shifted so the addressed byte/halfword sits in
// bits [7:0] / [15:0]; the WB-stage extenders pick those bits.
module dmem #(parameter WORDS = 1024) (
    input  wire        clk,
    input  wire        mem_read,
    input  wire        mem_write,
    input  wire [1:0]  size,      // ST_WORD / ST_BYTE / ST_HALF
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    output wire [31:0] rdata
);
    reg [31:0] mem [0:WORDS-1];
    integer i;
    initial for (i = 0; i < WORDS; i = i + 1) mem[i] = 32'b0;

    wire [31:0] widx = addr[31:2] % WORDS;
    wire [1:0]  off  = addr[1:0];

    always @(posedge clk) begin
        if (mem_write) begin
            case (size)
                `ST_BYTE: case (off)
                    2'd0: mem[widx][7:0]   <= wdata[7:0];
                    2'd1: mem[widx][15:8]  <= wdata[7:0];
                    2'd2: mem[widx][23:16] <= wdata[7:0];
                    2'd3: mem[widx][31:24] <= wdata[7:0];
                endcase
                `ST_HALF: if (off[1]) mem[widx][31:16] <= wdata[15:0];
                          else        mem[widx][15:0]  <= wdata[15:0];
                default:  mem[widx] <= wdata;
            endcase
        end
    end
    assign rdata = mem_read ? (mem[widx] >> {off, 3'b000}) : 32'b0;
endmodule

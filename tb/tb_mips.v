`timescale 1ns/1ps
// Testbench: loads a program, runs until a `break` instruction reaches WB,
// then dumps registers, HI/LO and non-zero data memory words.
//   vvp sim.vvp +prog=tests/foo.hex +dump=out.txt [+trace] [+vcd=wave.vcd] [+json=trace.jsonl]
// +json writes one JSON object per cycle (pipeline contents, hazards, forwarding,
// register/memory writes) for the web pipeline viewer (viz/export_traces.py).
module tb_mips;
    reg clk = 0, rst = 1;
    always #5 clk = ~clk;

    wire [31:0] dbg_pc, dbg_wb_value;
    wire        dbg_wb_en;
    wire [4:0]  dbg_wb_reg;
    mips_pipeline #(.IMEM_INIT("")) dut (
        .clk(clk), .rst(rst), .dbg_pc(dbg_pc), .dbg_wb_en(dbg_wb_en),
        .dbg_wb_reg(dbg_wb_reg), .dbg_wb_value(dbg_wb_value));

    reg [1023:0] prog, dumpf, vcdf, jsonf;
    integer cycles, fd, i, stalls, squashes, max_cycles, jfd;
    reg trace;

    // Stage-occupancy shadow for the JSON trace (testbench only, not hardware):
    // 0 = empty (reset), 1 = real instruction, 2 = stall bubble, 3 = squash bubble.
    reg [1:0] occ_id, occ_ex, occ_mem, occ_wb;
    always @(posedge clk) begin
        if (rst) begin
            occ_id <= 0; occ_ex <= 0; occ_mem <= 0; occ_wb <= 0;
        end else begin
            if (dut.ifid_write) occ_id <= 1;
            occ_ex  <= dut.u_hazard.squash ? 2'd3 : dut.bubble ? 2'd2 : occ_id;
            occ_mem <= occ_ex;
            occ_wb  <= occ_mem;
        end
    end

    initial begin
        if (!$value$plusargs("prog=%s", prog)) begin
            $display("usage: +prog=<file.hex>"); $finish;
        end
        if (!$value$plusargs("dump=%s", dumpf)) dumpf = "dump.txt";
        if (!$value$plusargs("max=%d", max_cycles)) max_cycles = 100000;
        trace = $test$plusargs("trace");
        jfd = 0;
        if ($value$plusargs("json=%s", jsonf)) jfd = $fopen(jsonf, "w");
        if ($value$plusargs("vcd=%s", vcdf)) begin
            $dumpfile(vcdf); $dumpvars(0, tb_mips);
        end
        for (i = 0; i < 1024; i = i + 1) dut.u_imem.mem[i] = 32'b0;
        $readmemh(prog, dut.u_imem.mem);
        cycles = 0; stalls = 0; squashes = 0;
        repeat (2) @(posedge clk);
        #1 rst = 0;
    end

    always @(posedge clk) if (!rst) begin
        cycles = cycles + 1;
        if (!dut.pc_write) stalls = stalls + 1;
        if (dut.idex_branch_result != 0) squashes = squashes + 1;
        if (jfd) begin
            // values sampled just before this clock edge = what happened during the cycle
            $fwrite(jfd, "{\"c\":%0d,\"pc\":%0d,\"if\":%0d,\"npc\":%0d,\"pcsrc\":%0d,\"taken\":%0d,",
                cycles, dut.pc, dut.if_instr, dut.next_pc, dut.pc_src, dut.br_taken);
            $fwrite(jfd, "\"id\":[%0d,%0d,%0d],\"ex\":[%0d,%0d,%0d],\"mem\":[%0d,%0d,%0d],\"wb\":[%0d,%0d,%0d],",
                dut.ifid_pc4 - 4, dut.ifid_instr, occ_id, dut.idex_pc4 - 4, dut.idex_instr, occ_ex,
                dut.mem_pc4 - 4, dut.mem_instr, occ_mem, dut.wb_pc4 - 4, dut.wb_instr, occ_wb);
            $fwrite(jfd, "\"stall\":%0d,\"squash\":%0d,\"lu\":%0d,\"brex\":%0d,\"brmem\":%0d,",
                !dut.pc_write, dut.u_hazard.squash, dut.u_hazard.load_use, dut.u_hazard.br_ex, dut.u_hazard.br_mem);
            $fwrite(jfd, "\"fa\":%0d,\"fb\":%0d,\"fida\":%0d,\"fidb\":%0d,\"ida\":%0d,\"idb\":%0d,",
                dut.fwd_a, dut.fwd_b, dut.fwd_id_a, dut.fwd_id_b, dut.id_a, dut.id_b);
            $fwrite(jfd, "\"exa\":%0d,\"exb\":%0d,\"alua\":%0d,\"alub\":%0d,\"aluop\":%0d,\"exres\":%0d,\"hiw\":%0d,\"low\":%0d,\"mov\":%0d,\"exrw\":%0d,\"exdst\":%0d,",
                dut.ex_a, dut.ex_b, dut.alu_in_a, dut.alu_in_b, dut.idex_alu_op, dut.ex_result,
                dut.idex_hi_write, dut.idex_lo_write, dut.idex_mov, dut.ex_reg_write, dut.ex_reg_dst);
            $fwrite(jfd, "\"hi\":%0d,\"lo\":%0d,\"alu64\":\"%016h\",",
                dut.hi, dut.lo, dut.alu_y);
            $fwrite(jfd, "\"mr\":%0d,\"mw\":%0d,\"maddr\":%0d,\"mwdata\":%0d,\"msize\":%0d,\"mrdata\":%0d,",
                dut.mem_mem_read, dut.mem_mem_write, dut.mem_alu, dut.mem_store, dut.mem_store_sel, dut.mem_rdata);
            $fwrite(jfd, "\"we\":%0d,\"wa\":%0d,\"wd\":%0d,\"wsel\":%0d,\"wjal\":%0d}\n",
                dut.wb_reg_write, dut.wb_reg_dst, dut.wb_value, dut.wb_mem_to_reg, dut.wb_jal);
        end
        if (trace)
            $display("cyc %4d  IF pc=%08h | ID %08h | EX %08h | MEM %08h | WB %08h %s%s",
                     cycles, dut.pc, dut.ifid_instr, dut.idex_instr, dut.mem_instr, dut.wb_instr,
                     !dut.pc_write ? " STALL" : "", dut.idex_branch_result != 0 ? " SQUASH" : "");
        if (dut.wb_instr == 32'h0000000D) begin
            fd = $fopen(dumpf, "w");
            $fdisplay(fd, "cycles %0d", cycles);
            $fdisplay(fd, "stalls %0d", stalls);
            $fdisplay(fd, "squashes %0d", squashes);
            for (i = 1; i < 32; i = i + 1) $fdisplay(fd, "r%0d %08h", i, dut.u_rf.r[i]);
            $fdisplay(fd, "hi %08h", dut.hi);
            $fdisplay(fd, "lo %08h", dut.lo);
            for (i = 0; i < 1024; i = i + 1)
                if (dut.u_dmem.mem[i] != 0) $fdisplay(fd, "m%0d %08h", i * 4, dut.u_dmem.mem[i]);
            $fclose(fd);
            if (jfd) $fclose(jfd);
            $display("HALT after %0d cycles (%0d stall cycles, %0d squashed fetches)", cycles, stalls, squashes);
            $finish;
        end
        if (cycles >= max_cycles) begin
            $display("TIMEOUT after %0d cycles, pc=%08h", cycles, dut.pc);
            $finish;
        end
    end
endmodule

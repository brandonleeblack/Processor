# Processor

A 5-stage pipelined MIPS processor in synthesizable Verilog, rebuilt from an old class
project's schematic (`processor_brandonblack_test.png`), with tests, a reference model and a
web pipeline viewer. The long-term plan is to grow it, in documented stages, into a 64-bit
RISC-V computer that runs Linux: see [docs/linux-roadmap.md](docs/linux-roadmap.md).

## Repository layout

| Path | What it is |
|---|---|
| `processor_brandonblack_test.png` | The original schematic the Verilog follows |
| `MIPS Commands 10-29-17.xlsx` | The class instruction list (53 instructions, control-signal and ALU-op encodings) |
| `rtl/` | The processor in Verilog |
| `tb/` | Testbench (also writes per-cycle JSON traces) |
| `asm/` | Assembler and instruction-set reference model (Python) |
| `tests/` | Test programs in assembly, with `# expect` checks |
| `run_tests.py`, `run_tests.bat` | Build, simulate and check everything |
| `viz/` | Web pipeline viewer (`pipeline_viewer.html`) and the script that builds it |
| `docs/linux-roadmap.md` | Staged plan from this pipeline to a RISC-V Linux handheld |

## Run it

1. Install **Icarus Verilog** (Windows installer: https://bleyer.org/icarus/ , tick "add to PATH")
   and **Python 3**.
2. In this folder run `run_tests.bat` (or `python run_tests.py`).

```
program                 instrs  cycles  stalls  squash    CPI  result
01_alu                      26      30       0       0   1.00  PASS
02_forwarding               16      20       0       0   1.00  PASS
03_load_use                 17      25       4       0   1.24  PASS
04_branches                 55      89      14      16   1.55  PASS
05_jal_jr                   92     128      14      19   1.35  PASS
06_muldiv_hilo              28      32       0       0   1.00  PASS
07_movz_movn                14      20       1       1   1.14  PASS
08_bytes_halves             19      23       0       0   1.00  PASS
09_bubble_sort             437     622     122      59   1.41  PASS
10_class_extras             20      24       0       0   1.00  PASS
ALL PASS
```

Other options:

- `python run_tests.py tests\04_branches.s --trace` prints every cycle (what is in IF/ID/EX/MEM/WB,
  plus STALL / SQUASH) and writes `build\04_branches.vcd` for GTKWave.
- `python run_tests.py --fuzz 500` also runs 500 random programs full of back-to-back
  dependences, loads, branches and calls, and compares each against the reference model.
- Write your own program in `tests\*.s`; end it with `halt`. Lines like
  `# expect $t0 = 5` or `# expect mem[0x100] = 0x2a` are checked automatically.

## Web pipeline viewer

Open `viz\pipeline_viewer.html` in any browser (it is one self-contained file). Pick a test
program and step it cycle by cycle: the page shows what is in IF / ID / EX / MEM / WB on a
schematic modeled on `processor_brandonblack_test.png`, lights forwarding paths (green), stalls
(red) and squashes (orange), and shows a pipeline timing chart, the register file, HI/LO and
data memory.

Every cycle in the page comes from the Verilog simulation: `tb\tb_mips.v` writes a per-cycle
JSON trace when given `+json=<file>`, and `python viz\export_traces.py` runs all tests, checks
each trace replays to the CPU's own final registers and memory, and rebuilds the page from
`viz\viewer_template.html`. Rerun it after changing the Verilog or adding tests.

Every test is checked two ways: against the `# expect` lines, and against
`asm/mips_iss.py`, a one-instruction-at-a-time model of the same instruction set.
Registers, HI/LO and all of data memory must match exactly.

## Files

| File | Schematic part |
|---|---|
| `rtl/mips_pipeline.v` | Top level: PC + 4-way next-PC mux, IF/ID, ID/EX, EX/MEM, MEM/WB registers, all datapath muxes |
| `rtl/control.v` | Controller (WB / MEM / EX control groups, ID_Branch, comparator condition), with the spreadsheet's column names in comments |
| `rtl/hazard_unit.v` | Hazard detection unit (red): PC write, IF/ID write, control-zeroing mux |
| `rtl/forwarding_unit.v` | Forwarding unit (green): EX muxes and the ID muxes in front of the comparator |
| `rtl/alu.v` | ALU with 64-bit output (HI = [63:32], LO = [31:0]) |
| `rtl/comparator.v` | Branch comparator in ID |
| `rtl/regfile.v` | Register file (write-then-read bypass) |
| `rtl/imem.v`, `rtl/dmem.v` | Instruction and data memories (4 KB each) |
| `tb/tb_mips.v` | Testbench |
| `asm/mips_asm.py` | Small assembler for the supported instructions |
| `asm/mips_iss.py` | Reference model used to check the pipeline |

## Instructions supported

Exactly the class list in `MIPS Commands 10-29-17.xlsx` (53 instructions + nop):

- **Arithmetic:** add addu addi addiu sub mul mult multu madd msub
- **Data:** lw lh lb sw sh sb lui mthi mtlo mfhi mflo
- **Branches/jumps:** beq bne bgez bgtz blez bltz j jal jr
- **Logical:** and andi or ori nor xor xori seb seh sll srl sra sllv srlv srav rotr rotrv
  slt slti sltu sltiu movz movn
- **Assembler pseudo-ops:** nop, li, la, move, b, halt

`halt` assembles to `break`, which the controller treats as a no-op. The testbench uses it to
know a program is finished. It isn't part of the class list.

The ALU op codes, comparator codes (Comp_op), PC_src, MemtoReg and DataSelWrite values match
the spreadsheet. A few rows in the sheet look like typos, so I went with standard MIPS behavior:

| Row | Sheet says | Implemented as |
|---|---|---|
| sh | ALU op 11 (srlv) | add (op 2), like the other loads/stores, to form the address |
| sltiu | ALU op 6 (signed slt) | sltu (op 24), the unsigned compare |
| ori | ALU OP column 1 (or), ALUOp column 28 | 28, OR with the zero-extended immediate |
| xori | op 15 (xor with the sign-extended immediate) | new op 13: XOR with the zero-extended immediate |
| slt | ALUOp column 01010 (10 = sllv) | 6 (ALU OP column) |

## How I read the diagram (check these against your course)

These are my interpretations where the drawing leaves room:

- **Branches/jumps resolve in ID, with no delay slot.** The PC choice from the And gate is
  latched into ID/EX and fed back to the hazard unit as `EX_BranchResult`; when it is non-zero,
  the hazard unit zeroes the control of the one wrongly fetched instruction. So a taken branch
  costs one bubble. If your class uses MIPS delay slots instead, that is a small change.
- **Hazard stalls:** load-use (1 cycle); a branch/jr whose operand is still in EX (1 cycle);
  a branch/jr whose operand is being loaded in MEM (1 cycle, so 2 after a load).
  The unit only sees RS/RT, so it stalls conservatively when an I-type's rt is really its destination.
- **Forwarding:** EX operands from EX/MEM or MEM/WB (4-input muxes; input 3 is EX/MEM PC+4 so a
  `jal` result forwards correctly). Comparator/jr operands from EX/MEM; MEM/WB values reach ID
  through the register file bypass.
- **Next-PC mux:** 0 = PC+4, 1 = branch adder, 2 = jr (forwarded rs), 3 = jump
  (`instr[25:0] << 2`, sign-extended to 32 bits as drawn, not the usual `{PC[31:28], ...}`).
- **ALU input muxes:** mux 13 picks rs or rt for operand A (rt for sll/srl/sra), mux 0 picks rt
  or the immediate. shamt comes from immediate bits [10:6].
- **HI/LO** are written at the end of EX, and HI/LO feed back into the ALU for madd/msub.
- **movz/movn:** "= 0?" on the forwarded rt, an inverter for N/Z, and two muxes producing EX_RegWrite.
- **Stores:** mux 12-11 picks word/byte/half data; the data memory uses byte enables so sb/sh only
  change the addressed bytes. The fourth input (the immediate) is unused.
- **Immediates:** the ID extender always sign-extends (as drawn); andi/ori/xori have their own
  ALU ops that use only the low 16 bits, so they act zero-extended.
- `add`/`sub` don't raise overflow exceptions (no exception logic in the drawing).

## Real hardware

It synthesizes with Yosys (`yosys -p "read_verilog -DSYNTHESIS -Irtl rtl/*.v; synth -top mips_pipeline"`).
For an FPGA board (e.g. a Basys 3 / Nexys A7 in Vivado), load a program into `imem` via the
`IMEM_INIT` hex file, map `clk`/`rst` to the board, and show `dbg_pc` or `dbg_wb_value` on
LEDs/7-segment. The single-cycle 32x32 multiplier is the slowest path, so you may need a slower clock.

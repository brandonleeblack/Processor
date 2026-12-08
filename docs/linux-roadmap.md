# Processor roadmap: from 5-stage MIPS to a fully understood RISC-V Linux handheld

8 December 2026 (revised: 64-bit, own core then CVA6, whole stack) · Brandon

Live version (with the roadmap diagram, private to the author): https://claude.ai/artifact/7QfwjjLCzHCTJHvqqzu3ps

## Summary

The end goal is a handheld Linux computer you designed and fully understand: a 64-bit RISC-V machine on your own board, with a screen, keyboard, battery and enclosure, running a standard distribution such as Debian or Fedora. It is feasible for one person, at roughly 90 to 156 focused weeks of work (my estimate), or about 3.5 to 6 years at 20 hours a week. The plan has four parts:

- **Build your own 64-bit core** from today's pipeline, through traps, caches and an Sv39 MMU, until it boots Linux (Stages 0 to 9, on a Digilent Arty A7-100T).
- **Close the gap to an open-source core** before relying on it (Stages 10 to 14). I recommend CVA6: an in-order, 6-stage, SystemVerilog RV64GC core with a maintained Linux configuration for FPGA boards. You study it against your own design, run both cores on the same tests, add its missing features to your core, and swap units between them. A written gate review ends this part.
- **Build the daily-driver machine** around CVA6 with your own peripherals, your own boot loader and your own Linux drivers, and study the kernel's boot path end to end (Stages 15 and 16, on an Artix-7 200T-class board).
- **Turn it into a kit:** a carrier PCB for an FPGA module with DRAM, battery power, an enclosure and build docs (Stages 17 to 20). Custom silicon stays an optional side track.

The biggest risks are the length of the project, bugs that appear only deep in a Linux boot, and the first PCB. The first is handled by stages that each end with a demo and a write-up, so the project can pause anywhere. The second is handled by comparing every instruction against a trusted model from Stage 0. The third is handled by proving every circuit on a dev board before it goes onto your own PCB.

## Starting point

The current processor is a solid teaching pipeline, but it has none of the machinery an operating system depends on. Everything it has carries forward; everything it lacks is privileged architecture, memory, and I/O.

| Area | What exists today | What Linux needs |
| --- | --- | --- |
| Pipeline | 5 stages, forwarding, hazard unit, branches resolved in ID, no delay slot | Same pipeline, plus the ability to stop and redirect on an exception at a precise instruction |
| Instruction set | 53 class instructions (MIPS-I/II subset plus seb, seh, rotr, mul, madd) | A full base ISA the compiler targets: RV64IMA with Zicsr and Zifencei for Linux on your own core; RV64GC (adding F, D and C) for standard distributions |
| Multiply and divide | Single-cycle 32x32 multiply, no divide | Divide, and a multi-cycle multiplier so the clock can run faster |
| Privileged state | None | Control registers (CP0 on MIPS, CSRs on RISC-V), user and kernel modes |
| Exceptions and interrupts | None (no overflow trap, no illegal-instruction trap) | Precise traps, a timer interrupt, external interrupts, syscall instruction |
| Atomics | None | ll/sc (MIPS) or LR/SC and AMOs (RISC-V) |
| Memory | Separate 4 KB instruction and data arrays inside the core | A bus, a few MB to 64 MB+ of RAM (DRAM on a real board), boot ROM |
| Address translation | None | A TLB and page tables (full Linux), or none (nommu Linux) |
| Caches | None | Instruction and data caches so DRAM latency doesn't stall every access |
| I/O | Debug ports only | UART console, timer, interrupt controller, optionally SD card |
| Verification | 10 directed tests, 500-program fuzz against a Python reference model, web pipeline viewer | Compliance test suites, lockstep comparison against a trusted simulator, then real software (Linux) as the final test |

The strongest assets to keep are the verification habit (a reference model checked against the RTL every run) and the pipeline viewer. Both scale to every stage below.

## Key decisions

### 1. Instruction set: switch to 64-bit RISC-V (RV64), keep the pipeline

Recommendation: move to RISC-V at Stage 1 and go straight to 64-bit, carrying the existing 5-stage structure, forwarding, hazard unit and test approach across. The decoder, control table and datapath width change; the pipeline lessons stay. MIPS can reach Linux, but its path has no intermediate Linux milestone, no maintained open-source Linux core to study, and weaker tooling for checking your work.

| Factor | Stay on MIPS32r2 | Switch to RV64 RISC-V |
| --- | --- | --- |
| First Linux you can boot | Full MMU Linux only. MIPS Linux always requires an MMU (`config MMU` is fixed to y in arch/mips/Kconfig) | nommu Linux first (M-mode only, no page tables), then full Sv39 MMU Linux |
| Standard distributions | None current for 32-bit MIPS | Debian 13 is the first official Debian release for riscv64; Fedora's baseline is RV64GC; Ubuntu 24.04 targets RVA20 |
| ISA work beyond today | Branch delay slots (your design has none, and MIPS32r2 code assumes them), div, lwl/lwr/swl/swr, ll/sc, syscall, eret, sync, cache ops | 64-bit datapath and the *W instructions; then M, A, Zicsr, Zifencei on your core; C, F and D studied through CVA6 |
| Privileged state | CP0: Status, Cause, EPC, Count/Compare, BadVAddr, Index, Random, EntryHi/Lo0/Lo1, PageMask, Wired, Context, Config0-3, PRId | CSRs for M and S modes, with an explicit spec chapter for each |
| Address translation | Software-refilled TLB, no page-table walker | Hardware page-table walker (Sv39, three levels) plus TLBs |
| Firmware | You write the boot code that sets up CP0 and jumps to the kernel | OpenSBI is the standard firmware layer, and small enough to read |
| Golden reference | QEMU Malta (whole-system); no official compliance suite | Spike and Sail reference models, riscv-arch-test via RISCOF, riscv-formal |
| Open cores to study | Few open Linux-capable MIPS cores | CVA6, VexiiRiscv, NaxRiscv, Rocket and others boot Linux on FPGAs |
| Continuity with the class project | Direct | Lost at the ISA level; the class list becomes history, and the pipeline lessons carry over |

Why 64-bit: the standard distributions target 64-bit RISC-V only, and RV32 support in the kernel is now behind the NONPORTABLE option. Going straight to RV64 in Stage 1 costs a wider datapath and three-level page tables, but it means your core and CVA6 run the same binaries and the same tests, which is what makes the bridge stages possible.

Why RV64GC and not RVA23: Debian 13, Fedora (current baseline RV64GC) and Ubuntu 24.04 LTS (RVA20) run on RV64GC hardware. Ubuntu 25.10 and later require RVA23, which adds the vector extension and more; that is out of reach for an FPGA core you can study end to end, and not needed for the other distributions.

Context, not a deciding factor: MIPS (the company) was acquired by GlobalFoundries in July 2025 and has focused on RISC-V designs in recent years.

### 2. Two cores: your own first, then CVA6 for the daily driver

Recommendation: build your own core through Linux with an MMU, then adopt [CVA6](https://github.com/openhwgroup/cva6) for the machine you use, after dedicated stages that close every gap between the two.

Your own core stops at RV64IMA with Sv39 before the bridge stages. That is enough for Linux (with a soft-float userland), and every hard concept (traps, privilege, virtual memory, caches) is yours. Building a fast FPU, compressed instructions and a branch predictor to daily-driver quality on your own would add a year without new kinds of lessons; studying, porting and comparing them against CVA6 teaches the same concepts faster.

| Core | Fit for this project |
| --- | --- |
| **CVA6 (recommended)** | 6-stage, single-issue, in-order RV64 core in SystemVerilog: the closest relative of your 5-stage pipeline. Separate TLBs, hardware page-table walker, branch prediction (BTB and BHT). The `fpga_linux_cv64a6` configuration (RV64GC + B, Sv39, S and U modes, PMP) is maintained to boot Linux on the Genesys 2; Nexys Video (Artix-7 200T) is also a supported FPGA platform. A user manual, Spike-based verification and CoreMark figures per configuration |
| VexiiRiscv | In-order RV32/RV64 core that boots Linux with LiteX on smaller FPGAs (from memory, not checked this session). Written in SpinalHDL (a Scala library), so you would read generated Verilog or learn Scala first |
| NaxRiscv | Out-of-order core, also SpinalHDL. Faster per MHz but a much bigger conceptual jump from an in-order pipeline |
| Rocket | Mature RV64GC in Chisel (also Scala). Well proven, but the generator style makes the RTL hard to map onto yours |

### 3. nommu checkpoint, then MMU, on your own core

nommu Linux on your own core (Stage 7) proves traps, timer interrupts, atomics, caches and DRAM before page tables exist. It splits the hardest debugging into two halves. Arnd Bergmann's 2025 talk on 32-bit Linux lists "NOMMU removal maybe 2027", so pin a kernel version for this checkpoint. The checkpoint is optional: if nommu support is gone when you get there, skip to Stage 8.

### 4. FPGA boards and sizing

Three FPGA sizes, bought as the project needs them:

| Use | Board | FPGA | RAM | Price (checked Dec 2026) | Why |
| --- | --- | --- | --- | --- | --- |
| Your own core (Stages 3 to 9) | [Digilent Arty A7-100T](https://digilent.com/shop/arty-a7-100t-artix-7-fpga-development-board/) | Artix-7 100T (15,850 slices, about 63,000 LUTs) | 256 MB DDR3L | $299 | Room for a simple RV64IMA core with caches and an MMU (my estimate), LiteX support, large community |
| CVA6 and the daily-driver SoC (Stages 10 to 16) | [Digilent Nexys Video](https://digilent.com/shop/nexys-video-artix-7-fpga-trainer-board-for-multimedia-applications/) | Artix-7 200T (33,650 slices, about 135,000 LUTs) | 512 MB DDR3 | Not listed; out of stock at Digilent when checked | A supported CVA6 platform (25 MHz reference clock), and the same FPGA as the kit's module, so timing work transfers |
| Alternative for Stages 10 to 16 | [Digilent Genesys 2](https://digilent.com/shop/genesys-2-kintex-7-fpga-development-board/) | Kintex-7 325T (50,950 slices, about 204,000 LUTs) | 1 GB DDR3 | $1,154 | CVA6's reference board (50 MHz reference clock); least friction, highest cost |
| The kit (Stages 17 to 20) | [Trenz TE0712-03-82C36-A](https://www.digikey.bg/en/products/detail/trenz-electronic-gmbh/TE0712-03-82C36-A/16910388) module on your carrier | Artix-7 200T | 1 GB DDR3 | Not shown on the listing | 4 x 5 cm module with FPGA, DRAM and flash, so your PCB never routes DDR3 |

AMD's Vivado licensing page lists all Artix-7 and Kintex-7 devices in its Basic tier. I believe that is the no-cost tier, but check before buying the Genesys 2.

On speed: CVA6 on these FPGAs runs at 25 to 50 MHz. Debian will boot and run a shell, editors and compilers, but boot takes minutes and package installs are slow (my estimate). It is a machine for understanding, not for browsing the web.

### 5. Build yourself, study, or reuse

The rule: build everything that teaches a core concept; study and port what CVA6 does better; reuse the plumbing; and write your own version of each software layer at least once so none of it is a black box.

| Part | Approach | Why |
| --- | --- | --- |
| Pipeline, decoder, forwarding, hazards, mul/div, CSRs, traps, atomics, caches, Sv39 MMU | Build in your own core | The core lessons |
| Compressed instructions, branch prediction | Build a simple version in your core after studying CVA6's | Small enough to build; comparing designs is the lesson |
| Floating point (F and D) | Study CVA6's FPU (FPnew/CVFPU) and integrate it into your core | A correct IEEE FPU is a project of its own |
| CPU for the daily driver | Reuse CVA6, after Stages 10 to 14 | Mature, verified, fast enough |
| UART, CLINT timer, PLIC, SD controller, framebuffer, keyboard scanner | Build | Small peripherals, and each needs a driver you write |
| DDR3 controller and PHY | Reuse (LiteDRAM for your core; the vendor memory controller CVA6's platform uses) | Large, board-specific, little CPU learning |
| Boot loader | Write your own first-stage loader; read U-Boot's path for comparison | Small, and it makes the boot chain yours |
| SBI firmware | Reuse OpenSBI and read it end to end; optionally write a minimal SBI for your own core | The interface Linux expects |
| Linux drivers | Write drivers for your framebuffer, keyboard and any peripheral without an existing driver | The kernel's view of your hardware |
| Kernel and userland | Reuse Linux, Buildroot (your core) and Debian (daily driver); study the boot path | Too large to write; fully traceable |
| Reference model | Reuse Spike; keep your Python model for the early stages | Trusted golden model |

### 6. Form factor: handheld, built so it also works on a desk

Recommendation: a handheld slab or clamshell (roughly the size of a paperback) with a built-in screen and thumb keyboard, and a video-out header so it can drive a monitor on a desk. Battery power is added on the second board revision, so the first PCB runs from USB-C.

| Part | Handheld choice | Desktop alternative | Linux side |
| --- | --- | --- | --- |
| Display | Small parallel-RGB or SPI LCD (about 3 to 5 inches), driven by a framebuffer controller you write | DVI/HDMI-style video generated by the FPGA | Your own driver, or `simple-framebuffer`; in-kernel panel drivers exist for common SPI controllers such as the ILI9341 |
| Keyboard | Your own key matrix, scanned by a controller in your SoC | USB keyboard through a helper microcontroller | Your own driver; Linux also has a generic matrix-keypad driver to compare against |
| Power | USB-C input, single-cell LiPo, charger and fuel gauge (rev B) | USB-C or barrel jack only | Battery reporting through the power-supply class |
| Storage | microSD | microSD | Your SD controller (SPI mode first) |

A helper microcontroller (RP2040 or ESP32) could handle keyboard, battery and USB, but it adds a second firmware project and moves lessons out of your SoC. Keep it as a fallback if USB becomes a requirement.

### 7. Custom board: a carrier for an FPGA module, not a chip-down FPGA

Design a carrier board around an FPGA module that already has the FPGA, DDR3, configuration flash and core power rails, such as the Trenz TE0712 with an Artix-7 200T. The carrier holds only slow, forgiving circuits: LCD connector, key matrix, SD slot, USB-C, charger, regulators, USB-UART and JTAG. A 4-layer board is enough for that (my estimate). A chip-down FPGA with DDR3 means BGA fanout, length-matched routing, 6 or more layers and power sequencing; treat it as a later revision.

### 8. Custom silicon: optional side milestones

Keep silicon off the critical path:

| Side milestone | When | What to tape out | Cost and constraints | What you learn |
| --- | --- | --- | --- | --- |
| S1. Tiny Tapeout | After Stage 2 | A small block: the original MIPS ALU and register file, your multiply/divide unit, or a tiny RV32 core with off-chip memory | Priced per tile through the Tiny Tapeout calculator; very few I/O pins | The ASIC flow (synthesis, place and route, timing, DRC) with open tools |
| S2. wafer.space GF180 slot | After Stage 14 | Your own RV64 core with caches and an external memory interface, peripherals left in the FPGA | Run 3 lists a full 3.93 x 5.12 mm slot at $7,000 early-bird or $8,000 standard for 1,000 dies, 56 I/O; quarter slots from $2,000; wire-bonding is a $1,500 add-on | Full-chip design and bring-up of a core you understand completely |

I'd guess a 180 nm RV64 core runs well below 100 MHz and that a full slot is tight for a 64-bit core with useful caches, so S2 would be a showpiece rather than a faster machine.

## Stages

Twenty-one stages in four parts. Each stage ends with something that runs and a write-up you could hand to someone else. Effort is in focused weeks (about 40 hours of work each) for one person, and every estimate is my rough guess, padded for documentation time.

| Part | Stage | Effort (weeks) |
| --- | --- | --- |
| 1. Your own core (Arty A7-100T) | 0. Groundwork: git, docs, Verilator, trace compare | 1 to 2 |
| | 1. Port the pipeline to RV64I | 4 to 6 |
| | 2. Multi-cycle multiply and divide (RV64IM) | 2 to 3 |
| | 3. Bus, boot ROM, UART, first FPGA bring-up | 3 to 5 |
| | 4. Machine mode: CSRs, precise traps, timer | 3 to 5 |
| | 5. Atomics and fences (RV64IMA) | 2 to 3 |
| | 6. DDR3 through LiteDRAM, your own caches | 4 to 8 |
| | 7. Checkpoint (optional): nommu Linux, your own boot loader | 4 to 8 |
| | 8. S-mode, U-mode, Sv39 MMU and TLBs | 6 to 10 |
| | **9. Milestone A: MMU Linux on your own core** | 4 to 8 |
| 2. Bridge to CVA6 (Artix-7 200T board) | 10. Read, build and run CVA6; map it onto your design | 4 to 6 |
| | 11. Same tests on both cores, side-by-side viewer | 4 to 6 |
| | 12. Your core gains compressed ISA and branch prediction | 6 to 10 |
| | 13. Port CVA6's FPU into your core (RV64GC) | 6 to 10 |
| | **14. Swap units; gap review gate** | 4 to 8 |
| 3. Daily driver (same board) | 15. Your SoC around CVA6 runs Debian, screen, keyboard | 8 to 12 |
| | **16. Own boot loader and drivers; kernel boot path** | 6 to 10 |
| 4. The kit (your PCB + module) | 17. Carrier board rev A for the FPGA module | 8 to 14 |
| | 18. Battery, charger and power (rev B) | 4 to 8 |
| | 19. Keyboard and 3D-printed enclosure | 4 to 8 |
| | **20. The kit: release image, BOM, build guide** | 3 to 6 |
| Optional silicon | S1. Tiny Tapeout block, any time after Stage 2 | 2 to 4 |
| | S2. wafer.space die of your own core, after Stage 14 | 12 to 24 |
| | Stages 0 to 20 total | about 90 to 156 |

Part 2 is the gate: Stage 15 doesn't start until the Stage 14 review shows that every CVA6 module maps onto something you built, studied or ported. The silicon side milestones don't block anything.

### Part 1: your own 64-bit core (Arty A7-100T)

#### Stage 0. Groundwork: version control, docs template, verification harness

- **Goal:** a project setup that every later stage plugs into.
- **Learn:** how processor projects are organized and verified; Verilator as a faster simulator than Icarus.
- **Add:** a git repository; a `docs/` folder with a stage template (goal, design, decisions, tests, results, open questions); a bug log; a Verilator build next to Icarus; a trace format that the RTL, Spike, and later CVA6 can all emit, so any mismatch points at the first differing instruction.
- **Verify:** today's 10 tests and 500-program fuzz still pass under both simulators.
- **Docs:** `docs/00-architecture.md` describing the current pipeline, with diagrams from the viewer.
- **Effort:** 1 to 2 weeks.

#### Stage 1. Port the pipeline to RV64I

- **Goal:** the same 5-stage pipeline running the 64-bit RISC-V base instruction set.
- **Learn:** what an ISA contract is; which pipeline decisions were MIPS-specific; what changes with a 64-bit datapath.
- **Add:** new decoder and control table, immediate generator for the five formats, 64-bit registers and ALU, the *W instructions (32-bit operations sign-extended to 64), branches, jal/jalr, loads and stores of 8 to 64 bits.
- **Verify:** riscv-arch-test RV64I through RISCOF; lockstep trace comparison against Spike; the random-program fuzzer ported to RISC-V.
- **Docs:** a MIPS-to-RISC-V comparison note; an updated pipeline viewer.
- **Effort:** 4 to 6 weeks.

#### Stage 2. RV64IM: multi-cycle multiply and divide

- **Goal:** hardware multiply and divide without one slow unit setting the clock.
- **Learn:** variable-latency units and how they interact with the hazard unit.
- **Add:** an iterative or pipelined multiplier, an iterative divider, a busy/stall interface.
- **Verify:** RV64M compliance tests; corner cases (divide by zero, most-negative / -1); fuzzing.
- **Docs:** timing before and after.
- **Effort:** 2 to 3 weeks.

#### Stage 3. Bus, boot ROM, UART, first FPGA bring-up

- **Goal:** the core prints "hello" over serial from the Arty. Buy the board here.
- **Learn:** memory-mapped I/O, bus handshakes, wait states, clocking and reset on real hardware.
- **Add:** a bus interface for instruction and data sides (AXI-Lite or Wishbone; AXI makes later comparison with CVA6 easier), pipeline stalls on wait states, block-RAM memory, boot ROM, UART, address map.
- **Verify:** simulation with random wait states; on the board, UART echo and a memory test.
- **Docs:** address map, bus timing diagrams, bring-up notes.
- **Effort:** 3 to 5 weeks.

#### Stage 4. Machine mode: CSRs, precise traps, interrupts

- **Goal:** take an exception or interrupt at any instruction and return correctly.
- **Learn:** the privileged architecture, precise exceptions in a pipeline, interrupt timing.
- **Add:** Zicsr; M-mode CSRs; ecall, ebreak, mret, wfi; illegal-instruction and misaligned traps; a CLINT timer; an external interrupt line.
- **Verify:** privileged tests; Spike lockstep including traps; timer-interrupt stress; a small RTOS as an integration test; riscv-formal checks.
- **Docs:** trap-flow write-up and a CSR reference.
- **Effort:** 3 to 5 weeks.

#### Stage 5. Atomics and fences (RV64IMA, Zifencei)

- **Goal:** the instruction set Linux needs from your core.
- **Learn:** why an OS needs atomics on one core, memory ordering, self-modifying code.
- **Add:** LR/SC with a reservation, AMOs, fence and fence.i.
- **Verify:** RV64A compliance; interrupts between LR and SC.
- **Docs:** atomics design note.
- **Effort:** 2 to 3 weeks.

#### Stage 6. DRAM and caches

- **Goal:** run from 256 MB of DDR3 at a usable speed.
- **Learn:** the memory hierarchy, cache design, write-back versus write-through, instruction/data cache coherence.
- **Add:** LiteDRAM for DDR3; your own instruction cache and write-back data cache; fence.i flushing; an uncached I/O region.
- **Verify:** every earlier test with caches on and off, traces compared; memory stress; hit-rate counters on the board.
- **Docs:** cache design note with measured hit rates and CPI.
- **Effort:** 4 to 8 weeks.

#### Stage 7. Checkpoint: nommu Linux with your own boot loader

- **Goal:** Linux boots to a BusyBox shell in M-mode on your core, loaded by a boot loader you wrote.
- **Learn:** how Linux boots: device tree, early console, timer and interrupt setup, initramfs; what a boot loader must hand to the kernel.
- **Add:** a device tree for your SoC; your own first-stage loader (load kernel and device tree into DRAM, set registers, jump); a PLIC; Buildroot based on qemu_riscv64_nommu_virt; a pinned kernel.
- **Verify:** boot in Verilator with Spike lockstep, then on the board.
- **Docs:** boot sequence from reset to shell; a bug log.
- **Effort:** 4 to 8 weeks. Optional if the kernel has dropped nommu by then.

#### Stage 8. Supervisor mode, user mode, Sv39 MMU

- **Goal:** virtual memory and privilege separation.
- **Learn:** page tables, TLBs, page faults, privilege levels, trap delegation.
- **Add:** S-mode and U-mode, delegation CSRs, satp, a three-level Sv39 page-table walker, instruction and data TLBs, sfence.vma, page faults, SUM and MXR, accessed and dirty bits, PMP basics.
- **Verify:** privileged and virtual-memory tests; Spike lockstep; a small test kernel that maps pages and faults on purpose.
- **Docs:** virtual memory write-up with page-walk diagrams.
- **Effort:** 6 to 10 weeks.

#### Stage 9. Milestone A: MMU Linux on your own core

- **Goal:** standard RV64 Linux with an MMU boots to a shell on a core you designed.
- **Learn:** the firmware/kernel split (SBI), process creation and switching.
- **Add:** OpenSBI for your platform, read end to end; optionally your own minimal SBI; Buildroot with an rv64ima soft-float userland.
- **Verify:** boot in simulation, then on the board; user programs, including your own.
- **Docs:** your core's architecture document, complete.
- **Effort:** 4 to 8 weeks.

### Part 2: close the gap to CVA6 (Nexys Video or Genesys 2)

This part exists to make CVA6 as understood as your own core before you depend on it. Each stage produces part of one document, "From my pipeline to CVA6".

#### Stage 10. Read, build and run CVA6

- **Goal:** CVA6 running its reference Linux on your second board, and a module-by-module map from CVA6 onto your design.
- **Learn:** how a production-quality core is organized: frontend and branch prediction, instruction queue, decode, issue and scoreboard, functional units, load-store unit with store buffer, MMU and PTW, CSR file, cache subsystem, commit stage.
- **Add:** a Verilator build of CVA6; the FPGA build on the board; a concept map table (their module, its job, your equivalent, the differences); annotated block diagrams in your docs style.
- **Verify:** CVA6's own smoke tests pass for you; its Linux boots on your board.
- **Docs:** the concept map and one page per CVA6 module.
- **Effort:** 4 to 6 weeks.

#### Stage 11. Same tests, both cores

- **Goal:** your core and CVA6 run the same programs, compared instruction by instruction and cycle by cycle.
- **Learn:** where a 6-stage scoreboarded pipeline gains over your 5-stage one, and what each microarchitecture choice costs.
- **Add:** CVA6 trace output converted to your trace format; your fuzzer and the compliance suites run on both; the pipeline viewer extended to show CVA6 side by side with your core; CPI and stall breakdowns per program.
- **Verify:** both cores match Spike on every shared test; differences in timing explained in writing.
- **Docs:** a measured comparison report.
- **Effort:** 4 to 6 weeks.

#### Stage 12. Close the ISA gap in your core: compressed instructions and branch prediction

- **Goal:** your core gains the features CVA6 has that a daily driver needs, built by you after studying CVA6's versions.
- **Learn:** variable-length fetch and instruction realignment; branch prediction (BHT, BTB, return-address stack) and misprediction recovery.
- **Add:** the C extension in your core (fetch alignment and a decompressor); a simple branch predictor; the same performance counters CVA6 has.
- **Verify:** RV64C compliance; both cores on the same tests; predictor accuracy and CPI compared with CVA6's.
- **Docs:** design notes comparing your versions with CVA6's.
- **Effort:** 6 to 10 weeks.

#### Stage 13. Port pieces between the cores: the FPU and the rest

- **Goal:** your core becomes RV64GC by integrating CVA6's FPU, and the remaining differences are each implemented, ported or explained.
- **Learn:** IEEE floating point and its exceptions, FPU pipelining and its hazards, the F and D register state and the kernel's lazy save/restore; how CVA6 handles PMP, counters and A/D bits compared with you.
- **Add:** CVA6's FPU (FPnew/CVFPU) wired into your pipeline with your own hazard logic for multi-cycle FP ops; FP CSRs; any remaining privileged differences.
- **Verify:** RV64F and RV64D compliance; Debian's userland, or a Buildroot hard-float userland, boots on your own core.
- **Docs:** FPU integration note.
- **Effort:** 6 to 10 weeks.

#### Stage 14. Swap units and the gap review

- **Goal:** proof that you understand CVA6's interfaces as well as its parts, and a written gate review.
- **Learn:** interface contracts between units; what makes a unit portable.
- **Add:** at least one swap in each direction, for example your data cache or PTW inside CVA6, and CVA6's branch predictor inside your core; Linux boots on each swapped build.
- **Verify:** a checklist covering every CVA6 module: you can explain it, point to its equivalent in your design, and name the trade-off. Any unchecked item is closed before Stage 15.
- **Docs:** "From my pipeline to CVA6", complete.
- **Effort:** 4 to 8 weeks.

### Part 3: the daily-driver machine (CVA6, same board)

#### Stage 15. Your SoC around CVA6, running Debian

- **Goal:** a CVA6-based SoC built from your peripherals boots Debian riscv64 from an SD card.
- **Learn:** SoC integration on a real interconnect, video timing and framebuffers in shared DRAM, keyboard matrix scanning, SD card protocol.
- **Add:** your UART, CLINT, PLIC and SD controller moved over from Part 1; a framebuffer controller for the chosen LCD (or DVI out); a key-matrix scanner; a hand-wired prototype keyboard; Debian on SD.
- **Verify:** test patterns before Linux; Debian boots to a login on your own screen and keyboard.
- **Docs:** SoC architecture document; display and keyboard design notes, including video's share of DRAM bandwidth.
- **Effort:** 8 to 12 weeks.

#### Stage 16. The whole stack: boot loader, drivers, kernel boot path

- **Goal:** every software layer between reset and the login prompt is either written by you or traced and documented by you.
- **Learn:** the full boot chain, Linux driver models (platform devices, device tree bindings, input and DRM/fbdev subsystems), and the kernel's own startup.
- **Add:** your own boot loader for this SoC (replacing the reference boot ROM and loader); your own Linux drivers for the framebuffer, keyboard and SD controller; a kernel built with your drivers; a traced boot (from the first instruction through OpenSBI, the kernel's entry code, start_kernel, initcalls, and init).
- **Verify:** cold boot with only your boot loader and drivers in the chain; a boot trace you can explain line by line.
- **Docs:** a boot-path document from reset to login; one page per driver.
- **Effort:** 6 to 10 weeks.

### Part 4: the kit (Trenz TE0712 Artix-7 200T module on your board)

#### Stage 17. Carrier board rev A

- **Goal:** your own PCB, carrying the FPGA module, running everything from Stage 16, powered by USB-C.
- **Learn:** schematic capture and layout in KiCad, power design, connectors, design for manufacture, ordering assembled boards, bring-up.
- **Add:** carrier PCB with module connectors, LCD connector, key matrix, SD slot, USB-C power, USB-UART, JTAG, test points and debug LEDs; a pin plan shared between the PCB and the FPGA constraints.
- **Verify:** DRC and ERC; a review checklist before ordering; bring-up in steps (rails, module, UART, DRAM test, Debian).
- **Docs:** schematic and layout PDFs, bring-up log, errata for rev B.
- **Effort:** 8 to 14 weeks, including learning KiCad and one respin.

#### Stage 18. Battery power, rev B

- **Goal:** runs unplugged and charges over USB-C.
- **Learn:** lithium battery safety, charger and protection circuits, power-path design, power measurement, using wfi and clock control to save power.
- **Add:** protected single-cell LiPo, a charger with power-path, a fuel gauge on I2C with your own driver, a soft power switch; rev A errata fixes.
- **Verify:** current in each state; charge and discharge cycles; battery level in Linux.
- **Docs:** power budget and battery-life measurements.
- **Effort:** 4 to 8 weeks.

#### Stage 19. Keyboard and enclosure

- **Goal:** a finished device you can hold.
- **Learn:** CAD for 3D printing, PCB mounting, bezels and key mechanisms.
- **Add:** a printed case around the rev B board; the final keyboard; display mounting; access to SD, USB-C and debug.
- **Verify:** fit checks with printed prototypes; heat in normal use.
- **Docs:** CAD files, print settings, assembly photos.
- **Effort:** 4 to 8 weeks.

#### Stage 20. The kit

- **Goal:** someone else could build one from your documentation.
- **Add:** a release image (bitstream, boot loader, kernel with your drivers, Debian image), a bill of materials, a build guide, and the full design history.
- **Verify:** build a second unit from only the docs.
- **Effort:** 3 to 6 weeks.

### Side milestones: custom silicon (optional)

- **S1. Tiny Tapeout, after Stage 2.** A small block from your design, in parallel with Stages 3 to 6 while the shuttle runs. About 2 to 4 focused weeks.
- **S2. wafer.space slot, after Stage 14.** Your own RV64 core, now complete and compared against CVA6, as a chip. About 12 to 24 focused weeks plus the slot cost. A stretch goal; the kit doesn't depend on it.

### Later options

A chip-down FPGA board; USB host; networking; audio; vector extension; a second core for SMP.

## Feasibility

Feasible for one person, with a realistic total of about 90 to 156 focused weeks (roughly 3,600 to 6,200 hours, my estimate), not counting the optional silicon side milestones. At 20 hours a week that is about 3.5 to 6 years; at 10 hours a week, about 7 to 12 years. That is long, so the plan is built to stop well at several points: Stage 9 (Linux on your own core), Stage 14 (two cores fully compared) and Stage 16 (a fully understood Debian machine on a dev board) are each a complete result.

| Part | Stages | Focused weeks (estimate) | Ends with |
| --- | --- | --- | --- |
| Your own 64-bit core | 0 to 9 | 33 to 58 | MMU Linux on a core you designed |
| Close the gap to CVA6 | 10 to 14 | 24 to 40 | Your core is RV64GC; every CVA6 module mapped, compared or swapped |
| Daily-driver machine | 15 and 16 | 14 to 22 | Debian on CVA6 with your SoC, boot loader and drivers |
| Kit hardware | 17 to 20 | 19 to 36 | A handheld in its case, with build docs |
| Silicon side milestones (optional) | S1, S2 | 14 to 28 | Your own chips |

Ways to shorten it without losing understanding: skip the nommu checkpoint (4 to 8 weeks); skip the unit swaps in Stage 14 if the comparisons in Stage 11 already answer the checklist (up to 8 weeks); or stop at Stage 16 and keep the machine on a dev board (19 to 36 weeks).

Hardware cost, my rough estimate: the $299 Arty A7-100T; a 200T-class board (Nexys Video, price not listed) or the $1,154 Genesys 2; a Trenz Artix-7 200T module (price not checked); two or three PCB orders with assembly; LCD, battery, keyboard parts and printing, likely $100 to $300 together. The wafer.space slot ($2,000 to $8,000) is the only large optional cost.

What makes it feasible:

- The pipeline, forwarding and hazard logic already work and are verified.
- Every processor stage has a public test suite and a trusted reference model.
- CVA6 already boots Linux on a supported Artix-7 200T board, so the daily driver doesn't depend on your core being fast.
- The hard non-CPU parts (DDR3 controller, firmware, kernel, distribution) can be reused and read.
- Every kit circuit is proven on a dev board before it goes onto a PCB.

What could stop it, most likely first:

| Risk | Where | Mitigation |
| --- | --- | --- |
| Losing momentum over a multi-year project | All | A demo and a write-up every 1 to 3 months; three natural stopping points |
| A bug that only shows up deep into a Linux boot | Stages 7, 9, 13 | Lockstep trace comparison against Spike from Stage 0 on; boot in simulation first |
| CVA6 build and toolchain friction | Stage 10 | Start on its reference board flow before changing anything; budget the Genesys 2 if the Nexys Video stays out of stock |
| CVA6's RTL changes under you | Parts 2 to 4 | Pin a CVA6 release tag for the whole project; read its changelog before moving |
| DRAM and cache bring-up stalls | Stage 6 | Bring up LiteDRAM in a stock LiteX SoC first; keep a cache-off mode |
| Debian too slow at 25 to 50 MHz | Stages 15 onward | A lean Debian install; Buildroot as a fallback for the kit image |
| First PCB doesn't work | Stage 17 | Carrier board only; review checklist; test points; staged bring-up; budget one respin |
| Battery safety | Stage 18 | Protected cells; a charger IC's reference design used as-is |
| FPGA module goes out of stock | Stages 17 to 20 | Check stock before layout; keep pin assignments in one file |
| Kernel drops nommu ("maybe 2027") | Stage 7 | The checkpoint is optional |

The documentation priority helps rather than hurts: writing each stage up, and writing the CVA6 comparison in particular, forces the precise understanding the later stages depend on.

## Sources

Checked 8 December 2026.

- [arch/mips/Kconfig (Linux mainline)](https://raw.githubusercontent.com/torvalds/linux/master/arch/mips/Kconfig): `config MMU` is always y
- [arch/riscv/Kconfig (Linux mainline)](https://raw.githubusercontent.com/torvalds/linux/master/arch/riscv/Kconfig): MMU is optional; RV32I depends on NONPORTABLE
- [MIPS changes for Linux 7.0 (pull request)](https://lkml.iu.edu/2602.2/00192.html)
- [32-bit Linux in 2025, Arnd Bergmann, OSS Europe](https://hosted-files.sched.co/osseu2025/75/32-bit%20Linux%20in%202025%20%28OSS%20Europe%29.pdf): "NOMMU removal maybe 2027"
- [32-bit and noMMU Linux BoF, Linux Plumbers 2025](https://lpc.events/event/19/contributions/2097/attachments/1718/3788/32bit%20and%20noMMU%20Linux%20BoF%20Ruinland%20with%20DJD).pdf)
- [Buildroot configs](https://gitlab.com/buildroot.org/buildroot/-/tree/master/configs): qemu_riscv32_nommu_virt, qemu_riscv32_virt, qemu_mips32r2_malta
- [linux-on-litex-vexriscv](https://github.com/enjoy-digital/linux-on-litex-vexriscv): supported boards, 32 MB RAM minimum (8 MB with rootfs on SD or NFS)
- [GlobalFoundries acquires MIPS (The Register)](https://www.theregister.com/2025/07/09/globalfoundries_acquires_mips/)
- [wafer.space GF180MCU Run 3](https://www.crowdsupply.com/wafer-space/gf180mcu-run-3): slot sizes, prices, 1,000 dies per slot
- [Tiny Tapeout](https://tinytapeout.com/): GF26c and GF26e shuttles listed; pricing through its calculator
- [Trenz TE0712 series](https://www.digikey.com/en/product-highlight/t/trenz/te0712-series-with-xilinx-artix-7) and [TE0712 listing (RS)](https://uk.rs-online.com/web/p/fpga-development-tools/1760803): XC7A100T, 1 GB DDR3, 4 x 5 cm
- [ILI9341 panel driver in Linux](https://sources.debian.org/src/linux/6.16.3-1/drivers/gpu/drm/panel/panel-ilitek-ili9341.c)
- [CVA6 repository](https://github.com/openhwgroup/cva6): core description, `fpga_linux_cv64a6` configuration (RV64GC + B, Sv39) for the Genesys 2, CoreMark per configuration
- [CVA6 FPGA implementation notes](https://deepwiki.com/openhwgroup/cva6/7.2-fpga-implementation): Genesys 2 (1 GB, 50 MHz) and Nexys Video (512 MB, 25 MHz) platforms
- [Debian 13 riscv64 installation manual](https://www.debian.org/releases/stable/riscv64/ch02s01.en.html): first official Debian release for riscv64
- [Fedora on RISC-V, FOSDEM 2026](https://archive.fosdem.org/2026/events/attachments/SQGLW7-fedora-on-riscv/slides/266759/fedora-ri_x3tr93d.pdf): current baseline RV64GC, RVA23 a future goal
- [Ubuntu 25.10 requires RVA23 (heise)](https://heise.de/-10538066): Ubuntu 24.04 requires RVA20
- [Genesys 2](https://digilent.com/shop/genesys-2-kintex-7-fpga-development-board/) and [Nexys Video](https://digilent.com/shop/nexys-video-artix-7-fpga-trainer-board-for-multimedia-applications/) product pages
- [Trenz TE0712-03-82C36-A listing](https://www.digikey.bg/en/products/detail/trenz-electronic-gmbh/TE0712-03-82C36-A/16910388): Artix-7 200T, 1 GB
- [Vivado device availability by tier](https://docs.amd.com/r/en-US/ug973-vivado-release-notes-install-license/Device-Availability-by-Subscription-Tier)
- Board prices: [Arty A7-100T](https://digilent.com/shop/arty-a7-100t-artix-7-fpga-development-board/), [Nexys A7-100T](https://digilent.com/shop/nexys-a7-fpga-trainer-board-recommended-for-ece-curriculum/), [ULX3S](https://crowdsupply.com/radiona/ulx3s), [Tang Primer 20K listing](https://www.newegg.com/p/2T4-0ACS-00211)

Not checked against a source and labeled as such: effort estimates, the 2 to 4 month cost of staying on MIPS, the Tang Primer 20K's DRAM size, the FPGA module and parts costs, the 4-layer carrier board, the clock speed of a 180 nm core, whether an RV64IMA core with caches and MMU fits the Arty A7-100T, Debian's speed on CVA6, and VexiiRiscv's details.

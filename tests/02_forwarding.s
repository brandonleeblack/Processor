# Back-to-back dependences: EX/MEM -> EX and MEM/WB -> EX forwarding,
# both ALU operands, and the register file write-then-read bypass.
        li    $t0, 1
        addiu $t1, $t0, 1          # EX/MEM -> EX (rs)            expect $t1 = 2
        addu  $t2, $t1, $t0        # EX/MEM rs, MEM/WB rt         expect $t2 = 3
        addu  $t3, $t2, $t2        # both operands from EX/MEM    expect $t3 = 6
        addu  $t4, $t3, $t1        # rs from EX/MEM, rt reg file  expect $t4 = 8
        sll   $t5, $t4, 2          # shift reads rt via forwarding expect $t5 = 32
        sub   $t6, $t5, $t3        # expect $t6 = 26
        nop
        addu  $t7, $t6, $t0        # MEM/WB -> EX after one gap   expect $t7 = 27
        addu  $t7, $t7, $t7        # same reg rewritten           expect $t7 = 54
        addiu $t7, $t7, 1          # newest value wins            expect $t7 = 55
        addu  $zero, $t7, $t7      # writes to $0 are ignored
        addu  $s0, $zero, $t7      # must not forward into $0     expect $s0 = 55
        li    $gp, 0x200
        sw    $t7, 0($gp)          # store data forwarded         expect mem[0x200] = 55
        halt

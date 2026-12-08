# Load-use hazards: one-cycle stall, then MEM/WB forwarding.
        li    $gp, 0x100
        li    $t0, 1234
        sw    $t0, 0($gp)
        lw    $t1, 0($gp)
        addiu $t2, $t1, 1          # load-use stall               expect $t2 = 1235
        lw    $t3, 0($gp)
        nop
        addu  $t4, $t3, $t3        # no stall needed (one gap)    expect $t4 = 2468
        lw    $t5, 0($gp)
        sw    $t5, 4($gp)          # load -> store data            expect mem[0x104] = 1234
        lw    $t6, 4($gp)
        lw    $t7, 0($t6)          # load address from load (stall) ($t6=1234 -> word 0x4d0)
        addiu $s0, $gp, 8
        sw    $gp, 0($s0)          # address forwarded             expect mem[0x108] = 0x100
        lw    $s1, 0($s0)
        lw    $s2, 0($s1)          # pointer chase                 expect $s2 = 1234
        halt

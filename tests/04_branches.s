# Branches decided in ID: taken / not taken, every condition, operands that
# need ID forwarding or a stall, and squashing of the wrongly fetched instruction.
        li    $t0, 5
        li    $t1, 5
        li    $s0, 0
        beq   $t0, $t1, L1         # taken
        addiu $s0, $s0, 100        # squashed (must not execute)
L1:     bne   $t0, $t1, bad        # not taken
        addiu $s0, $s0, 1          # runs                         -> 1
        addiu $t2, $t0, -5         # t2 = 0, produced in EX ...
        beq   $t2, $zero, L2       # ... branch needs it: 1-cycle stall then ID forward
        addiu $s0, $s0, 100
L2:     li    $gp, 0x100
        sw    $t0, 0($gp)
        lw    $t3, 0($gp)
        bne   $t3, $t0, bad        # load then branch: 2-cycle stall
        addiu $s0, $s0, 2          # -> 3
        li    $t4, -3
        bltz  $t4, L3
        addiu $s0, $s0, 100
L3:     bgez  $t4, bad
        blez  $zero, L4            # 0 <= 0 taken
        addiu $s0, $s0, 100
L4:     bgtz  $zero, bad
        bgtz  $t0, L5
        addiu $s0, $s0, 100
L5:     bgez  $zero, L6
        addiu $s0, $s0, 100
L6:     li    $t5, 10              # countdown loop: backward branch
        li    $s1, 0
loop:   addu  $s1, $s1, $t5
        addiu $t5, $t5, -1
        bne   $t5, $zero, loop     # depends on the instruction right before it
        j     done                 # expect $s1 = 55
bad:    li    $s7, 0xbad
        halt
done:   addiu $s0, $s0, 4          # expect $s0 = 7
        halt                       # expect $s7 = 0

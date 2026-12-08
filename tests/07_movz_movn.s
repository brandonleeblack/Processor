# movz / movn: RegWrite decided in EX from "= 0?" on rt, including a
# forwarded rt and forwarding of a cancelled move.
        li    $t0, 11
        li    $t1, 22
        li    $t2, 0
        li    $s0, 1
        li    $s1, 1
        movz  $s0, $t0, $t2        # t2 == 0 -> move               expect $s0 = 11
        movn  $s1, $t0, $t2        # t2 == 0 -> no move            expect $s1 = 1
        addiu $t3, $zero, 5
        movn  $s2, $t1, $t3        # rt forwarded, nonzero -> move expect $s2 = 22
        movz  $s2, $t0, $t3        # cancelled: $s2 keeps 22
        addu  $s3, $s2, $zero      # must forward 22, not 11       expect $s3 = 22
        movz  $s4, $t1, $zero      # expect $s4 = 22
        beq   $s4, $t1, ok         # branch reads a move result
        li    $s5, 0xbad
ok:     halt                       # expect $s5 = 0

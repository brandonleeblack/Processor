# A real program: fill an array, bubble sort it, sum it.
        li    $gp, 0x100
        li    $t0, 0               # i
        li    $t1, 8               # n
        li    $t2, 37              # pseudo-random seed
fill:   sll   $t3, $t0, 2
        addu  $t3, $t3, $gp
        mul   $t2, $t2, $t2
        andi  $t2, $t2, 0x3ff
        addiu $t2, $t2, 13
        sw    $t2, 0($t3)
        addiu $t0, $t0, 1
        bne   $t0, $t1, fill
        li    $s0, 0               # outer
outer:  li    $s1, 0
        addiu $s2, $t1, -1
        sub   $s2, $s2, $s0
inner:  sll   $t3, $s1, 2
        addu  $t3, $t3, $gp
        lw    $t4, 0($t3)
        lw    $t5, 4($t3)
        slt   $t6, $t5, $t4
        beq   $t6, $zero, noswap
        sw    $t5, 0($t3)
        sw    $t4, 4($t3)
noswap: addiu $s1, $s1, 1
        bne   $s1, $s2, inner
        addiu $s0, $s0, 1
        addiu $t7, $t1, -1
        bne   $s0, $t7, outer
        li    $v0, 0               # sum and check sortedness
        li    $v1, 1               # 1 = sorted
        li    $t0, 0
chk:    sll   $t3, $t0, 2
        addu  $t3, $t3, $gp
        lw    $t4, 0($t3)
        addu  $v0, $v0, $t4
        addiu $t0, $t0, 1
        beq   $t0, $t1, end
        lw    $t5, 4($t3)
        slt   $t6, $t5, $t4
        movn  $v1, $zero, $t6      # clear flag if out of order
        j     chk
end:    halt                       # expect $v1 = 1

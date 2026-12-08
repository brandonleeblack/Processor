# Calls and returns: jal writes $31 = PC+4, jr reads a forwarded register.
        li    $sp, 0x3f0
        li    $a0, 6
        jal   fact                 # factorial(6) recursively
        move  $s0, $v0             # expect $s0 = 720
        jal   leaf
        addu  $s1, $ra, $zero      # $ra right after jal returns
        la    $t0, target
        jr    $t0                  # jr on a value made one instruction earlier
        li    $s2, 0xbad
target: li    $s3, 1               # expect $s3 = 1
        halt                       # expect $s2 = 0

leaf:   jr    $ra                  # jr right after jal: $ra from EX/MEM (jal's PC+4)

fact:   addiu $sp, $sp, -8
        sw    $ra, 4($sp)
        sw    $a0, 0($sp)
        li    $v0, 1
        blez  $a0, fret
        addiu $a0, $a0, -1
        jal   fact
        lw    $a0, 0($sp)
        mul   $v0, $v0, $a0
fret:   lw    $ra, 4($sp)
        addiu $sp, $sp, 8
        jr    $ra                  # $ra from a load two instructions back

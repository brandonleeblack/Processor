# Byte / halfword stores and sign-extended byte / halfword loads.
        li    $gp, 0x100
        li    $t0, 0x8899aabb
        sw    $t0, 0($gp)
        lb    $s0, 0($gp)          # expect $s0 = 0xffffffbb
        lb    $s1, 2($gp)          # expect $s1 = 0xffffff99
        lb    $s2, 1($gp)          # expect $s2 = 0xffffffaa
        lb    $s3, 3($gp)          # expect $s3 = 0xffffff88
        lh    $s4, 2($gp)          # expect $s4 = 0xffff8899
        lh    $s5, 0($gp)          # expect $s5 = 0xffffaabb
        li    $t1, 0x7f
        sb    $t1, 1($gp)          # word becomes 0x88997fbb
        li    $t2, 0x1234
        sh    $t2, 2($gp)          # word becomes 0x12347fbb       expect mem[0x100] = 0x12347fbb
        lw    $s6, 0($gp)          # expect $s6 = 0x12347fbb
        lb    $s7, 1($gp)          # expect $s7 = 0x7f
        sb    $t0, 4($gp)
        sb    $t0, 7($gp)          # expect mem[0x104] = 0xbb0000bb
        halt

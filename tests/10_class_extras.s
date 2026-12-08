# Instructions from the class list added in this round: seb, seh, rotr, rotrv,
# plus immediates whose top bit is set (zero-extended for andi/ori/xori,
# sign-extended for addi/slti/sltiu).
        li    $t0, 0x1234abcd
        seb   $s0, $t0             # expect $s0 = 0xffffffcd
        seh   $s1, $t0             # expect $s1 = 0xffffabcd
        li    $t1, 0x7f
        seb   $s2, $t1             # expect $s2 = 0x7f
        rotr  $s3, $t0, 8          # expect $s3 = 0xcd1234ab
        rotr  $s4, $t0, 0          # expect $s4 = 0x1234abcd
        li    $t2, 4
        rotrv $s5, $t0, $t2        # expect $s5 = 0xd1234abc
        addiu $t3, $t2, 12
        rotrv $s6, $s5, $t3        # forwarded amount (16)        expect $s6 = 0x4abcd123
        seh   $s7, $s6             # forwarded source             expect $s7 = 0xffffd123
        andi  $a0, $t0, 0xff00     # expect $a0 = 0xab00
        ori   $a1, $zero, 0x8001   # expect $a1 = 0x8001
        xori  $a2, $zero, 0xffff   # expect $a2 = 0xffff
        addi  $a3, $zero, -2       # expect $a3 = 0xfffffffe
        sltiu $v0, $t0, -1         # compare with 0xffffffff     expect $v0 = 1
        slti  $v1, $t0, -1         # expect $v1 = 0
        halt

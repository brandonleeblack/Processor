# 64-bit ALU output into HI/LO: mult/multu, mthi/mtlo, madd/msub, mul.
        li    $t0, 100000
        li    $t1, -300000
        mult  $t0, $t1             # -30,000,000,000
        mfhi  $s0                  # expect $s0 = 0xfffffff9
        mflo  $s1                  # expect $s1 = 0x03dc5400
        multu $t0, $t1
        mfhi  $s2                  # expect $s2 = 0x00018699
        li    $t2, -17
        li    $t3, 5
        multu $t2, $t3             # 0xffffffef * 5
        mfhi  $s3                  # expect $s3 = 4
        mflo  $s4                  # expect $s4 = 0xffffffab
        mult  $t2, $t3
        mfhi  $s5                  # expect $s5 = 0xffffffff
        li    $t4, 7
        mthi  $t4
        mtlo  $t3
        madd  $t3, $t3             # {7,5} + 25
        mflo  $s6                  # expect $s6 = 30
        mfhi  $s7                  # expect $s7 = 7
        msub  $t4, $t4             # 30 - 49 = -19 (borrows from HI)
        mflo  $a0                  # expect $a0 = 0xffffffed
        mfhi  $a1                  # expect $a1 = 6
        mul   $a2, $t2, $t3        # expect $a2 = -85
        addiu $a3, $a2, 85         # mul result forwarded          expect $a3 = 0
        halt

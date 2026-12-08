# Basic ALU, immediates and shifts (spaced out with independent work)
        li    $t0, 25
        li    $t1, -7
        li    $t2, 0x12345678
        add   $s0, $t0, $t1        # expect $s0 = 18
        sub   $s1, $t0, $t1        # expect $s1 = 32
        and   $s2, $t2, $t0        # 0x12345678 & 25
        or    $s3, $t0, $t1        # expect $s3 = 0xfffffff9
        xor   $s4, $t2, $t2        # expect $s4 = 0
        nor   $s5, $t0, $zero      # expect $s5 = 0xffffffe6
        slt   $s6, $t1, $t0        # expect $s6 = 1
        sltu  $s7, $t1, $t0        # expect $s7 = 0
        andi  $a0, $t1, 0xff       # zero-extended: expect $a0 = 0xf9
        ori   $a1, $zero, 0x8000   # expect $a1 = 0x8000
        xori  $a2, $t0, 0xffff     # expect $a2 = 0xffe6
        slti  $a3, $t1, -6         # expect $a3 = 1
        sltiu $v0, $t0, -1         # expect $v0 = 1
        lui   $v1, 0xbeef          # expect $v1 = 0xbeef0000
        sll   $t3, $t0, 4          # expect $t3 = 400
        srl   $t4, $t1, 28         # expect $t4 = 0xf
        sra   $t5, $t1, 1          # expect $t5 = 0xfffffffc
        li    $t6, 3
        sllv  $t7, $t0, $t6        # expect $t7 = 200
        srav  $t8, $t1, $t6        # expect $t8 = 0xffffffff
        srlv  $t9, $t2, $t6        # expect $t9 = 0x02468acf
        halt

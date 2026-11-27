    .option norvc
    .option norelax

    .section .text.init
    .org 0xc0
    j       .Ltrap

    .org 0x100
    .globl _start
_start:
    li      a0, 1
    la      s0, warm_code
    jal     ra, warm_code
    li      t0, 1
    bne     a1, t0, .Lexit
    li      t0, 0x00200593          # addi a1, zero, 2
    sw      t0, 0(s0)
    fence.i
    jal     ra, warm_code
    li      t0, 2
    bne     a1, t0, .Lexit

    # Modify a target that has never been fetched.
    li      a0, 2
    la      s0, cold_code
    li      t0, 0x00300593
    sw      t0, 0(s0)
    fence.i
    jal     ra, cold_code
    li      t0, 3
    bne     a1, t0, .Lexit

    # Replace the instruction at FENCE.I+4. Both instructions straddle
    # fetch words. The reserved fields also name a high rs1 and rd (a2).
    li      a0, 3
    li      a2, 17
    la      s0, .Lnext
    li      t0, 0x0040
    sh      t0, 2(s0)
    .balign 4
    .2byte  0x0001                 # c.nop
    .4byte  0xffef960f             # FENCE.I with nonzero reserved fields
.Lnext:
    .4byte  0x00100593
    li      t0, 4
    bne     a1, t0, .Lexit
    li      t0, 17
    bne     a2, t0, .Lexit

    # Evict the old target to the victim cache when it is enabled.
    li      a0, 4
    jal     ra, warm_code
    jal     ra, conflict_code
    la      s0, warm_code
    li      t0, 0x00500593
    sw      t0, 0(s0)
    fence.i
    jal     ra, warm_code
    li      t0, 5
    bne     a1, t0, .Lexit

#if TCM
    li      a0, 5
    li      s0, 0x00480000
    li      t0, 0x00600593
    sw      t0, 0(s0)
    li      t0, 0x00008067          # ret
    sw      t0, 4(s0)
    fence.i
    jalr    ra, 0(s0)
    li      t0, 6
    bne     a1, t0, .Lexit
    li      t0, 0x00700593
    sw      t0, 0(s0)
    fence.i
    jalr    ra, 0(s0)
    li      t0, 7
    bne     a1, t0, .Lexit
#endif

    # Consecutive FENCE.I instructions without preceding stores.
    fence.i
    fence.i

    li      a0, 6
    la      s0, write_data
    li      t0, 1
    sw      t0, 0(s0)
    sw      t0, 4(s0)
    sw      t0, 8(s0)
    sw      t0, 12(s0)
    sw      t0, 16(s0)
    fence.i
    lw      t1, 0(s0)
    bne     t1, t0, .Lexit
    lw      t1, 4(s0)
    bne     t1, t0, .Lexit
    lw      t1, 8(s0)
    bne     t1, t0, .Lexit
    lw      t1, 12(s0)
    bne     t1, t0, .Lexit
    lw      t1, 16(s0)
    bne     t1, t0, .Lexit

    # RAM writes followed by FENCE W,O and a write to MTIMECMPLO.
    li      a0, 7
    li      s1, 0x00490010
    li      t0, 2
    sw      t0, 0(s0)
    sw      t0, 4(s0)
    sw      t0, 8(s0)
    sw      t0, 12(s0)
    sw      t0, 16(s0)
    fence   w, o
    sw      t0, 0(s1)
    lw      t1, 0(s1)
    bne     t1, t0, .Lexit
    lw      t1, 16(s0)
    bne     t1, t0, .Lexit

    li      a0, 8
    li      t0, 3
    sw      t0, 16(s0)
    .4byte  0x8330000f             # FENCE.TSO
    sw      t0, 0(s1)
    lw      t1, 0(s1)
    bne     t1, t0, .Lexit
    lw      t1, 16(s0)
    bne     t1, t0, .Lexit

    li      a0, 9
    li      t0, 4
    sw      t0, 16(s0)
    .4byte  0x533f060f             # Reserved fm and nonzero rs1/rd
    sw      t0, 0(s1)
    lw      t1, 0(s1)
    bne     t1, t0, .Lexit
    li      t0, 17
    bne     a2, t0, .Lexit

    li      a0, 0
.Lexit:
    jalr    zero, 0xf8(zero)
.Ltrap:
    li      a0, 10
    j       .Lexit

    .section .text
    .balign 16
warm_code:
    li      a1, 1
    ret

    .balign 16
cold_code:
    li      a1, 1
    ret

    .org 0x4000
conflict_code:
    ret

    .section .data
    .balign 16
write_data:
    .zero   20

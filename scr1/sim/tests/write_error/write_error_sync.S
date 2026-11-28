.option norvc
    .option norelax
    .section .text.init

    .org 0xc0
    j       trap_entry
    .org 0x100
    .globl _start
_start:
    li      a0, 1
    csrwi   mie, 0
    li      s0, 0x18000           # Cacheable, outside the posted RAM window
    li      s1, 0x00490020
    li      t0, 0x11223344
    sw      t0, 0(s0)
    lw      t1, 0(s0)
    bne     t0, t1, finish

    li      a0, 2
    li      a3, 0
    li      t0, 0xaabbccdd
faulting_store:
    sw      t0, 0(s0)
    beqz    a3, finish
    fence
    lw      t0, 0(s0)
#ifdef WRITE_ERROR_PARTIAL
    li      t1, 0x112233dd
#else
    li      t1, 0x11223344
#endif
    bne     t0, t1, finish

    lw      t0, 0(s1)
    bnez    t0, finish
    lw      t0, 16(s1)
    bnez    t0, finish
    li      a0, 0
finish:
    jalr    zero, 0xf8(zero)

trap_entry:
    csrr    a1, mcause
    li      a2, 7
    bne     a1, a2, trap_failed
    csrr    a1, mtval
    bne     a1, s0, trap_failed
    csrr    a1, mepc
    la      a2, faulting_store
    bne     a1, a2, trap_failed
    addi    a1, a1, 4
    csrw    mepc, a1
    li      a3, 1
    mret
trap_failed:
    li      a0, 10
    j       finish

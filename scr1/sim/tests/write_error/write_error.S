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
    csrci   mstatus, 8
    li      a3, 0                  # External IRQ count
    li      a4, 0                  # Timer IRQ count
    li      s0, 0x8000
    li      s1, 0x00490020
#if IPIC
    li      t0, 15
    csrw    0xbf6, t0
    csrw    0xbf7, 2              # Enable active-high level input 15
#endif

    li      t0, 0x11223344
    sw      t0, 0(s0)             # First matching store succeeds
    fence
    lw      t1, 0(s0)
    bne     t0, t1, finish

    li      a0, 2
    li      t0, 0xaabbccdd
    li      t1, 0x0000eeff
    sw      t0, 0(s0)             # Failed word write
    sw      t0, 4(s0)             # Successful write to the same line
    sh      t1, 16(s0)            # Failed halfword write on another line
    sw      t1, 64(s0)            # Successful write to another line
    fence

    lw      t0, 0(s1)
    li      t1, 3                 # Pending and multiple, recovery finished
    bne     t0, t1, finish
    lw      t0, 4(s1)
    bne     t0, s0, finish
    lw      t0, 8(s1)
    li      t1, 0xaabbccdd
    bne     t0, t1, finish
    lw      t0, 12(s1)
    li      t1, 6                 # Posted bus error, WORD
    bne     t0, t1, finish
    lw      t0, 16(s1)
    li      t1, 2
    bne     t0, t1, finish
    bnez    a3, finish

    li      a0, 3
    lw      t0, 0(s0)
#ifdef WRITE_ERROR_PARTIAL
    li      t1, 0x112233dd
#else
    li      t1, 0x11223344
#endif
    bne     t0, t1, finish
    lw      t0, 4(s0)
    li      t1, 0xaabbccdd
    bne     t0, t1, finish
    lw      t0, 16(s0)
#ifdef WRITE_ERROR_PARTIAL
    li      t1, 0x556677ff
#else
    li      t1, 0x55667788
#endif
    bne     t0, t1, finish
    lw      t0, 64(s0)
    li      t1, 0xeeff
    bne     t0, t1, finish

    li      a0, 4
    li      t0, 0x800              # Machine external IRQ
    csrw    mie, t0
    csrsi   mstatus, 8
wait_external:
    beqz    a3, wait_external
    li      t0, 1
    bne     a3, t0, finish
    lw      t0, 0(s1)
    bnez    t0, finish

    li      a0, 5
    csrci   mstatus, 8
    li      t0, 0x77
    sb      t0, 0(s0)              # Third fault after diagnostics clear
    fence.i
    lw      t0, 0(s1)
    li      t1, 1
    bne     t0, t1, finish
    lw      t0, 12(s1)
    li      t1, 4                 # Posted bus error, BYTE
    bne     t0, t1, finish
    lw      t0, 16(s1)
    li      t1, 1
    bne     t0, t1, finish
    sw      zero, -16(s1)          # MTIMECMPLO
    sw      zero, -12(s1)          # MTIMECMPHI
    li      t0, 0x880
    csrw    mie, t0
    csrsi   mstatus, 8
wait_sources:
    li      t0, 2
    bne     a3, t0, wait_sources
    beqz    a4, wait_sources
    lw      t0, 0(s1)
    bnez    t0, finish

    li      a0, 0
finish:
    jalr    zero, 0xf8(zero)

trap_entry:
    csrr    a1, mcause
    li      a2, 0x8000000b
    beq     a1, a2, external_irq
    li      a2, 0x80000007
    beq     a1, a2, timer_irq
    li      a0, 10
    j       finish

external_irq:
#if IPIC
    csrw    0xbf5, zero            # SOI
    csrr    a1, 0xbf0              # CISV
    li      a2, 15
    bne     a1, a2, irq_failed
#endif
    lw      a1, 4(s1)
    bne     a1, s0, irq_failed
    li      a1, 1
    sw      a1, 20(s1)             # Clear the source before EOI
    lw      a1, 0(s1)
    bnez    a1, irq_failed
#if IPIC
    csrw    0xbf4, zero            # EOI
#endif
    addi    a3, a3, 1
    mret
timer_irq:
    li      a1, -1
    sw      a1, -12(s1)
    addi    a4, a4, 1
    mret
irq_failed:
    li      a0, 11
    j       finish

    .org 0x7f00
    .word 0x11223344, 0, 0, 0, 0x55667788

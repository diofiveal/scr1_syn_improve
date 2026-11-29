    .option norvc
    .option norelax
    .section .text.init

    .org 0xc0
    j       trap_entry
    .org 0x100
    .globl _start
_start:
    li      sp, 0x9000
    csrwi   mie, 0
    li      a0, 1
    jal     ra, leaf
    li      a0, 2
    li      a2, 2
    jal     zero, run_depth
depth_two_done:
    li      a0, 3
    li      a2, 8
    jal     zero, run_depth
depth_eight_done:
    li      a0, 4
    li      a2, 9
    jal     zero, run_depth
depth_nine_done:
    li      a0, 5
    li      a2, 16
    jal     zero, run_depth
depth_sixteen_done:
    li      a0, 6
    li      a3, 4
repeat_leaf:
    jal     ra, leaf
    addi    a3, a3, -1
    bnez    a3, repeat_leaf

    li      a0, 7
    la      t0, leaf
    jalr    ra, 0(t0)

    li      a0, 8
    .balign 4
    .option push
    .option rvc
    c.jal   compressed_leaf
    .option pop
    nop
    la      t0, compressed_leaf
    .option push
    .option rvc
    c.jalr  t0
    .option pop
    nop

    li      a0, 9
    jal     ra, forced_miss
miss_return:
    jal     zero, unexpected      # A prediction using RAS reaches this slot
    jal     ra, flush_in_call

    li      a0, 10
    li      a3, 0
    li      t0, 0x18000
    sw      zero, 0(t0)            # Delayed synchronous access ahead of the call
    jal     ra, leaf
faulting_store:
    sw      zero, 1(t0)            # An older MEM exception can cancel the queued call
cancelled_call:
    jal     ra, unexpected
after_exception:
    li      t1, 1
    bne     a3, t1, finish

    li      a0, 11
    li      a3, 0
    jal     ra, interrupted_call
    li      t1, 1
    bne     a3, t1, finish

    li      a0, 0
finish:
    jalr    zero, 0xf8(zero)

run_depth:
    la      t0, depth_returns
    addi    t1, a0, -2
    slli    t1, t1, 2
    add     t0, t0, t1
    lw      s0, 0(t0)
    li      a1, 0
    jal     ra, recurse
    bne     a1, a2, finish
    jalr    zero, 0(s0)

recurse:
    addi    a1, a1, 1
    beq     a1, a2, leaf
    addi    sp, sp, -4
    sw      ra, 0(sp)
    jal     ra, recurse
    lw      ra, 0(sp)
    addi    sp, sp, 4
leaf:
    jalr    zero, 0(ra)

    .balign 4
compressed_leaf:
    .option push
    .option rvc
    c.nop
    c.jr    ra                    # Channel 2 at address 4n+2
    .option pop

forced_miss:
    addi    ra, ra, 4
    jalr    zero, 0(ra)

flush_in_call:
    fence.i
    jalr    zero, 0(ra)

interrupted_call:
    li      t0, 0x00490000
    sw      zero, 16(t0)
    sw      zero, 20(t0)
    li      t1, 0x80
    csrw    mie, t1
    csrsi   mstatus, 8
wait_timer:
    beqz    a3, wait_timer
    jalr    zero, 0(ra)

trap_entry:
    csrr    a1, mcause
    li      a2, 0x80000007
    beq     a1, a2, timer_irq
    li      a2, 6
    bne     a1, a2, unexpected
    csrr    a1, mepc
    la      a2, faulting_store
    bne     a1, a2, unexpected
    la      a1, after_exception
    csrw    mepc, a1
    addi    a3, a3, 1
    mret
timer_irq:
    csrwi   mie, 0
    addi    a3, a3, 1
    mret
unexpected:
    li      a0, 12
    j       finish

    .balign 4
depth_returns:
    .word   depth_two_done, depth_eight_done, depth_nine_done, depth_sixteen_done

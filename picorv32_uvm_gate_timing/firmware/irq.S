# Interrupt program for gate_irq_test: prints "irq", then one '!' for each interrupt, and ends
# after three. The CPU has no q registers (ENABLE_IRQ_QREGS 0 in synth.ys): an interrupt puts the
# return address in x3 and the pending lines in x4, and retirq returns to x3.

        .macro  maskirq rd, rs          # rd = old mask, mask = rs (1: line off)
        .insn   r 0x0b, 6, 3, \rd, \rs, x0
        .endm
        .macro  retirq
        .insn   r 0x0b, 0, 2, x0, x0, x0
        .endm

        .option norelax
        .section .text
        .globl _start
_start:
        j       main

        .balign 16                      # 0x10: where the CPU goes on an interrupt
handler:
        li      t0, '!'
        sw      t0, 0(a0)
        addi    s0, s0, 1               # interrupts served
        retirq

main:
        lui     a0, 0x10000             # console
        li      s0, 0
        li      s1, 3
        li      a2, 'i'
        sw      a2, 0(a0)
        li      a2, 'r'
        sw      a2, 0(a0)
        li      a2, 'q'
        sw      a2, 0(a0)
        maskirq x0, x0                  # all lines on
wait:
        blt     s0, s1, wait
        li      a2, -1
        maskirq x0, a2                  # all lines off, so that ebreak raises trap
        li      a2, '\n'
        sw      a2, 0(a0)
        li      a5, 123456789           # tests passed
        lui     a6, 0x20000
        sw      a5, 0(a6)
        ebreak
        .balign 4

# Short program for the gate-level simulation: prints "hello world" one character at a
# time, checks a sum, and ends the test. (The RTL example's firmware first waits for an
# interrupt at about 82 us, which takes too long to reach with gates.)
#
# testbench.v: a store to 0x10000000 prints a character; storing 123456789 to
# 0x20000000 marks the test as passed; ebreak then stops the CPU ("trap").

        .section .text
        .globl _start
_start:
        lui     a0, 0x10000             # console
        la      a1, message
        li      a3, 0                   # sum of the characters
next:
        lbu     a2, 0(a1)
        beqz    a2, done
        sw      a2, 0(a0)
        add     a3, a3, a2
        addi    a1, a1, 1
        j       next
done:
        li      a4, 1126                # the sum of "hello world\n"
        bne     a3, a4, stop
        li      a5, 123456789
        lui     a6, 0x20000
        sw      a5, 0(a6)
stop:
        ebreak

message:
        .asciz  "hello world\n"

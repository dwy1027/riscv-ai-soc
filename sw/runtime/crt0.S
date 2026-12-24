    .section .text.start
    .globl _start
_start:
    lui  sp, %hi(_stack_top)
    addi sp, sp, %lo(_stack_top)
    // zero .bss
    la   t0, _bss_start
    la   t1, _bss_end
1:
    bgeu t0, t1, 2f
    sw   zero, 0(t0)
    addi t0, t0, 4
    j    1b
2:
    call main
    // main returns status in a0; 0 means pass -> tohost 1
    li   t0, 0x10002000
    bnez a0, 3f
    li   t1, 1
    sw   t1, 0(t0)
    j    4f
3:
    slli t1, a0, 1
    ori  t1, t1, 1
    sw   t1, 0(t0)
4:
    j    4b

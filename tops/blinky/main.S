# blinky 程序 — ODR/LED 极性/延时长短的坑见 NOTES.md
    .text
    .globl _start
_start:
    li   a0, 0x4002         # ODR
    li   a1, 0x55
    li   a2, 0xAA
loop:
    sw   a1, 0(a0)
    jal  ra, delay
    sw   a2, 0(a0)
    jal  ra, delay
    j    loop

delay:                      # 2.1M 次 ≈ 0.55s @27MHz, 短了会"恒亮看不见闪"
    li   t0, 2100000
1:  addi t0, t0, -1
    bnez t0, 1b
    ret

# main-fast.S — blinky 行级仿真专用快速版（仅延时缩短，其余同 main.S）——用法与警告见 NOTES.md
    .text
    .globl _start
_start:
    li   a0, 0x4000         # ODR
    li   a1, 0x55
    li   a2, 0xAA
loop:
    sw   a1, 0(a0)
    call delay
    sw   a2, 0(a0)
    call delay
    j    loop

delay:                      # 仿真版：200 次 ≈ 2000 拍/翻转，几秒仿真可看多次交替
    li   t0, 200
1:  addi t0, t0, -1
    bnez t0, 1b
    ret

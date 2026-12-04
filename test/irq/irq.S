# irq.S — rv32-cpu 中断进入/返回测试（irq 端口驱动；mret 测试的另一半边）
# 约定：x10 = 使能后 mstatus（期望 0x8）；x11 = 使能后 mie（期望 0x8）
#       x16/x17/x18 = handler 内快照 mstatus/mepc/mcause（tb 侧断言）
#       x19 = handler 进入计数（期望 2）
# mstatus 相关位（RV32）：MIE=bit3，MPIE=bit7
    .option norvc
    .section .text.init, "ax"
    .globl _start
_start:
    li      x5, %lo(handler)
    csrrw   x0, 0x305, x5     # mtvec <- handler(0x100)
    csrrsi  x0, 0x304, 0x8    # mie.MEIE(bit3) <- 1（zimm 是位掩码）
    csrrsi  x0, 0x300, 0x8    # mstatus.MIE(bit3) <- 1
    csrrs   x10, 0x300, x0    # 期望 0x8（仅 MIE=1，MPIE 仍 0）
    csrrs   x11, 0x304, x0    # 期望 0x8
main_loop:
    jal     x0, main_loop     # 单条自旋：mepc 可精确断言 == main_loop(0x18)

    .org 0x100
handler:
    csrrs   x16, 0x300, x0    # 压栈后 mstatus（期望 0x80: MPIE=1, MIE=0）
    csrrs   x17, 0x341, x0    # mepc（期望 0x18）
    csrrs   x18, 0x342, x0    # mcause（期望 0x8000000B: bit31=中断, 码11）
    addi    x19, x19, 1       # 进入计数
    mret                      # 弹栈：MIE<-MPIE(1)、MPIE<-1 → 0x88

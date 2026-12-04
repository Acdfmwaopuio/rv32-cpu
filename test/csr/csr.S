# csr.S — rv32-cpu Zicsr 指令测试（csrrw/csrrs/csrrc/csrrwi/csrrsi/csrrci）
# 目标 CSR：0x300(mstatus 简化) / 0x305(mtvec) / 0x341(mepc) / 0x342(mcause)
# 约定：x8..x17 = case0..9 fail 标志；x20 = 10(marker)；x4/x6/x7 = 期望构造，x5 = 回读/旧值
    .option norvc
    .section .text.init, "ax"
    .globl _start
_start:
    # ---- case0: csrrw 写 mtvec + 回读 + rd 捕获旧值(0)
    addi  x6, x0, 0x123
    csrrw x5, 0x305, x6     # mtvec=0x123, x5=旧值(0)
    csrrw x6, 0x305, x0     # x6=mtvec(0x123), mtvec=0(恢复)
    addi  x4, x0, 0x123
    beq   x6, x4, L0a
    addi  x8, x0, 1         # FAIL: 回读错
L0a:
    beq   x5, x0, L0ok
    addi  x8, x0, 1         # FAIL: rd 不是旧值
L0ok:
    # ---- case1: rd 捕获旧值（mepc 连写两次）
    addi  x6, x0, 1
    csrrw x0, 0x341, x6     # mepc=1（rd=x0 不需要读回）
    addi  x6, x0, 2
    csrrw x5, 0x341, x6     # x5=旧 mepc=1, mepc=2
    addi  x4, x0, 1
    beq   x5, x4, L1ok
    addi  x9, x0, 1         # FAIL
L1ok:
    # ---- case2: csrrs 置位（0|1=1）
    csrrw x0, 0x300, x0     # mstatus=0
    addi  x6, x0, 1
    csrrs x5, 0x300, x6     # x5=旧值=0, mstatus=1
    csrrw x6, 0x300, x0     # 回读=1, mstatus=0
    beq   x5, x0, L2a       # rd 应捕获旧值 0
    addi  x10, x0, 1        # FAIL
L2a:
    addi  x4, x0, 1
    beq   x6, x4, L2ok      # 回读应为 1
    addi  x10, x0, 1        # FAIL
L2ok:
    # ---- case3: csrrc 清位（3&~2=1）
    csrrw x0, 0x300, x0
    addi  x6, x0, 3
    csrrs x0, 0x300, x6     # mstatus=3
    addi  x6, x0, 2
    csrrc x5, 0x300, x6     # mstatus=1, x5=旧值=3
    csrrw x6, 0x300, x0     # 回读=1
    addi  x4, x0, 3
    beq   x5, x4, L3a
    addi  x11, x0, 1        # FAIL
L3a:
    addi  x4, x0, 1
    beq   x6, x4, L3ok
    addi  x11, x0, 1        # FAIL
L3ok:
    # ---- case4: csrrs rs1=x0 只读不写
    csrrw x0, 0x300, x0     # mstatus=0
    addi  x6, x0, 0xF
    csrrs x0, 0x300, x6     # mstatus=0xF
    csrrs x5, 0x300, x0     # 只读: x5=0xF, mstatus 不变
    addi  x4, x0, 0xF
    beq   x5, x4, L4a
    addi  x12, x0, 1        # FAIL
L4a:
    csrrw x6, 0x300, x0     # 回读 mstatus，应仍为 0xF
    beq   x6, x4, L4ok
    addi  x12, x0, 1        # FAIL
L4ok:
    # ---- case5: csrrwi 立即数（zimm=0x1F）
    csrrwi x5, 0x305, 0x1F  # mtvec=31, x5=旧值=0
    csrrw  x6, 0x305, x0    # 回读=31, mtvec=0
    addi  x4, x0, 31
    beq   x6, x4, L5a
    addi  x13, x0, 1        # FAIL
L5a:
    beq   x5, x0, L5ok
    addi  x13, x0, 1        # FAIL
L5ok:
    # ---- case6: csrrsi 置位（zimm=1；x1 显式清零让 rf_rd1 门 bug 无处藏身）
    addi  x1, x0, 0
    csrrw x0, 0x300, x0     # mstatus=0
    csrrsi x5, 0x300, 0x1   # mstatus=1, x5=旧值=0
    csrrw x6, 0x300, x0     # 回读=1
    addi  x4, x0, 1
    beq   x6, x4, L6a
    addi  x14, x0, 1        # FAIL
L6a:
    beq   x5, x0, L6ok
    addi  x14, x0, 1        # FAIL
L6ok:
    # ---- case7: csrrci 清位（3&~2=1）
    csrrw x0, 0x300, x0
    addi  x6, x0, 3
    csrrs x0, 0x300, x6     # mstatus=3
    csrrci x5, 0x300, 0x2   # mstatus=1, x5=旧值=3
    csrrw x6, 0x300, x0     # 回读=1
    addi  x4, x0, 3
    beq   x5, x4, L7a
    addi  x15, x0, 1        # FAIL
L7a:
    addi  x4, x0, 1
    beq   x6, x4, L7ok
    addi  x15, x0, 1        # FAIL
L7ok:
    # ---- case8: mepc/mcause 独立读写（0x3344 / 0x5678）
    addi  x6, x0, 0x33
    slli  x6, x6, 8
    addi  x6, x6, 0x44      # 0x3344
    csrrw x0, 0x341, x6
    addi  x6, x0, 0x56
    slli  x6, x6, 8
    addi  x6, x6, 0x78      # 0x5678
    csrrw x0, 0x342, x6
    csrrw x5, 0x341, x0     # x5=mepc=0x3344, mepc=0
    csrrw x6, 0x342, x0     # x6=mcause=0x5678, mcause=0
    addi  x4, x0, 0x33
    slli  x4, x4, 8
    addi  x4, x4, 0x44
    beq   x5, x4, L8a
    addi  x16, x0, 1        # FAIL
L8a:
    addi  x4, x0, 0x56
    slli  x4, x4, 8
    addi  x4, x4, 0x78
    beq   x6, x4, L8ok
    addi  x16, x0, 1        # FAIL
L8ok:
    # ---- case9: ecall/ebreak 当前语义=NOP 回归（执行后继续、寄存器不污染）
    ecall
    ebreak
    addi  x5, x0, 7
    addi  x4, x0, 7
    beq   x5, x4, L9ok
    addi  x17, x0, 1        # FAIL
L9ok:
    # ---- 收尾 marker + 自旋
    addi  x20, x0, 10
Lhang:
    addi  x2, x0, 0
    beq   x0, x0, Lhang
    nop

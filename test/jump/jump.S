# jump.S — rv32-cpu JAL/JALR 指令测试
# 裸机、纯寄存器。约定：
#   x8..x15 = case0..7 的 fail 标志（=1 失败；从未写/被清 0 = 通过）
#   地址常量用 addi + %lo(标签) 取：li 不吃符号，lui/auipc 本 CPU 未实现；链接基址 0，小地址 %lo 即绝对值
#   x20     = 8（用例总数 marker，最后写入）
#   结尾 jal 自旋（向后跳）；失效则滑出程序末尾，tb 据此判 end
    .option norvc
    .section .text.init, "ax"
    .globl _start
_start:
    # ---- case0: jal x0 前跳（rd=x0）
    jal  x0, L0t
    addi x8, x0, 1          # FAIL: 没跳
L0t:
    # ---- case1: jal x5 前跳 + 链接值 = 下一条指令地址
    jal  x5, L1t
L1r:
    addi x9, x0, 1          # FAIL: 没跳（x5 也不会对）
L1t:
    addi x6, x0, %lo(L1r)
    beq  x5, x6, L1ok
    addi x9, x0, 1          # FAIL: x5 != 返回地址
L1ok:
    # ---- case2: jal x0 后跳
    addi x7, x0, 0
    jal  x0, L2b
L2v:
    addi x7, x0, 1          # 后跳落点: visited=1
    jal  x0, L2c
L2b:
    jal  x0, L2v            # 被测的后跳
    addi x10, x0, 1         # FAIL: 后跳没跳
L2c:
    li   x6, 1
    beq  x7, x6, L2ok
    addi x10, x0, 1         # FAIL: visited != 1
L2ok:
    # ---- case3: jalr x0, 0(x1) —— rs1 基址 + 0 偏移
    addi x1, x0, %lo(L3t)
    jalr x0, 0(x1)
    addi x11, x0, 1         # FAIL: 没跳
L3t:
    # ---- case4: jalr x0, 8(x1) —— 非零 I 型立即数
    addi x1, x0, %lo(L4t)
    addi x1, x1, -8         # 基址 = 目标 - 8
    jalr x0, 8(x1)
    addi x12, x0, 1         # FAIL
L4t:
    # ---- case5: jalr x5, 0(x1) —— 链接值
    addi x1, x0, %lo(L5t)
    jalr x5, 0(x1)
L5r:
    addi x13, x0, 1         # FAIL: 没跳
L5t:
    addi x6, x0, %lo(L5r)
    beq  x5, x6, L5ok
    addi x13, x0, 1         # FAIL: x5 != 返回地址
L5ok:
    # ---- case6: jal 调用 + jalr 返回（链接回写 + jalr 跳转 集成）
    addi x14, x0, 1         # 预判 FAIL，成功返回才清 0
    jal  x1, L6sub
L6ret:
    addi x14, x0, 0         # 成功返回 → 清 0
    # ---- case7: jal x0 长前跳（跨 100 条 nop, offset≈+408B）
    jal  x0, L7t
    .rept 100
    nop
    .endr
    addi x15, x0, 1         # FAIL: 长跳没跳
L7t:
    # ---- 收尾 marker + jal 自旋
    addi x20, x0, 8
Lhang:
    jal  x0, Lhang
    nop
L6sub:
    addi x7, x0, 1
    jalr x0, 0(x1)
    addi x14, x0, 1         # jalr 没返回成功 → FAIL

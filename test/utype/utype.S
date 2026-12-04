# utype.S — rv32-cpu LUI/AUIPC 指令测试
# 裸机、纯寄存器。约定：
#   x8..x16 = case0..8 的 fail 标志（=1 失败；从未写 = 通过）
#   x20     = 9（用例总数 marker，最后写入）
#   期望值全部用已验证过的指令（addi/slli/add）独立构造，避免用 lui 验证 lui 的自证循环
#   auipc 的期望地址用 %lo(标签) 物化（链接基址 0，小地址 %lo 即绝对值）
    .option norvc
    .section .text.init, "ax"
    .globl _start
_start:
    # ---- case0: lui 基本值: lui x5,0x123 -> 0x00123000
    lui  x5, 0x123
    addi x6, x0, 0x123
    slli x6, x6, 12
    beq  x5, x6, L0ok
    addi x8, x0, 1          # FAIL
L0ok:
    # ---- case1: lui 高位: lui x5,0x80000 -> 0x80000000
    lui  x5, 0x80000
    addi x6, x0, 1
    slli x6, x6, 31
    beq  x5, x6, L1ok
    addi x9, x0, 1          # FAIL
L1ok:
    # ---- case2: lui 全一: lui x5,0xFFFFF -> 0xFFFFF000
    lui  x5, 0xFFFFF
    addi x6, x0, -1
    slli x6, x6, 12
    beq  x5, x6, L2ok
    addi x10, x0, 1         # FAIL
L2ok:
    # ---- case3: rd=x0 投毒（lui/auipc 各一次），后续计算不受影响
    lui   x0, 0xFFFFF
    auipc x0, 0x12345
    addi  x5, x0, 7
    addi  x6, x0, 7
    beq   x5, x6, L3ok
    addi  x11, x0, 1        # FAIL
L3ok:
    # ---- case4: auipc x17,0 -> 自身地址
L4a:
    auipc x17, 0
    addi  x6, x0, %lo(L4a)
    beq   x17, x6, L4ok
    addi  x12, x0, 1        # FAIL
L4ok:
    # ---- case5: auipc x18,1 -> 自身地址 + 0x1000
L5a:
    auipc x18, 1
    addi  x6, x0, %lo(L5a)
    addi  x1, x0, 1
    slli  x1, x1, 12
    add   x6, x6, x1
    beq   x18, x6, L5ok
    addi  x13, x0, 1        # FAIL
L5ok:
    # ---- case6: auipc x19,0xFFFFF -> 自身地址 - 0x1000（负偏移）
L6a:
    auipc x19, 0xFFFFF
    addi  x6, x0, %lo(L6a)
    addi  x1, x0, -1
    slli  x1, x1, 12
    add   x6, x6, x1
    beq   x19, x6, L6ok
    addi  x14, x0, 1        # FAIL
L6ok:
    # ---- case7: lui 写后读（结果喂给 srli，覆盖 wb 写 -> 下条 ex 读的时序）
    lui  x5, 1              # 0x1000
    srli x5, x5, 12         # -> 1
    addi x6, x0, 1
    beq  x5, x6, L7ok
    addi x15, x0, 1         # FAIL
L7ok:
    # ---- case8: auipc+addi 组合（la 风格取地址）
L8a:
    auipc x5, 0
    addi  x5, x5, %lo(L8d)
    addi  x6, x0, %lo(L8a)
    addi  x1, x0, %lo(L8d)
    add   x6, x6, x1
    beq   x5, x6, L8ok
    addi  x16, x0, 1        # FAIL
L8ok:
L8d:
    # ---- 收尾 marker + 自旋
    addi x20, x0, 9
Lhang:
    addi x2, x0, 0
    beq  x0, x0, Lhang
    nop

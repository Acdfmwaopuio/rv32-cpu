# btest.S — rv32-cpu B-type branch instruction tests
# 裸机、纯寄存器（CPU 未实现 load/store/lui/jal，全用 addi + branch）
# 约定：
#   x8..x19  = case0..11 的 fail 标志（=1 表示该用例失败，永不写=通过）
#   x21      = case12（长跳转）fail 标志
#   x20      = 13（用例总数 marker，最后写入）
#   结尾自旋（向后分支）；若向后分支失效会滑出程序末尾，tb 据此判end
    .option norvc
    .section .text.init, "ax"
    .globl _start
_start:
    # ---- case0: beq  5==5      -> 期望 taken
    addi x5, x0, 5
    addi x6, x0, 5
    beq  x5, x6, 1f
    addi x8, x0, 1             # x8=1 => FAIL: 该跳不跳
1:
    # ---- case1: beq  5 vs 6    -> 期望 not taken
    addi x5, x0, 5
    addi x6, x0, 6
    beq  x5, x6, 1f
    addi x7, x0, 0
    beq  x0, x0, 2f            # 无条件跳过 fail 标记（对正确/带瑕疵的比较器都成立）
1:  addi x9, x0, 1             # x9=1 => FAIL: 不该跳却跳了
2:
    # ---- case2: bne  5 != 6    -> 期望 taken
    addi x5, x0, 5
    addi x6, x0, 6
    bne  x5, x6, 1f
    addi x10, x0, 1            # x10=1 => FAIL
1:
    # ---- case3: bne  5 == 5    -> 期望 not taken
    addi x5, x0, 5
    addi x6, x0, 5
    bne  x5, x6, 1f
    addi x7, x0, 0
    beq  x0, x0, 2f
1:  addi x11, x0, 1            # x11=1 => FAIL
2:
    # ---- case4: blt  -1 < 1    -> 期望 taken（有符号）
    addi x5, x0, -1
    addi x6, x0, 1
    blt  x5, x6, 1f
    addi x12, x0, 1            # x12=1 => FAIL
1:
    # ---- case5: blt  1 < -1    -> 期望 not taken（有符号）
    addi x5, x0, 1
    addi x6, x0, -1
    blt  x5, x6, 1f
    addi x7, x0, 0
    beq  x0, x0, 2f
1:  addi x13, x0, 1            # x13=1 => FAIL
2:
    # ---- case6: bge  -1 >= 1   -> 期望 not taken（有符号）
    addi x5, x0, -1
    addi x6, x0, 1
    bge  x5, x6, 1f
    addi x7, x0, 0
    beq  x0, x0, 2f
1:  addi x14, x0, 1            # x14=1 => FAIL
2:
    # ---- case7: bge  1 >= -1   -> 期望 taken（有符号）
    addi x5, x0, 1
    addi x6, x0, -1
    bge  x5, x6, 1f
    addi x15, x0, 1            # x15=1 => FAIL
1:
    # ---- case8: bltu 0xffffffff < 1 -> 期望 not taken（无符号）
    addi x5, x0, -1
    addi x6, x0, 1
    bltu x5, x6, 1f
    addi x7, x0, 0
    beq  x0, x0, 2f
1:  addi x16, x0, 1            # x16=1 => FAIL
2:
    # ---- case9: bltu 1 < 0xffffffff -> 期望 taken（无符号）
    addi x5, x0, 1
    addi x6, x0, -1
    bltu x5, x6, 1f
    addi x17, x0, 1            # x17=1 => FAIL
1:
    # ---- case10: bgeu 0xffffffff >= 1 -> 期望 taken（无符号）
    addi x5, x0, -1
    addi x6, x0, 1
    bgeu x5, x6, 1f
    addi x18, x0, 1            # x18=1 => FAIL
1:
    # ---- case11: bgeu 1 >= 0xffffffff -> 期望 not taken（无符号）
    addi x5, x0, 1
    addi x6, x0, -1
    bgeu x5, x6, 1f
    addi x7, x0, 0
    beq  x0, x0, 2f
1:  addi x19, x0, 1            # x19=1 => FAIL
2:
    # ---- case12: beq x0,x0 长跳转（跨 100 条 nop，offset≈+404B）-> 期望 taken
    addi x7, x0, 0
    beq  x0, x0, 3f
    .rept 100
    nop
    .endr
    addi x21, x0, 1            # x21=1 => FAIL: 长跳转没跳
3:
    # ---- 收尾 marker + 自旋（向后分支）
    addi x20, x0, 13           # x20 = 用例总数
1:  addi x7, x0, 0
    beq  x0, x0, 1b            # 原地自旋（offset -4）；若向后分支失效 -> 滑出程序
    nop

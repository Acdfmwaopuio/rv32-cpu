# alu.S — rv32-cpu R-type + I-type 运算指令测试
# 覆盖：R 型 add/sub/xor/or/and/sll/srl/sra/slt/sltu，
#       I 型 addi/xori/ori/andi/slli/srli/srai/slti/sltiu
# 判别性设计：srl/sra 互为反例、slt/sltu 互为反例、移位量取低 5 位、
#             sltiu 立即数先符号扩展再无符号比较、add/sub 回卷
# 约定：x8..x17 = case0..9 fail 标志；x20 = 10（收尾 marker）
#       x21/x22 = 运算数；x4/x6/x23 = 期望构造与结果；x1/x2/x3 = case0 遗留现场
    .option norvc
    .section .text.init, "ax"
    .globl _start
_start:
    # ---- case0: ADDI 冒烟（写后读 / x0 投毒 / 符号扩展）----
    addi  x1, x0, 5
    addi  x1, x1, 1            # x1 = 6（写后读）
    addi  x0, x0, 1            # x0 必须仍是 0（投毒）
    addi  x3, x0, 7            # 若 x0 被污染会是 8
    addi  x2, x0, -1           # x2 = ffffffff（立即数符号扩展）
    addi  x4, x0, 6
    beq   x1, x4, A0a
    addi  x8, x0, 1            # FAIL: 写后读
A0a:
    addi  x4, x0, 7
    beq   x3, x4, A0b
    addi  x8, x0, 1            # FAIL: x0 被污染
A0b:
    addi  x4, x0, 0
    beq   x0, x4, A0c
    addi  x8, x0, 1            # FAIL: x0 被污染
A0c:
    addi  x6, x0, -1           # x6 = ffffffff（后面多个用例复用作期望值）
    beq   x2, x6, A0d
    addi  x8, x0, 1            # FAIL: 符号扩展
A0d:
    # ---- case1: add/sub 进位借位回卷 ----
    lui   x21, 0x80000
    addi  x21, x21, -1         # x21 = 0x7fffffff
    addi  x22, x21, 1          # 0x7fffffff + 1 = 0x80000000（回卷）
    lui   x23, 0x80000
    beq   x22, x23, A1a
    addi  x9, x0, 1            # FAIL: add 回卷
A1a:
    addi  x22, x23, -1         # 0x80000000 - 1 = 0x7fffffff
    beq   x22, x21, A1b
    addi  x9, x0, 1            # FAIL: 负立即数
A1b:
    sub   x22, x23, x21        # 0x80000000 - 0x7fffffff = 1
    addi  x4, x0, 1
    beq   x22, x4, A1c
    addi  x9, x0, 1            # FAIL: sub
A1c:
    sub   x22, x21, x23        # 0x7fffffff - 0x80000000 = ffffffff（借位回卷）
    beq   x22, x6, A1d
    addi  x9, x0, 1            # FAIL: sub 借位
A1d:
    # ---- case2: R 型逻辑 xor/or/and（A=-8, B=3）----
    addi  x21, x0, -8          # 0xfffffff8
    addi  x22, x0, 3
    xor   x23, x21, x22        # fffffffb
    addi  x4, x0, -5
    beq   x23, x4, A2a
    addi  x10, x0, 1           # FAIL: xor
A2a:
    or    x23, x21, x22        # fffffffb
    beq   x23, x4, A2b
    addi  x10, x0, 1           # FAIL: or
A2b:
    and   x23, x21, x22        # 0
    addi  x4, x0, 0
    beq   x23, x4, A2c
    addi  x10, x0, 1           # FAIL: and
A2c:
    # ---- case3: R 型移位（srl 逻辑 / sra 算术 互为反例）----
    sll   x23, x21, x22        # fffffff8 << 3 = ffffffc0
    addi  x4, x0, -64
    beq   x23, x4, A3a
    addi  x11, x0, 1           # FAIL: sll
A3a:
    srl   x23, x21, x22        # 逻辑右移 → 0x1fffffff
    lui   x4, 0x20000
    addi  x4, x4, -1
    beq   x23, x4, A3b
    addi  x11, x0, 1           # FAIL: srl
A3b:
    sra   x23, x21, x22        # 算术右移 → ffffffff
    beq   x23, x6, A3c
    addi  x11, x0, 1           # FAIL: sra
A3c:
    # ---- case4: slt/sltu 有符号性（互为反例）----
    slt   x23, x21, x22        # (-8 < 3) 有符号 → 1
    addi  x4, x0, 1
    beq   x23, x4, A4a
    addi  x12, x0, 1           # FAIL: slt
A4a:
    sltu  x23, x21, x22        # (0xfffffff8 < 3) 无符号 → 0
    addi  x4, x0, 0
    beq   x23, x4, A4b
    addi  x12, x0, 1           # FAIL: sltu
A4b:
    slt   x23, x22, x21        # (3 < -8) → 0
    beq   x23, x4, A4c
    addi  x12, x0, 1           # FAIL: slt 反向
A4c:
    sltu  x23, x22, x21        # (3 < 0xfffffff8) → 1
    addi  x4, x0, 1
    beq   x23, x4, A4d
    addi  x12, x0, 1           # FAIL: sltu 反向
A4d:
    # ---- case5: I 型逻辑 xori/ori/andi ----
    xori  x23, x21, 0x0F       # fffffff8 ^ f = fffffff7
    addi  x4, x0, -9
    beq   x23, x4, A5a
    addi  x13, x0, 1           # FAIL: xori
A5a:
    ori   x23, x21, 0x07       # fffffff8 | 7 = ffffffff
    beq   x23, x6, A5b
    addi  x13, x0, 1           # FAIL: ori
A5b:
    andi  x23, x21, 0x0F       # fffffff8 & f = 8
    addi  x4, x0, 8
    beq   x23, x4, A5c
    addi  x13, x0, 1           # FAIL: andi
A5c:
    # ---- case6: I 型移位 slli/srli/srai ----
    slli  x23, x21, 4          # fffffff8 << 4 = ffffff80
    addi  x4, x0, -128
    beq   x23, x4, A6a
    addi  x14, x0, 1           # FAIL: slli
A6a:
    srli  x23, x21, 4          # 0x0fffffff
    lui   x4, 0x10000
    addi  x4, x4, -1
    beq   x23, x4, A6b
    addi  x14, x0, 1           # FAIL: srli
A6b:
    srai  x23, x21, 4          # ffffffff
    beq   x23, x6, A6c
    addi  x14, x0, 1           # FAIL: srai
A6c:
    # ---- case7: slti/sltiu（含立即数先符号扩展再无符号比较）----
    slti  x23, x21, 0          # (-8 < 0) → 1
    addi  x4, x0, 1
    beq   x23, x4, A7a
    addi  x15, x0, 1           # FAIL: slti
A7a:
    sltiu x23, x21, 1          # (0xfffffff8 < 1) → 0
    addi  x4, x0, 0
    beq   x23, x4, A7b
    addi  x15, x0, 1           # FAIL: sltiu
A7b:
    sltiu x23, x0, -1          # (0 < 0xffffffff) → 1
    addi  x4, x0, 1
    beq   x23, x4, A7c
    addi  x15, x0, 1           # FAIL: sltiu 立即数符号扩展
A7c:
    # ---- case8: 移位量取低 5 位（rs2=33 → 1）----
    addi  x22, x0, 33
    sll   x23, x21, x22        # fffffff8 << 1 = fffffff0
    addi  x4, x0, -16
    beq   x23, x4, A8a
    addi  x16, x0, 1           # FAIL: 移位量未取模 32
A8a:
    sra   x23, x21, x22        # fffffff8 >>> 1 = fffffffc
    addi  x4, x0, -4
    beq   x23, x4, A8b
    addi  x16, x0, 1           # FAIL: sra 移位量
A8b:
    # ---- case9: 恒等式与取负 ----
    xor   x23, x21, x21        # a^a = 0
    addi  x4, x0, 0
    beq   x23, x4, A9a
    addi  x17, x0, 1           # FAIL: x^x
A9a:
    sub   x23, x21, x21        # a-a = 0
    beq   x23, x4, A9b
    addi  x17, x0, 1           # FAIL: a-a
A9b:
    sub   x23, x0, x21         # 0-(-8) = 8（取负）
    addi  x4, x0, 8
    beq   x23, x4, A9c
    addi  x17, x0, 1           # FAIL: 取负
A9c:
    or    x23, x21, x21        # a|a = a
    beq   x23, x21, A9d
    addi  x17, x0, 1           # FAIL: a|a
A9d:
    and   x23, x21, x21        # a&a = a
    beq   x23, x21, A9e
    addi  x17, x0, 1           # FAIL: a&a
A9e:
    # ---- 收尾 marker + 自旋 ----
    addi  x20, x0, 10
Lhang:
    addi  x7, x0, 0
    beq   x0, x0, Lhang
    nop

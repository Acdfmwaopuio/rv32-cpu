# load.S — rv32-cpu 全 load 指令测试（lw/lb/lbu/lh/lhu）
# 数据段只有一个字 dat0 = 0x80017FFF（小端字节: FF 7F 01 80，半字: 7FFF / 8001）
# 一 个 字 覆 盖 全 部 边 界：
#   lb  +0 -> FFFFFFFF(FF符号)  +1 -> 0000007F  +2 -> 00000001  +3 -> FFFFFF80(80符号)
#   lbu +0 -> 000000FF          +3 -> 00000080(零扩展，与 lb+3 区分)
#   lh  +0 -> 00007FFF          +2 -> FFFF8001(8001符号)
#   lhu +2 -> 00008001          (与 lh+2 区分)
#   lw  +0 -> 80017FFF          (期望值用已验证的 addi/slli/or 独立构造)
# 约定：x8..x17 = case0..9 fail 标志；x20 = 10(marker)；x18/x19 = 构造期望值的辅助
    .option norvc
    .section .text.init, "ax"
    .globl _start
_start:
    # 期望值 0x80017FFF 独立构造进 x18
    addi  x18, x0, 1
    slli  x18, x18, 15      # 0x8000
    addi  x18, x18, 1       # 0x8001
    slli  x18, x18, 16      # 0x80010000
    addi  x19, x0, 1
    slli  x19, x19, 15      # 0x8000
    addi  x19, x19, -1      # 0x7FFF
    or    x18, x18, x19     # x18 = 0x80017FFF
    addi  x1, x0, %lo(dat0)

    # ---- case0: lw 0(x1) -> 0x80017FFF
    lw   x5, 0(x1)
    beq  x5, x18, L0ok
    addi x8, x0, 1          # FAIL
L0ok:
    # ---- case1: lb 0 -> 0xFFFFFFFF (0xFF 符号扩展)
    lb   x5, 0(x1)
    addi x6, x0, -1
    beq  x5, x6, L1ok
    addi x9, x0, 1          # FAIL
L1ok:
    # ---- case2: lb 1 -> 0x0000007F (正数不扩展)
    lb   x5, 1(x1)
    addi x6, x0, 0x7F
    beq  x5, x6, L2ok
    addi x10, x0, 1         # FAIL
L2ok:
    # ---- case3: lb 2 -> 0x00000001
    lb   x5, 2(x1)
    addi x6, x0, 1
    beq  x5, x6, L3ok
    addi x11, x0, 1         # FAIL
L3ok:
    # ---- case4: lb 3 -> 0xFFFFFF80 (0x80 符号扩展，最关键的边界)
    lb   x5, 3(x1)
    addi x6, x0, -128
    beq  x5, x6, L4ok
    addi x12, x0, 1         # FAIL
L4ok:
    # ---- case5: lbu 0 -> 0x000000FF (0xFF 零扩展，与 case1 区分)
    lbu  x5, 0(x1)
    addi x6, x0, 0xFF
    beq  x5, x6, L5ok
    addi x13, x0, 1         # FAIL
L5ok:
    # ---- case6: lbu 3 -> 0x00000080 (0x80 零扩展，与 case4 区分)
    lbu  x5, 3(x1)
    addi x6, x0, 128
    beq  x5, x6, L6ok
    addi x14, x0, 1         # FAIL
L6ok:
    # ---- case7: lh 0 -> 0x00007FFF
    lh   x5, 0(x1)
    addi x6, x0, 1
    slli x6, x6, 15
    addi x6, x6, -1         # 0x7FFF
    beq  x5, x6, L7ok
    addi x15, x0, 1         # FAIL
L7ok:
    # ---- case8: lh 2 -> 0xFFFF8001 (半字 0x8001 符号扩展)
    lh   x5, 2(x1)
    addi x6, x0, -1
    slli x6, x6, 16         # 0xFFFF0000
    addi x7, x0, 1
    slli x7, x7, 15         # 0x8000
    add  x6, x6, x7         # 0xFFFF8000
    addi x6, x6, 1          # 0xFFFF8001
    beq  x5, x6, L8ok
    addi x16, x0, 1         # FAIL
L8ok:
    # ---- case9: lhu 2 -> 0x00008001 (零扩展，与 case8 区分)
    lhu  x5, 2(x1)
    addi x6, x0, 1
    slli x6, x6, 15         # 0x8000
    addi x6, x6, 1          # 0x8001
    beq  x5, x6, L9ok
    addi x17, x0, 1         # FAIL
L9ok:
    # ---- 收尾 marker + 自旋
    addi x20, x0, 10
Lhang:
    addi x2, x0, 0
    beq  x0, x0, Lhang
    nop
    # ---- 数据段
dat0: .word 0x80017FFF

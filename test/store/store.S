# store.S — rv32-cpu store 指令测试（sw/sb/sh）
# 数据段预置目标字；每个用例 store 后 lw 回读比对。
# 约定：x8..x15 = case0..7 fail 标志；x20 = 8(marker)；x1=基址，x4/x7=期望构造，x5=存的数据，x6=回读值
    .option norvc
    .section .text.init, "ax"
    .globl _start
_start:
    # ---- case0: sw roundtrip（写后立即回读同一地址，兼测 store->load 顺序）
    addi x1, x0, %lo(dat_w)
    addi x5, x0, 0x123
    sw   x5, 0(x1)
    lw   x6, 0(x1)
    beq  x6, x5, L0ok
    addi x8, x0, 1          # FAIL
L0ok:
    # ---- case1: sw 非零偏移
    addi x1, x0, %lo(dat_w)
    addi x5, x0, 0x456
    sw   x5, 4(x1)
    lw   x6, 4(x1)
    beq  x6, x5, L1ok
    addi x9, x0, 1          # FAIL
L1ok:
    # ---- case2: sb lane0：0xFFFFFFFF 的 byte0 改成 0x12 -> 0xFFFFFF12
    addi x1, x0, %lo(dat_s0)
    addi x5, x0, 0x12
    sb   x5, 0(x1)
    lw   x6, 0(x1)
    addi x4, x0, -256       # 0xFFFFFF00
    addi x7, x0, 0x12
    or   x4, x4, x7         # 0xFFFFFF12
    beq  x6, x4, L2ok
    addi x10, x0, 1         # FAIL
L2ok:
    # ---- case3: sb lane3：byte3 改成 0x7F -> 0x7FFFFFFF
    addi x1, x0, %lo(dat_s3)
    addi x5, x0, 0x7F
    sb   x5, 3(x1)
    lw   x6, 0(x1)
    addi x4, x0, 0x7F
    slli x4, x4, 24         # 0x7F000000
    addi x7, x0, -1
    srli x7, x7, 8          # 0x00FFFFFF
    or   x4, x4, x7         # 0x7FFFFFFF
    beq  x6, x4, L3ok
    addi x11, x0, 1         # FAIL
L3ok:
    # ---- case4: sh lane0：低 16 位改成 0x0012 -> 0xFFFF0012
    addi x1, x0, %lo(dat_h0)
    addi x5, x0, 0x12
    sh   x5, 0(x1)
    lw   x6, 0(x1)
    addi x4, x0, -1
    slli x4, x4, 16         # 0xFFFF0000
    addi x7, x0, 0x12
    or   x4, x4, x7         # 0xFFFF0012
    beq  x6, x4, L4ok
    addi x12, x0, 1         # FAIL
L4ok:
    # ---- case5: sh lane1：高 16 位改成 0x0012 -> 0x0012FFFF
    addi x1, x0, %lo(dat_h1)
    addi x5, x0, 0x12
    sh   x5, 2(x1)
    lw   x6, 0(x1)
    addi x4, x0, 0x12
    slli x4, x4, 16         # 0x00120000
    addi x7, x0, -1
    slli x7, x7, 16
    srli x7, x7, 16         # 0x0000FFFF
    or   x4, x4, x7         # 0x0012FFFF
    beq  x6, x4, L5ok
    addi x13, x0, 1         # FAIL
L5ok:
    # ---- case6: 背靠背两条 sw（不同地址）后分别回读
    addi x1, x0, %lo(dat_bb)
    addi x5, x0, 1
    addi x6, x0, 2
    sw   x5, 0(x1)
    sw   x6, 4(x1)
    lw   x7, 0(x1)
    beq  x7, x5, L6a
    addi x14, x0, 1         # FAIL: 第一条
L6a:
    lw   x7, 4(x1)
    beq  x7, x6, L6ok
    addi x14, x0, 1         # FAIL: 第二条
L6ok:
    # ---- case7: sw x0（存零，验证 wdata 的 x0 通路）
    addi x1, x0, %lo(dat_z)
    sw   x0, 0(x1)
    lw   x6, 0(x1)
    addi x4, x0, 0
    beq  x6, x4, L7ok
    addi x15, x0, 1         # FAIL
L7ok:
    # ---- 收尾 marker + 自旋
    addi x20, x0, 8
Lhang:
    addi x2, x0, 0
    beq  x0, x0, Lhang
    nop
    # ---- 数据段（预置值）
dat_w:  .word 0x00000000    # case0 目标
        .word 0x00000000    # dat_w+4：case1 目标
dat_s0: .word 0xFFFFFFFF    # case2 目标
dat_s3: .word 0xFFFFFFFF    # case3 目标
dat_h0: .word 0xFFFFFFFF    # case4 目标
dat_h1: .word 0xFFFFFFFF    # case5 目标
dat_bb: .word 0x11111111    # case6 slot0
        .word 0x11111111    # case6 slot1
dat_z:  .word 0xFFFFFFFF    # case7 目标

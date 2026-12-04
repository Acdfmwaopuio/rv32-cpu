# mret.S — rv32-cpu mret 指令测试（pc←mepc + mstatus.MIE/MPIE 出栈）
# 约定：x8..x17 = case0..9 fail 标志；x20 = 9（收尾 marker）；x21 = 落点计数（期望 4）
#       x4/x6/x7 = 期望构造，x5 = 回读/旧值
# mstatus 相关位（RV32）：MIE=bit3，MPIE=bit7
    .option norvc
    .section .text.init, "ax"
    .globl _start
_start:
    # ---- case0: mret 基本跳转（pc ← mepc）----
    addi  x6, x0, %lo(t0_target)
    csrrw x0, 0x341, x6        # mepc = t0_target
    jal   x0, t0_far           # 跳过落点
t0_target:
    addi  x21, x21, 1          # 落到 ✓
    jal   x0, t0_check
t0_far:
    mret                       # 应回 t0_target
    addi  x8, x0, 1            # FAIL: mret 直落穿过去
    jal   x0, t0_check         # 防御
t0_check:
    addi  x4, x0, 1
    beq   x21, x4, L0ok
    addi  x8, x0, 1            # FAIL: 没落到
L0ok:
    # ---- case1: 旧 MPIE=0 出栈 → MIE←0、MPIE←1（顺带验证"只弹一次"闸门）----
    csrrw x0, 0x300, x0        # mstatus=0（MIE=0, MPIE=0）
    addi  x6, x0, %lo(L1land)
    csrrw x0, 0x341, x6
    mret
    addi  x9, x0, 1            # FAIL: 直落
L1land:
    csrrs x5, 0x300, x0        # 回读 mstatus
    srli  x6, x5, 3
    andi  x6, x6, 1            # MIE 应=0（旧 MPIE=0）
    beq   x6, x0, L1a
    addi  x9, x0, 1            # FAIL: MIE 应为 0（若交换被重复执行会变 1）
L1a:
    srli  x6, x5, 7
    andi  x6, x6, 1            # MPIE 应=1
    addi  x4, x0, 1
    beq   x6, x4, L1ok
    addi  x9, x0, 1            # FAIL: MPIE 应为 1
L1ok:
    # ---- case2: 旧 MPIE=1 出栈 → MIE←1（判别"MIE←旧MIE"写错源）----
    csrrw x0, 0x300, x0        # mstatus=0
    addi  x6, x0, 0x80
    csrrs x0, 0x300, x6        # MPIE=1
    addi  x6, x0, %lo(L2land)
    csrrw x0, 0x341, x6
    mret                       # MIE←MPIE(1), MPIE←1
    addi  x10, x0, 1           # FAIL: 直落
L2land:
    csrrs x5, 0x300, x0
    srli  x6, x5, 3
    andi  x6, x6, 1            # MIE 应=1
    addi  x4, x0, 1
    beq   x6, x4, L2a
    addi  x10, x0, 1           # FAIL: MIE 应为 1
L2a:
    srli  x6, x5, 7
    andi  x6, x6, 1
    beq   x6, x4, L2ok
    addi  x10, x0, 1           # FAIL: MPIE 应为 1
L2ok:
    # ---- case3: 链式 mret（落点 A 再设 mepc=B 再 mret）----
    addi  x6, x0, %lo(L3a)
    csrrw x0, 0x341, x6
    mret
    addi  x11, x0, 1           # FAIL: 直落
L3a:
    addi  x21, x21, 1          # 落点 A
    addi  x6, x0, %lo(L3b)
    csrrw x0, 0x341, x6
    mret
    addi  x11, x0, 1           # FAIL: 直落
L3b:
    addi  x21, x21, 1          # 落点 B
    addi  x4, x0, 3            # x21 累计=3（case0 一次 + 这里两次）
    beq   x21, x4, L3ok
    addi  x11, x0, 1           # FAIL: 落点计数不对
L3ok:
    # ---- case4: funct12=0x302 的 CSR 指令（medeleg 地址）不得触发 mret 行为 ----
    # （要求 12'h302 分支带 funct3==0 / is_mret 闸）
    csrrci x0, 0x300, 0x8      # MIE=0（zimm 是位掩码:bit3=MIE；MPIE=1 为 case2 遗留）
    csrrwi x1, 0x302, 0x1      # 走 CSR 路径访问 0x302：不得改 mstatus
    csrrs  x5, 0x300, x0
    srli  x6, x5, 3
    andi  x6, x6, 1            # MIE 应仍=0
    beq   x6, x0, L4ok
    addi  x12, x0, 1           # FAIL: 0x302 CSR 指令触发了 mret 位交换（缺闸）
L4ok:
    # ---- case5: ecall/ebreak=NOP 回归（funct12=0x000/0x001 不得误触 0x302 分支）----
    csrrw x0, 0x300, x0        # mstatus=0
    ecall
    ebreak
    addi  x5, x0, 7            # 走到这里 = pc 线性
    addi  x4, x0, 7
    beq   x5, x4, L5a
    addi  x13, x0, 1           # FAIL
L5a:
    csrrs x5, 0x300, x0        # mstatus 应仍=0
    beq   x5, x0, L5ok
    addi  x13, x0, 1           # FAIL: ecall/ebreak 改动了 mstatus
L5ok:
    # ---- case6: 与 jalr 交互（jalr 跳出 → mret 返回）----
    addi  x6, x0, %lo(L6far)
    csrrw x0, 0x341, x6
    addi  x7, x0, %lo(L6mid)
    jalr  x1, x7, 0            # 跳到 L6mid
L6mid:
    mret                       # → L6far
    addi  x14, x0, 1           # FAIL: 直落
L6far:
    addi  x21, x21, 1          # 落点（累计期望 4）
    addi  x4, x0, 4
    beq   x21, x4, L6ok
    addi  x14, x0, 1           # FAIL: 落点计数不对
L6ok:
    # ---- case7: 落点之后紧接着的分支逻辑仍正确 ----
    addi  x6, x0, %lo(L7land)
    csrrw x0, 0x341, x6
    mret
    addi  x15, x0, 1           # FAIL: 直落
L7land:
    addi  x5, x0, 1
    beq   x5, x0, L7bad        # 不应 taken
    bne   x5, x0, L7ok         # 应 taken
    addi  x15, x0, 1           # FAIL
L7bad:
    addi  x15, x0, 1           # FAIL
L7ok:
    # ---- case8: mret 不得碰 mtvec/mcause ----
    addi  x6, x0, 0x55
    csrrw x0, 0x305, x6        # mtvec=0x55
    addi  x6, x0, 0x66
    csrrw x0, 0x342, x6        # mcause=0x66
    addi  x6, x0, %lo(L8land)
    csrrw x0, 0x341, x6
    mret
    addi  x16, x0, 1           # FAIL: 直落
L8land:
    csrrw x5, 0x305, x0        # x5=旧 mtvec(0x55)
    csrrw x6, 0x342, x0        # x6=旧 mcause(0x66)
    addi  x4, x0, 0x55
    beq   x5, x4, L8a
    addi  x16, x0, 1           # FAIL: mret 破坏了 mtvec
L8a:
    addi  x4, x0, 0x66
    beq   x6, x4, L8ok
    addi  x16, x0, 1           # FAIL: mret 破坏了 mcause
L8ok:
    # ---- case9: 落点后 mepc 回读（mret 不得清掉 mepc）----
    addi  x6, x0, %lo(L9land)
    csrrw x0, 0x341, x6
    mret
    addi  x17, x0, 1           # FAIL: 直落
L9land:
    csrrw x5, 0x341, x0        # x5=旧 mepc=L9land，mepc←0
    beq   x5, x6, L9ok
    addi  x17, x0, 1           # FAIL: mepc 回读不对
L9ok:
    # ---- 收尾 marker + 自旋 ----
    addi  x20, x0, 9
Lhang:
    addi  x2, x0, 0
    beq   x0, x0, Lhang
    nop

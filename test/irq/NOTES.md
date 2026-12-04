# irq 测试笔记

驱动 `irq` 端口的端到端中断测试（mret/NOTES.md"与中断路线图的衔接"预期的
trap 进入半边，本文即其落地）：门控 `irq && mie[3] && mstatus[3]` → intr 态
CSR 硬件写（mepc/mcause/mstatus 压栈）→ mtvec 跳转 → handler → mret 弹栈返回。
tb 打两次中断，12 项断言全过；mstatus 全程轨迹 `0x8→0x80→0x88→0x80→0x88`。

## 用例的判别性设计

- **单条自旋 `jal x0, .`**：mepc 期望值唯一（== 自旋地址 0x18）。
  若用多条指令的环，trap 落在环内哪拍不可预知，mepc 断言只能放宽成集合。
- **打两次中断**：第二次从弹栈终态 0x88（MIE=1/MPIE=1）再压栈，覆盖
  "使能恢复后可重入"和压栈的幂等性。
- **handler 内 csrr 快照（x16..x18）与 tb 层次化快照互为独立路径**：
  程序读回和 tb 直读 `dut.csr_mstatus` 应一致，两边对得上才算闭环。
- **irq 撤除时机**：x19 递增即撤（mret 前留 4 条指令余量）——若留到
  mret 之后，会立刻二次 trap，混入嵌套因素，本案测的是干净的单层进出。

## 传言"trap 进入 mstatus 拼接有错"——实测无错

传言指向 cpu.v trap 进入分支（stat_intr）的：

```verilog
csr_mstatus <= {csr_mstatus[31:8], csr_mstatus[3], csr_mstatus[6:4],
                1'b0, csr_mstatus[2:0]};
```

逐位推导：宽度 24+1+3+1+3=32 不缺不溢；bit7←旧[3]（**MPIE←MIE**）、
bit3←1'b0（**MIE←0**）——正是规范语义，与 mret/NOTES.md 记录的设计意图
逐字一致。动态仿真再证：0x8 压栈得 0x80、0x88 压栈也得 0x80，
handler 读回与 tb 快照双双吻合。**该行没有错。**

误传的可能来源：拼接里旧 bit7（MPIE）"消失"了——但 trap 进入本就该
覆盖 MPIE（MPIE←MIE），旧值不需要保留；直觉上"少搬一个位"不等于错。

## tb 侧踩的坑：CSR 块对 stat_intr 晚一拍

CSR always 块采样 `status`（注释"to reduce comb path len"的寄存器化设计）：
status 在 E0 沿 wb→intr，trap 写在 **E1 沿**才落地。tb 快照若在"看见 intr"
的那沿读，拿到的是 push 前旧值——首轮 2 个 FAIL（快照 0x08/0x88）全是
此采样错拍，而硬件侧 handler 读回 0x80 一直是对的，两条独立路径一对照
即定位。快照再寄存一拍（`was_wb`→`push_landed`）后全绿。

教训：层次化采样前先对齐"哪个沿落地"；单一路径的读数不能给硬件定罪。

## 已确认的语义点

- 压栈：MPIE←MIE、MIE←0；从 0x8 或 0x88 出发结果同为 0x80。
- mepc：被打断指令在 wb 完成后、pc 已指向下一执行点（自旋 jal 的目标）
  才锁存 → handler 读回即精确恢复点。
- mcause = `{1'b1, 31'd11}`（bit31=中断标志，码 11=机器外部中断）。
- mret 弹栈：MIE←MPIE、MPIE←1（0x80→0x88），与 mret 测试语义咬合。
- mtvec 跳转走 `{csr_mtvec[31:2], 2'b00}`，handler 需 4 字节对齐。

## 已知边角（本测试未覆盖，记录在案）

`irq_pending` 在 mret 的 wb 拍取的是弹栈**前**的 MIE：mret 刚开中断时
trap 晚一拍才进——mepc 处那条指令会先执行，mepc 记 +4。严格规范要求
该指令不提交。本测试的自旋环结构下不可区分，留待后续判别用例
（可构造"mret 落点执行即有副作用"的程序来暴露）。

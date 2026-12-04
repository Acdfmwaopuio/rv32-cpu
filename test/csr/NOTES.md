# csr 测试笔记

Zicsr 指令测试（csrrw/csrrs/csrrc/csrrwi/csrrsi/csrrci），10 个用例，
外加 ecall/ebreak 当前语义（NOP）的回归。目标 CSR：0x300(mstatus 简化)、
0x305(mtvec)、0x341(mepc)、0x342(mcause)。

## 揪出的问题：CSR 没有上电初始化 → X 传播致死

症状：case0 的 `csrrw x5, 0x305, x6` —— **写路径正常**（回读 x6 = 0x123 ✓），
但 rd 捕获旧值读到 **X**，紧接着 `beq x5, x0` 比较为 X →
`pc <= eq ? ... : ...` 整体变 X → CPU 暴毙。

原因：regf 当初加了 `initial` 清零，**CSR 文件没有**——iverilog 里
从未写过的 reg 首读就是 X。和 regf 那次 X 传播同族。

修复（照 regf 的样子）：

```verilog
initial begin
   csr_mtvec = 0; csr_mepc = 0; csr_mcause = 0; csr_mstatus = 0;
end
```

注意这不是可选项：任何"读 CSR 再分支"的代码都会踩到。将来上 FPGA 时
initial 块通常能综合；上 ASIC 则要换复位。

## 修 bug 时已确认的语义点

- **no-write 语义**：csrrs/csrrc 在源为 0 时不写 CSR——寄存器形式看
  `rs1 == x0`（rf_rd1 被 x0 守卫读成 0），立即数形式看 **zimm == 0**。
  两 forms 的判断源不同，不能统一用 rf_rd1（那是 regf[zimm] 的内容，
  和 zimm 无关——本测试 case6 曾据此暴露此 bug，见 git 历史）。
- 实现采用"写回旧值"代替"完全不写"：对这 4 个无副作用的 CSR 等价；
  将来加有读副作用的 CSR（如读清寄存器）时必须改成真门控。
- **寄存器化 csr_rdata 读**（posedge 块内 `csr_rdata <=`）在本流水验证可用：
  读值在 wb 消费，ex 末沿采到的已是本条指令地址对应的旧值，
  写在 wb 末沿落地——读旧写新的原子语义成立。
- ecall/ebreak（funct3=0）当前实现为 NOP（不写 CSR、pc+4），
  case9 是该语义的回归锚点；实现真 trap 时此用例需要重写。

## 工具链注意

`-march=rv32i` 已不够：新 binutils 把 CSR 指令拆进 **zicsr** 子扩展，
必须写 `-march=rv32i_zicsr`（tb 头部命令已带）。

## 覆盖说明
- csr_addr 只测了 4 个已实现的地址；非法地址读 0、写忽略（default 分支）。
- mret/ecall 的真 trap 语义未测——那是中断阶段的事（见路线图）。

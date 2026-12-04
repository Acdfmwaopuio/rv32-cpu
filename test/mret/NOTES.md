# mret 测试笔记

mret（0x30200073）测试，10 用例：pc←mepc 基本跳转、mstatus.MIE/MPIE 出栈
（两个方向）、链式 mret、与 jalr 交互、ecall/ebreak NOP 回归、mtvec/mcause
不受碰、mepc 回读。落点计数 x21=4 贯穿全程防"直落"。

mret 语义（M-only 简化）：
1. pc ← mepc（核心，pc 块 `is_mret: pc <= csr_mepc`）；
2. mstatus.MIE(bit3) ← MPIE(bit7)，MPIE ← 1（弹出中断使能栈）；
3. MPP ← 最低特权级——M-only 机器可无视，本实现未做。

## 设计注意点 1：0x302 分支必须带 funct3 闸（medeleg 同址）

case4 专测：`csrrwi x1, 0x302, 1` 走的是 **CSR 指令路径**（funct3=5），
但 funct12 同样是 0x302——那是 **medeleg 的地址**。CSR 文件按
`case(csr_addr)`（= funct12）分支，若 12'h302 分支只写
`if(status == stat_wb)`，任何访问 0x302 的 CSR 指令都会在 wb 拍误触发
mret 位交换。闸（is_mret 译码里已含 funct3==0）：

```verilog
12'h302: if(status == stat_wb && is_mret)
           csr_mstatus <= {csr_mstatus[31:8], 1'b1, csr_mstatus[6:4],
                           csr_mstatus[7], csr_mstatus[2:0]};
```

## 设计注意点 2：位交换不幂等 → status 闸不是装饰

交换做两遍结果就错：旧 MPIE=0 时正确终态 MIE=0，执行两次后 MIE←1。
而 ir 在 ex/ma/wb 三拍都保持本指令，csr_addr 恒为 0x302——没有
`status == stat_wb` 闸的话，交换会在 3 个连续时钟沿重复执行。
case1 的断言（MIE 应=0）专门覆盖此坑。

## 测试侧踩的坑：zimm 是位掩码，不是位序号

case4 初版写 `csrrci x0, 0x300, 0x1`，注释标"MIE=0"——错。csrrsi/csrrci
的 zimm 是**掩码**：清 MIE(bit3) 要写 0x8。更隐蔽的是这个错让测试废了
两轮都没察觉：摆位失效后现场是 MIE=1/MPIE=1（0x88），缺闸的交换产生的
也是 0x88（MIE←MPIE(1)），**两组值完全重合**——case4 两轮都 FAIL，
但第二轮的 FAIL 已与被测代码无关（还冤枉过一次正确的闸）。
教训：判别性用例搭好后，先自问一句"有 bug 时读数真的会变吗"。

## 已确认的语义点

- mret 直接读 `csr_mepc`（不打拍）。若误用寄存器化的 csr_rdata 会拿到
  陈旧值——case0 的跳转落点可判别。
- 出栈判别：case2 在旧 MPIE=1/旧 MIE=0 下断言 MIE←1，能抓出
  "MIE←旧MIE" 写错源的实现。
- mret 不写 regf（rf_we 不含）、不进 stat_ma、不碰 mtvec/mcause（case8）。
- 链式 mret 收敛到 MIE=1/MPIE=1：每次弹栈把 MPIE 弹进 MIE 再回填 1。
  报告末尾 mstatus=0x88 是正确终态，不是 bug。
- ecall/ebreak（funct12=0x000/0x001）不得误触 0x302 分支（case5 回归锚）。

## 与中断路线图的衔接

mret 是 trap 的"返回"半边。trap 进入（阶段 3）在同一 CSR always 块做
镜像写：mepc←pc+4、mcause←{1'b1,31'd11}（bit31=中断标志）、
MPIE←MIE、MIE←0，pc 块最高优先级分支 pc←mtvec。注意 trap 写必须提到
`case(csr_addr)` 外做优先——trap 发生拍 csr_addr 是被打断指令的
funct12，可能是任何值。cpu.v 端口已预留 `input irq`（本 tb 未驱动）。

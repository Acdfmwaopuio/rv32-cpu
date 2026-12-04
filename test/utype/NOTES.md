# utype 测试笔记

LUI/AUIPC 指令测试。9 个用例：lui 基本值/高位/全一、rd=x0 投毒、
auipc 零/正/负偏移、lui 写后读、auipc+addi 组合（la 风格）。
**CPU 实现一次通过（修复测试自身后 9/9），本次没有发现 CPU bug，
但挖出了一个重要的工具链坑。**

## 工具链坑：linker relaxation 改写指令（重要！）

现象：case8 `addi x5, x5, %lo(L8d)` 汇编出来却是
`0cc00293` = `addi x5, x0, 204` —— **rs1 被链接器从 x5 改写成 x0**！

原因：gcc 默认开启 linker relaxation。`%lo(sym)` 生成 R_RISCV_LO12_I 重定位，
ld 解析时认为该指令可以"绝对化"，直接把 rs1 换成了 x0。
当时的表现极具迷惑性：探针显示 auipc 写回完全正确（x5 <= 0xB0），
下一条 addi 却读到了 0——一度怀疑 CPU 读口时序，其实是二进制本身就不对。

修复：构建必须加
- `-mno-relax`（汇编阶段，不产生 R_RISCV_RELAX）
- `-Wl,--no-relax`（链接阶段兜底）

注意 `-mno-relax` 是编译/汇编选项，**不能**塞进 `-Wl,` 里
（ld 会把它当成 emulation 名报错）；链接器的开关是 `--no-relax`。

## 防范

- 本目录 tb 头部的构建命令已带 -mno-relax/--no-relax，照抄即可。
- btype/jal 的构建命令也已补上。它们之前没踩雷纯属侥幸：
  `%lo` 都用在 rs1=x0 的 addi 上，改写前后恰好等价。
- 以后凡是汇编里出现 `%lo/%hi/%pcrel` 类重定位，先 objdump 核对
  编码再信仿真结果。

## 测试设计原则：期望值必须独立构造

验证 `lui x5,0x123` 不能再 `lui x6,0x123` 去比——那是自证循环，
lui 坏了两个一起坏，永远绿。本测试的期望值全部用**已验证过的指令**
（addi/slli/add）搭出来：

- `0x00123000` ← `addi x6,0x123; slli x6,x6,12`
- `0x80000000` ← `addi x6,1; slli x6,x6,31`
- `0xFFFFF000` ← `addi x6,-1; slli x6,x6,12`
- auipc 的期望地址 ← `addi x6,x0,%lo(标签)`（链接基址 0，小地址 %lo 即绝对值）
  再配 addi/slli/add 加上偏移。

## 覆盖说明
- auipc 只测了 ±0x1000 和 0；imm 高位组合靠 case1/2 的 lui 覆盖，
  auipc 本身的大偏移（±MB）放不进小程序，待 load/store 就位后补。

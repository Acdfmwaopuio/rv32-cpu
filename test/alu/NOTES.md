# alu 测试笔记（R-type + I-type 运算指令）

覆盖 R 型 add/sub/xor/or/and/sll/srl/sra/slt/sltu 与
I 型 addi/xori/ori/andi/slli/srli/srai/slti/sltiu，10 个用例。
前身是 addi 冒烟测试（5 条手编码 ADDI），扩成全运算覆盖后更名 `alu`
（R/I 型运算指令即 ALU 指令；原 x0 投毒、符号扩展用例保留为 case0）。

## 用例的判别性设计

- **srl / sra 互为反例**（case3/case6）：操作数取负数（0xfffffff8），
  逻辑右移给 0x1fffffff、算术右移给 0xffffffff——两者期望值不同，
  实现里移位器符号扩展写错必然爆一个。
- **slt / sltu 互为反例**（case4/case7）：同一对操作数 (-8, 3)，
  有符号比给 1、无符号比给 0；反向再各测一次。
  sltiu 另测 `sltiu x?, x0, -1`：立即数先**符号扩展**成 0xffffffff
  再按**无符号**比较 → 1——imm 处理与比较类型两处 bug 的交叉判别。
- **移位量取低 5 位**（case8）：寄存器移位量放 33（0x21），有效移位 1。
- **回卷**（case1）：0x7fffffff+1、0x80000000-1、跨符号界的 sub 借位。
- **恒等式**（case9）：a^a=0、a-a=0、a|a=a、a&a=a、0-a 取负——
  运算源头接错（比如 rf_rd1/rf_rd2 接反）时这些式子多数不炸，
  需要与 case2-4 的非对称用例合起来看。

## 常量构造注意

0x7fffffff、0x1fffffff 这类期望值用 `lui + addi -1` 构造（lui 只能
给 12 位对齐的值，addi 立即数是有符号 12 位，两步组合覆盖任意 32 位
常数——本测试 case1/case3/case6 都用了这个手法）。

## 结果

首次运行 10/10 通过，未发现新 bug（此前各指令已在 jump/utype 等测试的
搭建过程中被间接压过）。寄存器现场：x1=6、x2=ffffffff、x3=7、
x21=fffffff8、x22=21、x23=8 为预期终态。

# jump 测试笔记

JAL/JALR 指令测试。8 个用例：前跳/后跳/长跳（+408B）、链接值回写、
jalr 基址与非零 I 型偏移、call/ret 集成。

## 本测试揪出的 CPU bug（均已修复）

### 1. rf_we 不含 is_jal/is_jalr（cpu.v:93）
`rf_wd = pc + 4` 算了，但写使能没放行 → 链接寄存器永远写不进去。
证据：case1 `jal x5` 后 x5 = 0（应为 12 = 返回地址）。
修复：`rf_we` 补上 `is_jal || is_jalr`。

### 2. is_jalr 加了 J 型立即数（cpu.v:165）
JALR 是 I 型立即数。`jalr x0,0(x1)` 的编码按 j 型解码时，`ir[19:12]`
落在 rs1/funct3 字段上（rs1=1 → bit15=1），解出 +0x8000：
pc = 76 + 0x8000 = 0x804C，程序飞出（tb 的 +end 检查正好抓到 final pc）。
修复：`is_jalr: pc <= rf_rd1 + itype_imm`（imm mux 里 jalr 本来就配的 itype_imm）。

### 没踩到但迟早要补的
- **JALR 目标要清 bit0**（spec: `(rs1+imm) & ~1`）。现在没掩码，
  无 C 扩展 + 字对齐取指时看不出问题；等存储器支持字节寻址后必须补测。

## 测试设计技巧

- **call/ret 集成用例**（case6）用"预判 fail、成功返回清 0"模式：
  先 `addi x14,x0,1`，返回成功才 `addi x14,x0,0`。链接写不回时 jalr 会跳进
  死循环（x1=0 → pc=0 重头跑），tb 超时后 x14 仍 = 1，归因不丢。
- case3 `jalr x0,0(x1)` 偏移为 0，j型/itype 解码恰好都是 0——**碰巧通过**，
  真正暴露 bug 的是 case4 的非零偏移。设计用例时刻意放了一个非零偏移。
- 链接值校验用 `addi xN, x0, %lo(标签)` 物化期望地址（链接基址 0、小地址）。
  注意 gas 的 `li` 不吃符号，必须走 %lo 重定位——并且要配 -mno-relax（见 ../utype/NOTES.md）。

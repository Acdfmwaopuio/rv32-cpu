# store 测试笔记

store 指令测试（sw/sb/sh），8 个用例：roundtrip、非零偏移、两条字节道、
两条半字道、背靠背双 store、`sw x0`。数据段各目标字预置 `0xFFFFFFFF`
（毒药值——任何多写/错写的字节都会立刻显形）。

## 揪出的两个 CPU bug（均已修复）

### 1. req_wdata 缺通道对齐
`req_wdata = rf_rd2` 把数据放在 `[7:0]`，但内存写是**按道取 wdata 的对
应字节**：sb lane3 取 `wdata[31:24]`，sh lane1 取 `wdata[31:16]`。
`sb x5,3(x1)` 时 trace 显示 `bt_en=1000, wdata=0000007f` —— 道选对了，
数据却在错误的道上，lane3 写进去的是 `wdata[31:24] = 0x00`。

修复：数据按地址移到对应道（左操作数先补满 32 位，原因见下）：

```verilog
wire [31:0] store_byte     = {24'b0, rf_rd2[7:0]}  << {alu_res[1:0], 3'b000};
wire [15:0] store_halfword = ...同族...;
// 或等价写法：字节复制到四条道 {b,b,b,b} / {h,h}，让 bt_en 去屏蔽——无移位，同样安全
req_wdata = is_sb ? store_byte : is_sh ? store_halfword : rf_rd2;
```

### 2. 移位结果被声明宽度截断（load 陷阱的"事后"变体）
修 bug 1 时第一版写的是 `wire [7:0] store_byte = {...32位...} << 24;`
——移位本身（32 位）是对的，**但赋给 8 位 wire 时把结果砍回 `[7:0]`**：
`0x7F000000` → `0x00`。症状：bt_en 完全正确、wdata 却恒为 0。

只把声明宽度改成 `[31:0]`，8/8 立即全过（A/B 验证过）。

### 一开始就做对的：bt_en 的 is_ma_stat 门控
`req_bt_en` 用 `is_ma_stat && is_store` 门控，躲开了取指抢占 bug 的
**写侧变体**：store 的下一条指令处于 if 周期时 ir 仍是 store，若 bt_en
只按译码给，`valid/ack/bt_en` 三者同时成立，tb 会把 wdata 写进指令流。
（load 那次是"取指地址被抢"，这次是"指令流被写坏"——同一族时序问题。）

## 位宽陷阱家族（本 CPU 项目至今踩过的三连）

| 位置 | 形式 | 后果 |
|---|---|---|
| load | `(alu_res[1:0] << 3)` 当移位量 | 移位量自定宽截成 2 位，恒 0 |
| store | 移位结果赋给 `[7:0]/[15:0]` wire | 移位后高位被砍 |
| store | `4'b0011 << alu_res[1]`（sh 道掩码） | 步进应为 2：`<< {alu_res[1], 1'b0}` |

共同根源：**Verilog 表达式位宽由操作数决定，不由"想要的值"决定**。
写完移位/拼接表达式，先 objdump/仿真看一眼中间值再往下走。

## 设计说明
- sb/sh 的期望值用"预置 0xFFFFFFFF + 只改一个字节/半字"的差分形式，
  构造代码短（-256、-1 之类的 addi 直接可表达），且任何多余写入立刻显形。
- case6 背靠背双 store 验证写写读顺序；case7 `sw x0` 验证 wdata 的
  x0 通路（rf_rd2 的 rs2==0 守卫）。
- tb 内存写逻辑：选通 `valid && ack && bt_en!=0`，字节道合并时用临时
  reg（避免直接对 memory 元素做位选的兼容性问题），最后整体 NBA 写回。

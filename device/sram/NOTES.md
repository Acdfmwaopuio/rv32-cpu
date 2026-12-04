# sram 设备笔记

`device/sram/` 两个文件，RTL 内零注释，说明全在这里：

- `sram_core.v` — **sram_core**：可综合存储本体
- `sram.v` — **sram**：req_* 总线封装（tb 实例化的就是它，不直接碰 core）

编译时两个文件都要带上：

```
iverilog -g2012 -o xxx.vvp xxx-tb.v ../../cpu.v \
         ../../device/sram/sram_core.v ../../device/sram/sram.v
```

## sram_core（可综合）

- 单时钟，同步写 / 同步读，字节写使能 `wren[3:0]`
- 写：`cs` 沿采样，按字节通道落地（`mem[addr][7:0] <= wdata[7:0]`）——
  可映射 BRAM 的字节写
- 读：同步读，本沿登记地址、下拍出数——BRAM 寄存输出风格；
  写读同址时读出的是改前旧值
- 参数 `AW` = 字地址位宽，默认 14 → 16K 字 × 32b = 64KB
- RTL 不做内容初始化：仿真由 tb 层次化写入（nop 填充 + `$readmemh` 到
  `u_sram.core.mem`，且两步必须在 tb 的**同一个 initial 块**里——跨模块
  initial 执行顺序不定，先填充后加载才不会被覆盖）；上 FPGA 需要预置内容
  时在 core 里加 `initial $readmemh` 分支（综合器支持）

## sram（总线封装）

- 时序契约：`req_valid` 第一拍登记地址，**第二拍 ack 与 rdata 同时有效**。
  CPU 在 ack 拍采样 req_rdata（取指 `ir_we`、load 的 `req_rdata_lat`），
  恰好对齐——从 CPU 视角与早期组合读 tb 逐拍等价，所有既有测试不改预期
- 写：`bt_en[3:0]` 直接透传为字节写使能（CPU 已把 wdata 移位到对应 lane，
  `bt_en=0000` 即读/非写），封装层不做任何数据加工
- 地址：字索引 `req_addr[AW+1:2]`，高位忽略；16K 字覆盖测试全部地址空间

## 踩过的点

- CPU 在 ack 拍采数据，读**不能**做成"ack 后再出一拍数据"——
  ack 与 rdata 必须同拍，这是本封装最重要的不变量
- iverilog -g2012 支持 `mem[addr][7:0] <= d[7:0]`（存储字部分选择写），
  字节使能核直接这么写即可；不要拆 4 个字节 bank——那会让 `$readmemh`
  没法按 32 位字加载
- 同步读取代早期组合读模型时，全部 9 个测试逐字节通过、无需改预期，
  依赖的正是上面"第二拍 ack+rdata 同拍"的对齐

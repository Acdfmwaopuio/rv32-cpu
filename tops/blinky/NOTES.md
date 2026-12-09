# tops/blinky 笔记

blinky 板级目录的完整背景知识。代码文件里只留最短指引，细节都在这里。

## 文件

| 文件 | 作用 |
|---|---|
| `soc.v` | 顶层 `rv32_soc`：CPU + SRAM + 1 路 gpio_ctrl |
| `main.S` | 烧进 SRAM 的 blinky 程序（构建产物 hex 由手工生成，步骤见下） |
| `main-fast.S` | **行级仿真专用**快速版：逻辑与 main.S 一致，仅延时 200 次（~2000 拍/翻转）。⚠ 上板必须换回 main.S |
| `syn.ys` | yosys 综合脚本（synth_gowin，写 `build/blinky-syn.json`） |
| `rv32.cst` | Tang Nano 20K 引脚约束 |

## 器件与工具链

- 板卡：Tang Nano 20K，`DEVICE = GW2AR-LV18QN88C8/I7`
- 流程：`yosys(synth_gowin)` → `nextpnr-himbaechel` → `gowin_pack`
- `gowin_pack -d` 要的是 **chipdb 家族名 `GW2A-18C`**，不是完整型号
  （传完整型号会被 apicula 正则化简成非 C 版 chipdb，打包 `KeyError: 'IOBB'`，
  myrisc-32-2bus/Makefile 2026-10-17 踩过）
- Makefile 三个配方用 `bash -o pipefail -c '… |tee log'`：make 默认 sh(dash)
  没有 pipefail，否则工具失败被 tee 的退出码 0 掩盖，拿着旧 json 继续走

## 引脚（rv32.cst）

| 信号 | 引脚 | 说明 |
|---|---|---|
| `clk` | 4 | 板上 27MHz 时钟 |
| `ex_rst` | 87 | 按键，高有效，`PULL_MODE=UP` |
| `P0[0]` | 79 | 板载 WS2812 DIN |
| `P0[1..7]` | 86/49/55/48/51/54/56 | 排针/外设（引出顺序见 pico.cst） |
| `P1[0..5]` | 83/82/84/81/85/80 | 板载 TF 卡槽 J7（同 dbg.cst 的 gpio1），83=SDIO_CLK |
| `P1[6..7]` | 30/31 | 排针 |
| `leds[0..5]` | 15..20 | 板载 LED，**低电平点亮** |

- 引脚全部沿用 myrisc-32-2bus 已实测的 cst（pico.cst / dbg.cst）。
- GPIO 引脚 `PULL_MODE=NONE` 是**刻意**的：内部上拉会让挂着外部器件的引脚在
  对方未上电时被倒灌到中间电平（表现为 GPIO 失效）。例外：83(SDIO_CLK)
  板上只有 22R 串阻没有上拉，准双向口"写 1=释放"要见高必须内部上拉。
- 教训：QFN88 上不是所有脚号都是 IO 焊盘（57/58 会被 nextpnr 报
  "Pin not found"）——选脚要用板卡 cst 里出现过的。
- `P1` 目前是 soc.v 里 `assign P1 = 8'b0` 的 0 占位（会综合出 IOBUF，必须约束）；
  哪天接第二个 gpio_ctrl 时按外设改 PULL_MODE。

## LED 极性与现象

- `assign leds = P0[5:0]` 直通，板上 LED **低电平点亮**：odr 位=0 亮、=1 灭。
- 复位期间 odr=0 → 6 灯全亮是**正常上电现象**，不是故障。
- 程序写 0x55/0xAA 交替 → LED 0/2/4 亮 ↔ 1/3/5 亮。想要"写 1=亮"改
  `assign leds = ~P0[5:0];`。

## 延时必须够长（踩过：3000 次循环 = 看不见）

- 27MHz 下人眼闪烁融合 ~60-100Hz。
- delay 3000 次循环 ≈ 30000 拍 ≈ 1.1ms → LED 以 ~450Hz 翻转 →
  每颗灯 50% 占空 → **肉眼看是 6 灯恒亮"没变化"**（仿真里却 PASS，
  因为仿真时间单位是拍，看不见这个问题）。
- 正确值：2.1M 次循环 ≈ 21M 拍 ≈ 0.78s @27MHz
  （每迭代 = addi+bnez 两条指令 × 5 拍/指令，MOSI 直通后的节拍；
  参考工程 gpio_blink.s 同款）。

## soc.v 总线协议要点

- 复位：`rst = ex_rst || por > 0`，por 是 one-shot 计数（`if(por != 0)` 递减），
  **不能**写成自由回绕的 `por = por - 1`——那样每 8 拍有 7 拍在复位，
  sram 的 `ack_r <= rst ? 0 : req_valid` 永远出不了 ack，CPU 卡死在取指。
- mosi：**CPU 输出直通器件，不再打拍**（2026-12-09 改：删掉原 mosi 寄存级，
  应答少一拍；代价是 req_addr 从 CPU 组合直达器件片选/BRAM 地址，
  这条路径变长，Fmax 要重测，见文末 2026-12-09 排障记录）。
- miso：按 mosi 地址选通道锁存响应；**ack 必须单拍清除**——
  `if({req_valid, req_ack} == 2'b01) req_ack <= 0;`
  （请求撤掉而 ack 还挂着 → 立刻作废）。否则器件电平型 ack 会被反复锁存，
  CPU 下一次进 stat_if 把**上一笔事务的旧响应当指令吃掉**（幽灵指令）。
- 地址映射：SRAM `[0, 16384)`；GPIO 窗口 `[16384, 16386)`——ODR=16384（偶）、
  IDR=16385（奇）（gpio_ctrl 只收 `req_addr[0]`：偶=ODR、奇=IDR）。
  **程序的 ODR 地址必须落进这个窗口**，否则无任何器件应答、CPU 卡死
  stat_ma（见文末 2026-12-09 排障记录）。
  ⚠ SRAM 只覆盖了 16KB（`< sram_capacity`），sram_core 用 `req_addr[15:2]`
  选字实际有 64KB——要全开用 `< sram_capacity*4` 并相应挪 GPIO 基址。
- ⚠ **不能写 `sram_mem.WORDS` 这种层次参数引用**：Verilog-2005 不支持，
  yosys 把它当**无驱动隐式 wire**（仅 Warning）→ 译码恒 0 → 综合结果全空。
  参数用顶层 `localparam` + `#(.WORDS())` 往下传。

## sram 的 INIT_HEX

- `sram`/`sram_core` 有 `parameter INIT_HEX = ""`：非空则上电
  `$readmemh(INIT_HEX, mem)`，每个实例可单独指定；空串=不烧（tb 层次注入不受影响）。
- soc.v 固定 `INIT_HEX("build/blinky.hex")`——hex 路径相对**综合/vvp 时的 cwd**，
  所以构建必须发生在仓库根目录，产物路径不能换。

## 程序构建完整步骤（main.S → hex，改过程序后重跑）

前置：`riscv64-unknown-elf` 工具链在 PATH；`build/` 是生成产物（.gitignore），
clone 后第一步先 `mkdir -p build`。

```bash
cd ~/srcs/rv32-cpu        # 仓库根目录！所有产物路径都是相对 cwd 的
mkdir -p build

# 1) 编译：main.S → ELF
riscv64-unknown-elf-gcc -march=rv32i_zicsr -mabi=ilp32 -mno-relax -msmall-data-limit=0 \
  -O0 -ffreestanding -fno-builtin -nostdlib -nostartfiles -static \
  -Wl,-Ttext=0x0,-e,_start,--build-id=none,--no-relax \
  -o build/blinky.elf tops/blinky/main.S

# 2) 转换：ELF → verilog hex（小端 4 字节/词）
riscv64-unknown-elf-objcopy -O verilog --verilog-data-width 4 \
  build/blinky.elf build/blinky.hex
```

- flags 里不能省的：`-mno-relax`/`--no-relax`（链接器松弛坑，
  test/utype/NOTES.md）、`-Ttext=0x0`（复位向量在 0）、`-e,_start`；
  `-march=rv32i_zicsr` 与 Makefile 的 RISCV_FLAGS 保持一致（blinky 没用 CSR，
  用 `rv32i` 也行）。
- ODR 地址要和译码对齐（**当前 0x4000**，即 main.S 里 `li a0` 的值）；
  改译码窗口必须同步改程序、重跑上面两步再重新综合。
- objcopy 出的 hex 不补 nop：tb 自行预填 0x13，INIT_HEX 综合时未填的词
  按 0 处理，都无害。
- （可选）上板前先跑行级仿真确认 P0 能 0x55/0xAA 交替，做法见文末
  2026-12-09 排障记录。
- **行级仿真用快速版省时间（`main-fast.S` 只供仿真）**：把命令里的
  `tops/blinky/main.S` 换成 `tops/blinky/main-fast.S`——逻辑与 main.S 完全
  一致，仅延时 2100000→200：~2000 拍/翻转 @27MHz ≈ 13kHz，远超人眼融合
  频率，几秒仿真就能看多次 0x55/0xAA 交替；产物仍落 `build/blinky.hex`
  供 INIT_HEX 读。⚠ **上板禁止用 fast 版**——13kHz 翻转肉眼就是 6 灯恒亮
  （"延时必须够长"一节的坑），仿完上板前**必须**用 main.S 重编重转。

## 构建与烧写

hex 就绪后（上节），综合 → 布线 → 打包 → 烧写：

```bash
make synth && make pnr && make pack      # 产物: build/blinky-syn.json / -pnr.json / .fs
openFPGALoader -b tangnano20k build/blinky.fs
```

-布线参考 myrisc-32-2bus/Makefile 板级构建段（pnr_freq=30 是保障值，
实测本设计 ~71MHz）。

## 板级排障记录（2026-12-06）

1. 全亮不变 → 先查比特流新鲜度（fs 是否比 soc.v/hex 旧），再查延时长度（见上），
   最后查 87 脚极性（按住按键看灯变不变）。
2. 曾烧过 RAM 为空的比特流：INIT_HEX 接线晚于最后一次综合 → 板上 CPU 卡取指。

## 行级仿真验证（2026-12-09）：ODR 地址错位卡死与修复

soc.v 两处改动（MOSI 寄存级删除、GPIO 窗口改成 `[sram_capacity, sram_capacity+2)`）
之后，在 /tmp 用 iverilog 对 `rv32_soc` 行级仿真（tb 监测 P0/leds，层次引用
`dut.cpu.status/req_addr`、`dut.sram_mem_sel/p0_ctrl_sel` 诊断）：

- **原样 main.S（`li a0, 0x4002`）卡死**：0x4002 恰好落在新窗口
  `[0x4000,0x4002)` 之外 → SRAM/GPIO 两路 sel 全 0 → 永等不到 ack，
  CPU 卡死 stat_ma（status=2、req_addr=0x4002、soc_ack=0）。
  板上症状 = odr 停 0 → **6 灯常亮不闪**（低电平点亮，别误判成"没供电"）。
- **main.S 改 `li a0, 0x4000` 后可闪**：P0 以 0x55/0xAA 严格交替；用仿真专用
  快速版 `tops/blinky/main-fast.S`（已入库，延时 200 次迭代，逻辑与 main.S
  一致）实测翻转间隔 ~2028 拍 = 每迭代 2 指令 × 5 拍，无丢拍。**以后行级仿真
  一律用它**：真延时 2.1M 次要 ~21M 拍才翻转一次，仿真里不实用。
- **节拍账本（MOSI 直通后）**：非访存每指令 5 拍 = 取指 3 拍
  （req → sram `ack_r` → soc 响应寄存）+ ex + wb；load/store 的 ma 应答
  多一拍共 8 拍。原打拍版为 6 拍/指令。
- **ack 单拍化守卫**经 10 次 store→fetch 往返验证无幽灵指令复发——
  删 mosi 寄存级后该守卫仍是必须的（sram ack_r 滞后一拍照样挂账）。
- ⚠ 待办：`req_addr` 现组合直通器件片选/BRAM 地址，路径变长，
  `~71MHz` 的 pnr 记录要重测后再写死 `pnr_freq`。
- 排障速记：**6 灯常亮不闪 + 仿真 status 卡 2（stat_ma）→ 先查程序 ODR
  地址是否落在译码窗口里**。

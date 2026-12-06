# rv32-cpu

RV32I_Zicsr CPU + SoC，板级目标 Tang Nano 20K（GW2AR-LV18QN88C8/I7）。
板级细节（引脚/LED 极性/总线协议坑/延时坑）见 **tops/blinky/NOTES.md**。

## 仿真测试（仓库根执行）

```bash
make test src=test/irq/irq-tb.v                     # asm 版 irq
make test src=test/irq/irq-c-tb.v \
     EXTRA="+gm=4608 +ge=4612 +gc=4616 +gx=4620"    # C 版 irq（镜像地址见 nm）
make test src=test/mret/mret-tb.v                   # 旧 tb（+end 有内置默认）
```

- `<名>` 取自 tb 文件名（xxx-tb.v → xxx）；程序源自动配对：
  `test/<目录>/<名>.S` 优先，其次 `<名>.c`；`<名>` 以 `-c` 结尾时去掉 `-c`
  再找 `.c`（irq-tb.v→irq.S；irq-c-tb.v→irq.c）
- 产物：`build/<名>.elf/.bin/.vvp + hex`。hex 落点取 tb 里 `$readmemh` 的第一个
  `"…hex"` 引用：新约定（`build/<名>.hex`）正好落 build/；旧 tb 的本地路径也能跑
  （hex 落仓库根，`*.hex` 已 gitignore）
- 仿真从仓库根运行（`$readmemh`/`$dumpfile` 相对 cwd）

## hex 生成

`objcopy -O verilog` 直接从 elf 生成（小端 4 字节一词，`@地址` 行 readmemh
原生认识），**不补 nop**：tb 自己预填 0x13；INIT_HEX 综合时未填的词按 0 处理，
都无害。仿真会报一条 "Not enough words" 警告，属预期。

## FPGA 构建链

```bash
make synth && make pnr && make pack          # build/blinky-syn.json → -pnr.json → .fs
openFPGALoader -b tangnano20k build/blinky.fs
```

- 综合脚本 `tops/blinky/syn.ys`（synth_gowin）；引脚约束 `tops/blinky/rv32.cst`；
  规则参考 myrisc-32-2bus/Makefile 板级构建段
- `DEVICE = GW2AR-LV18QN88C8/I7`，`pnr_freq = 30`（保障值；本设计实测 ~71MHz）
- ⚠ `gowin_pack` 的 `-d` 要 **chipdb 家族名 `GW2A-18C`**，不是完整型号——
  完整型号会被 apicula 正则化简成非 C 版 chipdb，打包 `KeyError: 'IOBB'`
  （myrisc-32-2bus 2026-10-17 踩过）
- ⚠ 三个配方用 `bash -o pipefail -c '… |tee log'` 包住：make 默认的 sh(dash)
  没有 pipefail，管道会让 make 拿到 tee 的退出码 0——工具失败会被当成成功，
  拿着上一次的旧 json 继续往下走（参考工程注释里"最坏的一种错"）

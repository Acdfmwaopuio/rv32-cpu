# Makefile — rv32-cpu 测试一键编译运行（在仓库根目录执行）
#
# 用法:
#   make test src=test/irq/irq-tb.v                     # asm 版 irq
#   make test src=test/irq/irq-c-tb.v \
#        EXTRA="+gm=4608 +ge=4612 +gc=4616 +gx=4620"    # C 版 irq（镜像地址见 nm）
#   make test src=test/mret/mret-tb.v                   # 旧 tb（+end 有内置默认）
#
# 行为:
#   - <名> 取自 tb 文件名（xxx-tb.v → xxx）；程序源自动配对:
#       test/<目录>/<名>.S 优先，其次 <名>.c；<名> 以 -c 结尾时去掉 -c 再找 .c
#       （irq-tb.v→irq.S；irq-c-tb.v→irq.c）
#   - 产物: build/<名>.elf/.bin/.vvp + hex。hex 落点取 tb 里 $readmemh 的第一个
#       "…hex" 引用: 新约定（build/<名>.hex）正好落 build/；旧 tb 的本地路径
#       也能跑（hex 落仓库根，*.hex 已 gitignore）
#   - 仿真从仓库根运行（$readmemh/$dumpfile 相对 cwd）
#
# 注意: hex 固定补 nop 到 HEX_PAD(=256) 词；程序超过 1KB（如 readmemh 区间
#   更大的 tb）需同步调大 HEX_PAD。

RISCV_CC    ?= riscv64-unknown-elf-gcc
RISCV_FLAGS ?= -march=rv32i_zicsr -mabi=ilp32 -mno-relax -msmall-data-limit=0 \
               -O0 -ffreestanding -fno-builtin -nostdlib -nostartfiles -static \
               -Wl,-Ttext=0x0,-e,_start,--build-id=none,--no-relax
HEX_PAD     ?= 256

SRC  := $(strip $(src))
NAME := $(subst -tb,,$(basename $(notdir $(SRC))))
TDIR := $(patsubst %/,%,$(dir $(SRC)))

# 程序源配对: <名>.S > <名>.c > (-c 结尾则去 -c 找 .c)
PROG := $(wildcard $(TDIR)/$(NAME).S)
ifeq ($(strip $(PROG)),)
  PROG := $(wildcard $(TDIR)/$(NAME).c)
endif
ifeq ($(strip $(PROG)),)
  ifneq ($(filter %-c,$(NAME)),)
    PROG := $(wildcard $(TDIR)/$(NAME:-c=).c)
  endif
endif

# hex 落点: tb 里 readmemh 的第一个 "…hex"；缺省 build/<名>.hex
HEXREF := $(if $(SRC),$(shell grep -oE '"[^"]+\.hex"' $(SRC) 2>/dev/null | head -1 | tr -d '"'),)
HEX := $(if $(HEXREF),$(HEXREF),build/$(NAME).hex)

VVP := build/$(NAME).vvp
ELF := build/$(NAME).elf
BIN := build/$(NAME).bin

.DEFAULT_GOAL := test
.PHONY: test clean synth

test: $(if $(SRC),$(VVP) $(HEX))
	@test -n "$(strip $(SRC))" || { echo "用法: make test src=test/<目录>/<名>-tb.v [EXTRA='+plusargs']"; exit 1; }
	@test -n "$(PROG)" || { echo "找不到程序源: $(TDIR)/$(NAME).S 或 $(TDIR)/$(NAME).c"; exit 1; }
	@echo "== 程序=$(PROG)  hex=$(HEX)  vvp=$(VVP)"
	vvp $(VVP) $(EXTRA)

$(VVP): $(SRC) cpu.v device/sram/sram_core.v device/sram/sram.v
	iverilog -g2012 -o $@ $(SRC) cpu.v device/sram/sram_core.v device/sram/sram.v

$(ELF): $(PROG)
	@mkdir -p build
	$(RISCV_CC) $(RISCV_FLAGS) -o $@ $(PROG)

$(BIN): $(ELF)
	riscv64-unknown-elf-objcopy -O binary $(ELF) $@

$(HEX): $(BIN)
	@mkdir -p $(dir $(HEX))
	python3 -c 'import struct; d = open("$(BIN)", "rb").read(); w = list(struct.unpack("<%dI" % (len(d)//4), d)); w += [0x00000013] * ($(HEX_PAD) - len(w)); open("$(HEX)", "w").write("\n".join("%08x" % x for x in w) + "\n")'

clean:
	rm -rf build
	rm -f *.hex
synth:
	yosys -s tops/blinky/syn.ys |tee build/blinky-syn.log

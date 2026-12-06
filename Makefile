# Makefile — 用法与约定见 README.md（板级细节见 tops/blinky/NOTES.md）

RISCV_CC    ?= riscv64-unknown-elf-gcc
RISCV_FLAGS ?= -march=rv32i_zicsr -mabi=ilp32 -mno-relax -msmall-data-limit=0 \
               -O0 -ffreestanding -fno-builtin -nostdlib -nostartfiles -static \
               -Wl,-Ttext=0x0,-e,_start,--build-id=none,--no-relax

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
.PHONY: test clean synth pnr pack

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

$(HEX): $(ELF)
	@mkdir -p $(dir $(HEX))
	riscv64-unknown-elf-objcopy -O verilog --verilog-data-width 4 $(ELF) $@

clean:
	rm -rf build
	rm -f *.hex

# ---- Gowin / Tang Nano 20K: synth → pnr → pack, 说明见 README.md ----
pnr_tool  ?= nextpnr-himbaechel
packer    ?= gowin_pack
DEVICE    ?= GW2AR-LV18QN88C8/I7
FAMILY    ?= GW2A-18C        # gowin_pack -d 要家族名, 不是完整型号
cst       ?= tops/blinky/rv32.cst
pnr_freq  ?= 30

SYNTH_JSON := build/blinky-syn.json
PNR_JSON   := build/blinky-pnr.json
BIT_FILE   := build/blinky.fs

synth: $(SYNTH_JSON)
pnr:   $(PNR_JSON)
pack:  $(BIT_FILE)

$(SYNTH_JSON): tops/blinky/syn.ys cpu.v tops/blinky/soc.v \
               device/sram/sram.v device/sram/sram_core.v device/gpio/gpio_ctrl.v
	@mkdir -p build
	bash -o pipefail -c 'yosys -s tops/blinky/syn.ys 2>&1 |tee build/blinky-syn.log'

$(PNR_JSON): $(SYNTH_JSON) $(cst)
	@mkdir -p build
	bash -o pipefail -c '$(pnr_tool) --json $(SYNTH_JSON) --write $(PNR_JSON) \
		--device $(DEVICE) \
		--vopt family=$(FAMILY) \
		--vopt cst=$(cst) --freq $(pnr_freq) 2>&1 |tee build/blinky-pnr.log'

$(BIT_FILE): $(PNR_JSON)
	@mkdir -p build
	bash -o pipefail -c '$(packer) -d $(FAMILY) -o $(BIT_FILE) $(PNR_JSON) 2>&1 |tee build/blinky-pack.log'

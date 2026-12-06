// irq-c-tb.v — C 版中断端到端测试平台（配合 irq.c；asm 版姊妹篇见 irq-tb.v）
//
// 生成 hex（仓库根目录执行，gcc 工具链；irq-c.hex 属生成产物不入库）:
//   riscv64-unknown-elf-gcc -march=rv32i_zicsr -mabi=ilp32 -mno-relax -msmall-data-limit=0 \
//     -O0 -ffreestanding -fno-builtin -nostdlib -nostartfiles -static \
//     -Wl,-Ttext=0x0,-e,_start,--build-id=none,--no-relax -o build/irq-c.elf test/irq/irq.c
//   riscv64-unknown-elf-objcopy -O binary build/irq-c.elf build/irq-c.bin
//   python3 -c "
//     import struct
//     d = open('build/irq-c.bin','rb').read()
//     w = list(struct.unpack('<%dI' % (len(d)//4), d))
//     w += [0x00000013] * (256 - len(w))
//     open('build/irq-c.hex','w').write('\n'.join('%08x' % x for x in w) + '\n)"
//   # C 镜像变量地址由 nm 取得（当前链接固定，重编译后需核对）:
//   #   g_mstatus=0x1200 g_mepc=0x1204 g_mcause=0x1208 g_entries=0x120c
//
// 运行（仓库根目录，$readmemh/$dumpfile 相对 cwd）:
//   iverilog -g2012 -o build/irq-c.vvp test/irq/irq-c-tb.v cpu.v \
//     device/sram/sram_core.v device/sram/sram.v
//   vvp build/irq-c.vvp +gm=4608 +ge=4612 +gc=4616 +gx=4620
//
// 与 asm 版（irq-tb.v）的差异：等待点不用寄存器现场（C 变量在 SRAM 里），
// 改用 dut.csr_mstatus==0x8 判 setup 完成、g_entries(内存) 判 handler 进入；
// 断言分两层——硬件 CSR 行为 + C 镜像变量回读。文件名加 -c 后缀，
// 产物不与 asm 版（build/irq.*）互相覆盖。
`timescale 1ns/1ps
module tb;
  reg clk = 1'b0, rst = 1'b1;
  reg  irq = 1'b0;
  wire [31:0] addr, wdata;
  wire [3:0]  bt_en;
  wire        valid, ack;
  wire [31:0] rdata;

  sram u_sram
    (.clk(clk), .rst(rst), .req_valid(valid), .req_addr(addr), .req_wdata(wdata),
     .req_bt_en(bt_en), .req_ack(ack), .req_rdata(rdata));

  // 上电内容：nop 填充 + 程序 hex（层次化写入虚拟 SRAM，见 device/sram/）
  integer i;
  initial begin
    for (i = 0; i < 16384; i = i + 1) u_sram.core.mem[i] = 32'h00000013;
    $readmemh("build/irq-c.hex", u_sram.core.mem, 0, 255);
  end

  always #5 clk = ~clk;

  rv32_cpu dut
    (.clk(clk), .rst(rst), .irq(irq),
     .req_addr(addr), .req_rdata(rdata), .req_wdata(wdata),
     .req_bt_en(bt_en), .req_valid(valid), .req_ack(ack));

  localparam HANDLER = 32'h100;   // section(".trap")+aligned(0x100) 决定，nm 核对

  // ---- C 全局变量地址（nm 取得，+gm/+ge/+gc/+gx 字节地址传入）----
  integer addr_gm = 0, addr_ge = 0, addr_gc = 0, addr_gx = 0;
  integer idx_gm = 0, idx_ge = 0, idx_gc = 0, idx_gx = 0, have_g = 0;
  initial begin
    if ($value$plusargs("gm=%d", addr_gm) &&
        $value$plusargs("ge=%d", addr_ge) &&
        $value$plusargs("gc=%d", addr_gc) &&
        $value$plusargs("gx=%d", addr_gx)) begin
      have_g = 1;
      idx_gm = addr_gm >> 2;  // sram_core: mem 按 req_addr[15:2] 字索引
      idx_ge = addr_ge >> 2;
      idx_gc = addr_gc >> 2;
      idx_gx = addr_gx >> 2;
    end
  end

  // ---- trap 沿检测: status 由 stat_wb(3) -> stat_intr(4) ----
  // 注意: CSR 块采样 status 落后状态机一拍（"to reduce comb path len"），
  // trap 写（mepc/mcause/mstatus push）在进入 stat_intr 的下一沿才落地，
  // 故快照经 push_landed 再寄存一拍（否则读到 push 前旧值，见 NOTES.md）。
  reg was_wb, push_landed;
  always @(posedge clk) was_wb      <= !rst && dut.status == 3'd3;
  always @(posedge clk) push_landed <= was_wb && dut.status == 3'd4;
  integer traps = 0;
  reg [31:0] snap_mstatus [0:4];
  always @(posedge clk)
    if (push_landed && traps <= 4) begin
      traps = traps + 1;
      snap_mstatus[traps] = dut.csr_mstatus;
      $display("[t=%0t] trap#%0d 进入: pc=%h (push后)mstatus=%h",
               $time, traps, dut.pc, dut.csr_mstatus);
    end

  reg [31:0] after_ret_mstatus [0:4];
  integer n;

  task report;
    integer f;
    begin
      f = 0;
      $display("\n======== irq C 版端到端结果 ========");
      $display("trap 次数 = %0d (期望 2)", traps);
      $display("mtvec = %h (期望 %h)", dut.csr_mtvec, HANDLER);
      if (traps !== 2)                            f = f + 1;
      if (dut.csr_mtvec !== HANDLER)              f = f + 1;
      for (i = 1; i <= 2; i = i + 1) begin
        $display("---- trap #%0d ----", i);
        $display("  push 后 mstatus (tb 快照) = %h (期望 00000080)", snap_mstatus[i]);
        $display("  mret 后 mstatus           = %h (期望 00000088)", after_ret_mstatus[i]);
        if (snap_mstatus[i]      !== 32'h80) f = f + 1;
        if (after_ret_mstatus[i] !== 32'h88) f = f + 1;
      end
      if (have_g) begin
        $display("---- C 镜像变量（SRAM 回读）----");
        $display("  g_mstatus = %h (期望 00000080)", u_sram.core.mem[idx_gm]);
        $display("  g_mepc    = %h (期望 = 硬件 mepc %h)", u_sram.core.mem[idx_ge], dut.csr_mepc);
        $display("  g_mcause  = %h (期望 8000000b)", u_sram.core.mem[idx_gc]);
        $display("  g_entries = %0d (期望 2)", u_sram.core.mem[idx_gx]);
        if (u_sram.core.mem[idx_gm] !== 32'h80)              f = f + 1;
        if (u_sram.core.mem[idx_ge] !== dut.csr_mepc)        f = f + 1;
        if (u_sram.core.mem[idx_ge] === 32'h0)               f = f + 1;
        if (u_sram.core.mem[idx_gc] !== 32'h8000_000B)       f = f + 1;
        if (u_sram.core.mem[idx_gx] !== 32'd2)               f = f + 1;
      end else
        $display("（未提供 +gm/+ge/+gc/+gx，跳过 C 镜像断言）");
      $display("---- 汇总 ----");
      $display("失败项 = %0d", f);
      if (f == 0) $display(">>> PASS: C 中断程序 + irq 硬件路径全部符合预期");
      else        $display(">>> FAIL");
      $display("---- 寄存器现场 ----");
      for (i = 1; i < 32; i = i + 1)
        $display("x%0d = %h", i, dut.regf[i]);
      $display("---- CSR 现场 ----");
      $display("mstatus  = %h", dut.csr_mstatus);
      $display("mtvec    = %h", dut.csr_mtvec);
      $display("mepc     = %h", dut.csr_mepc);
      $display("mcause   = %h", dut.csr_mcause);
    end
  endtask

  initial begin
    $dumpfile("build/irq-c.vcd");
    $dumpvars(0);
    repeat (3) @(posedge clk);
    rst <= 0;
    // 等 C setup 完成：mstatus.MIE 置位（mtvec/mie 写在其之前）
    n = 0;
    while (dut.csr_mstatus !== 32'h8 && n < 5000) begin @(posedge clk); n = n + 1; end
    if (n >= 5000) begin $display("setup 超时: mstatus 未变 0x8"); $finish; end
    repeat (10) @(posedge clk);

    // ---- 第 1 次 irq（g_entries 递增即撤，mret 前留余量）----
    irq <= 1;
    n = 0;
    if (have_g)
      while (u_sram.core.mem[idx_gx] < 1 && n < 20000) begin @(posedge clk); n = n + 1; end
    else
      while (traps < 1 && n < 20000) begin @(posedge clk); n = n + 1; end
    irq <= 0;
    if (n >= 20000) begin $display("irq1: handler 未进入"); $finish; end
    // 等 mret 完成: MIE(bit3) 被 mret 从 MPIE 恢复为 1（不依赖固定拍数，
    // gcc 版本/代码布局变化不影响——gx 落存到 mret 之间的镜像写拍数不定）
    n = 0;
    while (dut.csr_mstatus[3] !== 1'b1 && n < 2000) begin @(posedge clk); n = n + 1; end
    if (n >= 2000) begin $display("irq1: mret 后 MIE 未恢复"); $finish; end
    after_ret_mstatus[1] = dut.csr_mstatus;

    // ---- 第 2 次 irq ----
    irq <= 1;
    n = 0;
    if (have_g)
      while (u_sram.core.mem[idx_gx] < 2 && n < 20000) begin @(posedge clk); n = n + 1; end
    else
      while (traps < 2 && n < 20000) begin @(posedge clk); n = n + 1; end
    irq <= 0;
    if (n >= 20000) begin $display("irq2: handler 未再次进入"); $finish; end
    n = 0;
    while (dut.csr_mstatus[3] !== 1'b1 && n < 2000) begin @(posedge clk); n = n + 1; end
    if (n >= 2000) begin $display("irq2: mret 后 MIE 未恢复"); $finish; end
    after_ret_mstatus[2] = dut.csr_mstatus;

    report;
    $finish;
  end
endmodule

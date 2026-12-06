// irq-tb.v — 中断进入/返回端到端测试平台（配合 irq.S；判定约定见 irq.S 头部）
//
// 生成 hex（仓库根目录执行，gcc 工具链，勿手编指令；irq.hex 属生成产物不入库）:
//   riscv64-unknown-elf-gcc -march=rv32i_zicsr -mabi=ilp32 -mno-relax -nostdlib -nostartfiles -static \
//     -Wl,-Ttext=0x0,-e,_start,--build-id=none,--no-relax -o build/irq.elf test/irq/irq.S
//   riscv64-unknown-elf-objcopy -O binary build/irq.elf build/irq.bin
//   python3 -c "
//     import struct
//     d = open('build/irq.bin','rb').read()
//     w = list(struct.unpack('<%dI' % (len(d)//4), d))
//     w += [0x00000013] * (256 - len(w))
//     open('build/irq.hex','w').write('\n'.join('%08x' % x for x in w) + '\n)"
//
// 运行（仓库根目录，$readmemh/$dumpfile 相对 cwd）:
//   iverilog -g2012 -o build/irq.vvp test/irq/irq-tb.v cpu.v device/sram/sram_core.v device/sram/sram.v
//   vvp build/irq.vvp
//
// 用例（tb 打两次 irq）: trap#1 压栈（mstatus 0x8→0x80: MPIE←MIE、MIE←0）/
//   mtvec 跳转 + mepc==0x18（单条自旋，精确落点）/ mcause==0x8000000B /
//   mret 弹栈（0x80→0x88: MIE←MPIE、MPIE←1）/
//   trap#2 重入（从 0x88 再压栈仍收敛 0x80→0x88）
// 说明: 与 mret-tb 互补——那边已测 funct3 闸/位交换幂等/pc←mepc，这边专测 irq
//       硬件路径（irq 门控、intr 态、CSR 硬件写）。传言 cpu.v trap 进入的 mstatus
//       拼接有错，本测试逐位推导 + 动态仿真双重验证其正确（见 NOTES.md）。
`timescale 1ns/1ps
module tb;
  reg clk = 1'b0, rst = 1'b1;
  reg  irq = 1'b0;
  wire [31:0] addr, wdata;
  wire [3:0]  bt_en;
  wire        valid, ack;
  wire [31:0] rdata;

  sram u_sram
    (.clk(clk), .rst(rst),
     .req_valid(valid),
     .req_addr(addr),
     .req_wdata(wdata),
     .req_bt_en(bt_en),
     .req_ack(ack),
     .req_rdata(rdata));

  // 上电内容：nop 填充 + 程序 hex（层次化写入虚拟 SRAM，见 device/sram/）
  integer i;
  initial begin
    for (i = 0; i < 16384; i = i + 1) u_sram.core.mem[i] = 32'h00000013;
    $readmemh("build/irq.hex", u_sram.core.mem, 0, 255);
  end

  always #5 clk = ~clk;

  rv32_cpu dut
    (.clk(clk), .rst(rst), .irq(irq),
     .req_addr(addr), .req_rdata(rdata), .req_wdata(wdata),
     .req_bt_en(bt_en), .req_valid(valid), .req_ack(ack));

  localparam HANDLER  = 32'h100;  // 与 irq.S 的 .org 0x100 锁定，objdump 核对
  localparam MAIN_LOOP = 32'h18;  // 单条自旋地址（li 被优化成单条 addi）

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

  // ---- handler 快照: x19 每加 1，抓一帧 x16/x17/x18 ----
  reg [31:0] x16_at [0:4], x17_at [0:4], x18_at [0:4];
  integer seen = 0;
  always @(posedge clk)
    if (dut.regf[19] > seen && seen <= 4) begin
      seen   = seen + 1;
      x16_at[seen] = dut.regf[16];
      x17_at[seen] = dut.regf[17];
      x18_at[seen] = dut.regf[18];
    end

  reg [31:0] after_ret_mstatus [0:4];
  integer n;

  task report;
    integer t, f;
    begin
      f = 0;
      $display("\n======== irq 端到端测试结果 ========");
      $display("trap 次数 = %0d (期望 2)", traps);
      $display("mtvec = %h (期望 %h)", dut.csr_mtvec, HANDLER);
      $display("x10 mstatus 使能后 = %h (期望 00000008)", dut.regf[10]);
      $display("x11 mie     使能后 = %h (期望 00000008)", dut.regf[11]);
      for (t = 1; t <= 2; t = t + 1) begin
        $display("---- trap #%0d ----", t);
        $display("  push 后 mstatus (tb 快照) = %h (期望 00000080)", snap_mstatus[t]);
        $display("  handler 读回 x16 mstatus  = %h (期望 00000080)", x16_at[t]);
        $display("  handler 读回 x17 mepc     = %h (期望 %h)", x17_at[t], MAIN_LOOP);
        $display("  handler 读回 x18 mcause   = %h (期望 8000000b)", x18_at[t]);
        $display("  mret 后 mstatus           = %h (期望 00000088)", after_ret_mstatus[t]);
      end
      if (traps !== 2)                              f = f + 1;
      if (dut.csr_mtvec !== HANDLER)                f = f + 1;
      if (dut.regf[10] !== 32'h8)                   f = f + 1;
      if (dut.regf[11] !== 32'h8)                   f = f + 1;
      for (t = 1; t <= 2; t = t + 1) begin
        if (snap_mstatus[t]      !== 32'h80)        f = f + 1;
        if (x16_at[t]            !== 32'h80)        f = f + 1;
        if (x17_at[t]            !== MAIN_LOOP)     f = f + 1;
        if (x18_at[t]            !== 32'h8000_000B) f = f + 1;
        if (after_ret_mstatus[t] !== 32'h88)        f = f + 1;
      end
      $display("---- 汇总 ----");
      $display("失败项 = %0d", f);
      if (f == 0)
        $display(">>> PASS: irq 压栈/跳转/弹栈全部符合预期");
      else
        $display(">>> FAIL");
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
    $dumpfile("build/irq.vcd");
    $dumpvars(0);
    repeat (3) @(posedge clk);
    rst <= 0;
    // 等 setup 完成: x11 == 8
    n = 0;
    while (dut.regf[11] !== 32'h8 && n < 1000) begin @(posedge clk); n = n + 1; end
    if (n >= 1000) begin $display("setup 超时"); $finish; end
    repeat (10) @(posedge clk);

    // ---- 第 1 次 irq（x19 递增即撤，mret 前留 4 条指令余量，避免重入干扰）----
    irq <= 1;
    n = 0;
    while (dut.regf[19] < 1 && n < 5000) begin @(posedge clk); n = n + 1; end
    irq <= 0;
    if (n >= 5000) begin $display("irq1: 未进入 handler"); $finish; end
    repeat (50) @(posedge clk);
    after_ret_mstatus[1] = dut.csr_mstatus;

    // ---- 第 2 次 irq ----
    irq <= 1;
    n = 0;
    while (dut.regf[19] < 2 && n < 5000) begin @(posedge clk); n = n + 1; end
    irq <= 0;
    if (n >= 5000) begin $display("irq2: 未进入 handler"); $finish; end
    repeat (50) @(posedge clk);
    after_ret_mstatus[2] = dut.csr_mstatus;

    report;
    $finish;
  end
endmodule

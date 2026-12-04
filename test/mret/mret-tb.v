// mret-tb.v — mret 指令测试平台（配合 mret.S；判定约定见 mret.S 头部）
//
// 生成 hex（在 test/mret/ 目录下执行，gcc 工具链，勿手编指令；mret.hex 属生成产物不入库）:
//   riscv64-unknown-elf-gcc -march=rv32i_zicsr -mabi=ilp32 -mno-relax -nostdlib -nostartfiles -static \
//     -Wl,-Ttext=0x0,-e,_start,--build-id=none,--no-relax -o /tmp/mret.elf mret.S
//   riscv64-unknown-elf-objcopy -O binary /tmp/mret.elf /tmp/mret.bin
//   python3 -c "
//     import struct
//     d = open('/tmp/mret.bin','rb').read()
//     w = list(struct.unpack('<%dI' % (len(d)//4), d))
//     w += [0x00000013] * (256 - len(w))
//     open('mret.hex','w').write('\n'.join('%08x' % x for x in w) + '\n)"
//
// 运行（在 test/mret/ 目录下，$readmemh 相对的是进程 cwd）:
//   iverilog -g2012 -o ../../build/mret.vvp mret-tb.v ../../cpu.v ../../device/sram/sram_core.v ../../device/sram/sram.v
//   vvp ../../build/mret.vvp            # 程序大小变化时用 +end=<字节数> 覆盖（本程序 476 字节）
//
// 用例: case0 mret基本跳转(pc←mepc) / case1 出栈·旧MPIE=0(MIE←0,MPIE←1,闸门)
//       case2 出栈·旧MPIE=1(MIE←1) / case3 链式mret / case4 funct12=0x302 CSR不误触(需is_mret闸)
//       case5 ecall/ebreak=NOP回归 / case6 jalr+mret / case7 落点后分支 / case8 mtvec/mcause不动
//       case9 mepc回读
// 说明: cpu.v 已预留 input irq，本 tb 未驱动（悬空）；接中断时 tb 需用寄存器驱动它。
// CSR 现场（mstatus/mtvec/mepc/mcause）在报告末尾直接转储
`timescale 1ns/1ps
module tb;
  reg clk = 1'b0, rst = 1'b1;
  wire [31:0] addr, wdata;
  wire [3:0]  bt_en;
  wire        valid, ack;

  wire [31:0] rdata;
  sram u_sram
    (.clk(clk),
     .req_valid(valid),
     .req_addr(addr),
     .req_wdata(wdata),
     .req_bt_en(bt_en),
     .req_ack(ack),
     .req_rdata(rdata));

  // 上电内容：nop 填充 + 程序 hex（层次化写入虚拟 SRAM，见 ../../device/sram/）
  integer i;
  initial begin
    for (i = 0; i < 16384; i = i + 1) u_sram.core.mem[i] = 32'h00000013; // nop 填充
    $readmemh("mret.hex", u_sram.core.mem, 0, 255);
  end

  integer prog_bytes = 0;
  integer end_seen   = 0;
  integer nfetch     = 0;
  integer ntrace     = 0;
  integer f          = 0;
  string  reason;

  always #5 clk = ~clk;

  rv32_cpu dut
    (.clk(clk), .rst(rst),
     .req_addr(addr),
     .req_rdata(rdata),
     .req_wdata(wdata), .req_bt_en(bt_en),
     .req_valid(valid), .req_ack(ack));


  always @(posedge clk)
    if (valid && ack) begin
      nfetch = nfetch + 1;
      if (ntrace < 400) begin
        ntrace = ntrace + 1;
        $display("[t=%0t] fetch pc=%0d instr=%h", $time, dut.pc, dut.ir);
      end
      if (!end_seen && dut.pc >= prog_bytes) begin
        end_seen = 1;
        reason   = "pc ran past program end => 结尾自旋没有被 taken";
        report;
        $finish;
      end
    end

  task report;
    begin
      $display("\n======== mret 测试结果（%0s）========", reason);
      $display("total fetches = %0d, final pc = %0d", nfetch, addr);
      $display("---- 各用例（fail 标志 = 1 即失败）----");
      if (dut.regf[8]  === 32'h1) begin $display("case00 mret 基本跳转 pc←mepc      -> FAIL"); f=f+1; end
      if (dut.regf[9]  === 32'h1) begin $display("case01 出栈·旧MPIE=0 (MIE←0)     -> FAIL"); f=f+1; end
      if (dut.regf[10] === 32'h1) begin $display("case02 出栈·旧MPIE=1 (MIE←1)     -> FAIL"); f=f+1; end
      if (dut.regf[11] === 32'h1) begin $display("case03 链式 mret ×2              -> FAIL"); f=f+1; end
      if (dut.regf[12] === 32'h1) begin $display("case04 0x302 CSR 指令不误触(闸)  -> FAIL"); f=f+1; end
      if (dut.regf[13] === 32'h1) begin $display("case05 ecall/ebreak=NOP 回归     -> FAIL"); f=f+1; end
      if (dut.regf[14] === 32'h1) begin $display("case06 jalr + mret 交互          -> FAIL"); f=f+1; end
      if (dut.regf[15] === 32'h1) begin $display("case07 落点后分支逻辑            -> FAIL"); f=f+1; end
      if (dut.regf[16] === 32'h1) begin $display("case08 mtvec/mcause 不受碰       -> FAIL"); f=f+1; end
      if (dut.regf[17] === 32'h1) begin $display("case09 落点后 mepc 回读          -> FAIL"); f=f+1; end
      $display("---- 汇总 ----");
      $display("marker x20 = %0d (期望 9, 表示跑完全部用例)", dut.regf[20]);
      $display("落点计数 x21 = %0d (期望 4)", dut.regf[21]);
      $display("失败用例数 = %0d / 10", f);
      if (f == 0 && dut.regf[20] === 32'd9 && dut.regf[21] === 32'd4)
        $display(">>> PASS: mret 全部通过");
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
    if (!$value$plusargs("end=%d", prog_bytes)) prog_bytes = 476;
    repeat (3) @(posedge clk);
    rst <= 1'b0;
    repeat (20000) @(posedge clk);
    reason = "timeout: pc 仍在程序内（自旋循环活着）";
    report;
    $finish;
  end
endmodule

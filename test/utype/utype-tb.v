// 生成 hex（在 test/utype/ 目录下执行，gcc 工具链，勿手编指令；utype.hex 属生成产物不入库）:
//   riscv64-unknown-elf-gcc -march=rv32i -mabi=ilp32 -mno-relax -nostdlib -nostartfiles -static \
//     -Wl,-Ttext=0x0,-e,_start,--build-id=none,--no-relax -o /tmp/utype.elf utype.S
//   riscv64-unknown-elf-objcopy -O binary /tmp/utype.elf /tmp/utype.bin
//   python3 -c "
//     import struct
//     d = open('/tmp/utype.bin','rb').read()
//     w = list(struct.unpack('<%dI' % (len(d)//4), d))
//     w += [0x00000013] * (256 - len(w))
//     open('utype.hex','w').write('\n'.join('%08x' % x for x in w) + '\n)"
//   ⚠ -mno-relax / --no-relax 必加：linker relaxation 会把 addi rd,rs1,%lo(sym) 的 rs1
//     改写成 x0（本测试 case8 踩过，详见 NOTES.md）
//
// 运行（在 test/utype/ 目录下，$readmemh 相对的是进程 cwd）:
//   iverilog -g2012 -o ../../build/utype.vvp utype-tb.v ../../cpu.v ../../device/sram/sram_core.v ../../device/sram/sram.v
//   vvp ../../build/utype.vvp            # 程序大小变化时用 +end=<字节数> 覆盖
//
// 用例: case0 lui基本值 / case1 高位 / case2 全一 / case3 rd=x0投毒
//       case4 auipc+0 / case5 auipc+0x1000 / case6 auipc-0x1000
//       case7 lui写后读 / case8 auipc+addi 组合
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
    $readmemh("utype.hex", u_sram.core.mem, 0, 255);
  end

  integer prog_bytes = 220;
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
        $display("[t=%0t] fetch pc=%0d instr=%h", $time, addr, u_sram.core.mem[addr[15:2]]);
      end
      if (!end_seen && addr >= prog_bytes) begin
        end_seen = 1;
        reason   = "pc ran past program end => 结尾自旋没有被 taken";
        report;
        $finish;
      end
    end

  task report;
    begin
      $display("\n======== LUI/AUIPC 测试结果（%0s）========", reason);
      $display("total fetches = %0d, final pc = %0d", nfetch, addr);
      $display("---- 各用例（fail 标志 = 1 即失败）----");
      if (dut.regf[8]  === 32'h1) begin $display("case00 lui 0x123   -> FAIL: x5 != 0x00123000"); f=f+1; end
      if (dut.regf[9]  === 32'h1) begin $display("case01 lui 0x80000 -> FAIL: x5 != 0x80000000"); f=f+1; end
      if (dut.regf[10] === 32'h1) begin $display("case02 lui 0xFFFFF -> FAIL: x5 != 0xFFFFF000"); f=f+1; end
      if (dut.regf[11] === 32'h1) begin $display("case03 rd=x0 投毒  -> FAIL: 后续计算被污染"); f=f+1; end
      if (dut.regf[12] === 32'h1) begin $display("case04 auipc +0    -> FAIL: x17 != 自身地址"); f=f+1; end
      if (dut.regf[13] === 32'h1) begin $display("case05 auipc +0x1000 -> FAIL: x18 != 自身地址+4096"); f=f+1; end
      if (dut.regf[14] === 32'h1) begin $display("case06 auipc -0x1000 -> FAIL: x19 != 自身地址-4096"); f=f+1; end
      if (dut.regf[15] === 32'h1) begin $display("case07 lui 写后读  -> FAIL: x5 链路错"); f=f+1; end
      if (dut.regf[16] === 32'h1) begin $display("case08 auipc+addi  -> FAIL: la 风格取址错"); f=f+1; end
      $display("---- 汇总 ----");
      $display("marker x20 = %0d (期望 9, 表示跑完全部用例)", dut.regf[20]);
      $display("失败用例数 = %0d / 9", f);
      if (f == 0 && dut.regf[20] === 32'd9)
        $display(">>> PASS: LUI/AUIPC 全部通过");
      else
        $display(">>> FAIL");
      $display("---- 寄存器现场 ----");
      for (i = 1; i < 32; i = i + 1)
        $display("x%0d = %h", i, dut.regf[i]);
    end
  endtask

  initial begin
    if (!$value$plusargs("end=%d", prog_bytes)) prog_bytes = 220;
    repeat (3) @(posedge clk);
    rst <= 1'b0;
    repeat (20000) @(posedge clk);
    reason = "timeout: pc 仍在程序内（自旋循环活着）";
    report;
    $finish;
  end
endmodule

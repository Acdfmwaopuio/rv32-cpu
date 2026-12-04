// jal-tb.v — JAL/JALR 指令测试平台（配合 jal.S；判定约定见 jal.S 头部）
//
// 生成 hex（在 test/ 目录下执行，gcc 工具链，勿手编指令；jal.hex 属生成产物不入库）:
//   riscv64-unknown-elf-gcc -march=rv32i -mabi=ilp32 -mno-relax -nostdlib -nostartfiles -static \
//     -Wl,-Ttext=0x0,-e,_start,--build-id=none,--no-relax -o /tmp/jal.elf jal.S
//   riscv64-unknown-elf-objcopy -O binary /tmp/jal.elf /tmp/jal.bin
//   python3 -c "
//     import struct
//     d = open('/tmp/jal.bin','rb').read()
//     w = list(struct.unpack('<%dI' % (len(d)//4), d))
//     w += [0x00000013] * (512 - len(w))
//     open('jal.hex','w').write('\n'.join('%08x' % x for x in w) + '\n)"
//
// 运行（在 test/ 目录下，$readmemh 相对的是进程 cwd）:
//   iverilog -g2012 -o ../../build/jal.vvp jal-tb.v ../../cpu.v
//   vvp ../../build/jal.vvp            # 程序大小变化时用 +end=<字节数> 覆盖
//
// 用例: case0 jal前跳 / case1 jal链接值 / case2 jal后跳 / case3 jalr 0(x1)
//       case4 jalr 非零偏移 / case5 jalr链接值 / case6 call+ret 集成 / case7 长跳+408B
`timescale 1ns/1ps
module tb;
  reg clk = 1'b0, rst = 1'b1;
  wire [31:0] addr, wdata;
  wire [3:0]  bt_en;
  wire        valid;
  reg         ack = 1'b0;

  localparam MEMW = 512;
  reg [31:0] mem [0:MEMW-1];
  integer i;
  initial begin
    for (i = 0; i < MEMW; i = i + 1) mem[i] = 32'h00000013; // nop 填充
    $readmemh("jal.hex", mem);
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
     .req_rdata(mem[addr[10:2]]),
     .req_wdata(wdata), .req_bt_en(bt_en),
     .req_valid(valid), .req_ack(ack));

  always @(posedge clk) ack <= valid;

  always @(posedge clk)
    if (valid && ack) begin
      nfetch = nfetch + 1;
      if (ntrace < 400) begin
        ntrace = ntrace + 1;
        $display("[t=%0t] fetch pc=%0d instr=%h", $time, addr, mem[addr[10:2]]);
      end
      if (!end_seen && addr >= prog_bytes) begin
        end_seen = 1;
        reason   = "pc ran past program end => 结尾 jal 自旋没有被 taken";
        report;
        $finish;
      end
    end

  task report;
    begin
      $display("\n======== JAL/JALR 测试结果（%0s）========", reason);
      $display("total fetches = %0d, final pc = %0d", nfetch, addr);
      $display("---- 各用例（fail 标志 = 1 即失败）----");
      if (dut.regf[8]  === 32'h1) begin $display("case00 jal x0 前跳            -> FAIL: 没跳"); f=f+1; end
      if (dut.regf[9]  === 32'h1) begin $display("case01 jal x5 前跳+链接值      -> FAIL: 没跳或 x5 != 返回地址"); f=f+1; end
      if (dut.regf[10] === 32'h1) begin $display("case02 jal x0 后跳            -> FAIL: 没跳或落点错"); f=f+1; end
      if (dut.regf[11] === 32'h1) begin $display("case03 jalr x0,0(x1)          -> FAIL: 没跳"); f=f+1; end
      if (dut.regf[12] === 32'h1) begin $display("case04 jalr x0,8(x1) 非零偏移 -> FAIL: 目标算错"); f=f+1; end
      if (dut.regf[13] === 32'h1) begin $display("case05 jalr x5,0(x1) 链接值   -> FAIL: 没跳或 x5 != 返回地址"); f=f+1; end
      if (dut.regf[14] === 32'h1) begin $display("case06 jal 调用 + jalr 返回   -> FAIL: 链接未回写或没返回"); f=f+1; end
      if (dut.regf[15] === 32'h1) begin $display("case07 jal x0 长前跳 +408B    -> FAIL: 没跳"); f=f+1; end
      $display("---- 汇总 ----");
      $display("marker x20 = %0d (期望 8, 表示跑完全部用例)", dut.regf[20]);
      $display("失败用例数 = %0d / 8", f);
      if (f == 0 && dut.regf[20] === 32'd8)
        $display(">>> PASS: JAL/JALR 全部通过");
      else
        $display(">>> FAIL");
      $display("---- 寄存器现场 ----");
      for (i = 1; i < 32; i = i + 1)
        $display("x%0d = %h", i, dut.regf[i]);
    end
  endtask

  initial begin
    if (!$value$plusargs("end=%d", prog_bytes)) prog_bytes = 560;
    repeat (3) @(posedge clk);
    rst <= 1'b0;
    repeat (20000) @(posedge clk);
    reason = "timeout: pc 仍在程序内（自旋循环活着）";
    report;
    $finish;
  end
endmodule

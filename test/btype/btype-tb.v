// btype-tb.v — B-type branch 指令测试平台（配合 btype.S / btype.hex）
//
// 生成 hex（在 test/ 目录下执行，gcc 工具链，勿手编指令）:
//   riscv64-unknown-elf-gcc -march=rv32i -mabi=ilp32 -mno-relax -nostdlib -nostartfiles -static \
//     -Wl,-Ttext=0x0,-e,_start,--build-id=none,--no-relax -o /tmp/btype.elf btype.S
//   riscv64-unknown-elf-objcopy -O binary /tmp/btype.elf /tmp/btype.bin
//   python3 -c "import struct;d=open('/tmp/btype.bin','rb').read();w=list(struct.unpack('<%dI'%(len(d)//4),d));w+=[0x13]*(256-len(w)) if False else [0x00000013]*(256-len(w));open('btype.hex','w').write('\n'.join('%08x'%x for x in w))"
//
// 运行（在 test/ 目录下，$readmemh 相对的是进程 cwd）:
//   iverilog -g2012 -o ../../build/btype.vvp btype-tb.v ../../cpu.v ../../device/sram/sram_core.v ../../device/sram/sram.v
//   vvp ../../build/btype.vvp            # 程序大小变化时用 +end=<字节数> 覆盖
//
// 判定约定（btype.S）:
//   x8..x19 = case0..11 的 fail 标志(=1 即该用例失败, 从未写=通过)
//   x21     = case12 长跳转 fail 标志;  x20 = 13(用例总数 marker)
//   结尾为向后分支自旋: 活着 -> timeout 结束; 失效 -> pc 滑出程序末尾被抓获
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
    $readmemh("btype.hex", u_sram.core.mem, 0, 255);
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


  // 取指踪迹 + 越界检测（向后分支失效时程序会滑出末尾）
  always @(posedge clk)
    if (valid && ack) begin
      nfetch = nfetch + 1;
      if (ntrace < 400) begin
        ntrace = ntrace + 1;
        $display("[t=%0t] fetch pc=%0d instr=%h", $time, addr, u_sram.core.mem[addr[15:2]]);
      end
      if (!end_seen && addr >= prog_bytes) begin
        end_seen = 1;
        reason   = "pc ran past program end => 结尾向后分支没有被 taken";
        report;
        $finish;
      end
    end

  task report;
    begin
      $display("\n======== B-type 测试结果（%0s）========", reason);
      $display("total fetches = %0d, final pc = %0d", nfetch, addr);
      $display("---- 各用例（fail 标志 = 1 即失败）----");
      if (dut.regf[8]  === 32'h1) begin $display("case00 beq  (5,5)      exp=TAKEN      -> FAIL: 没跳"); f=f+1; end
      if (dut.regf[9]  === 32'h1) begin $display("case01 beq  (5,6)      exp=NOT-TAKEN  -> FAIL: 跳了"); f=f+1; end
      if (dut.regf[10] === 32'h1) begin $display("case02 bne  (5,6)      exp=TAKEN      -> FAIL: 没跳"); f=f+1; end
      if (dut.regf[11] === 32'h1) begin $display("case03 bne  (5,5)      exp=NOT-TAKEN  -> FAIL: 跳了"); f=f+1; end
      if (dut.regf[12] === 32'h1) begin $display("case04 blt  (-1,1)     exp=TAKEN      -> FAIL: 没跳"); f=f+1; end
      if (dut.regf[13] === 32'h1) begin $display("case05 blt  (1,-1)     exp=NOT-TAKEN  -> FAIL: 跳了"); f=f+1; end
      if (dut.regf[14] === 32'h1) begin $display("case06 bge  (-1,1)     exp=NOT-TAKEN  -> FAIL: 跳了"); f=f+1; end
      if (dut.regf[15] === 32'h1) begin $display("case07 bge  (1,-1)     exp=TAKEN      -> FAIL: 没跳"); f=f+1; end
      if (dut.regf[16] === 32'h1) begin $display("case08 bltu (ffffffff,1) exp=NOT-TAKEN-> FAIL: 跳了"); f=f+1; end
      if (dut.regf[17] === 32'h1) begin $display("case09 bltu (1,ffffffff) exp=TAKEN    -> FAIL: 没跳"); f=f+1; end
      if (dut.regf[18] === 32'h1) begin $display("case10 bgeu (ffffffff,1) exp=TAKEN    -> FAIL: 没跳"); f=f+1; end
      if (dut.regf[19] === 32'h1) begin $display("case11 bgeu (1,ffffffff) exp=NOT-TAKEN-> FAIL: 跳了"); f=f+1; end
      if (dut.regf[21] === 32'h1) begin $display("case12 beq  长跳+408B   exp=TAKEN      -> FAIL: 没跳"); f=f+1; end
      $display("---- 汇总 ----");
      $display("marker x20 = %0d (期望 13, 表示跑完全部用例)", dut.regf[20]);
      $display("失败用例数 = %0d / 13", f);
      if (f == 0 && dut.regf[20] === 32'd13)
        $display(">>> PASS: B-type 全部通过");
      else
        $display(">>> FAIL");
      $display("---- 寄存器现场 ----");
      for (i = 1; i < 32; i = i + 1)
        $display("x%0d = %h", i, dut.regf[i]);
    end
  endtask

  initial begin
    if (!$value$plusargs("end=%d", prog_bytes)) prog_bytes = 668;
    repeat (3) @(posedge clk);
    rst <= 1'b0;
    repeat (20000) @(posedge clk);
    reason = "timeout: pc 仍在程序内（自旋循环活着）";
    report;
    $finish;
  end
endmodule

// store-tb.v — store 指令测试平台（配合 store.S；判定约定见 store.S 头部）
//
// 生成 hex（在 test/store/ 目录下执行，gcc 工具链，勿手编指令；store.hex 属生成产物不入库）:
//   riscv64-unknown-elf-gcc -march=rv32i -mabi=ilp32 -mno-relax -nostdlib -nostartfiles -static \
//     -Wl,-Ttext=0x0,-e,_start,--build-id=none,--no-relax -o /tmp/store.elf store.S
//   riscv64-unknown-elf-objcopy -O binary /tmp/store.elf /tmp/store.bin
//   python3 -c "
//     import struct
//     d = open('/tmp/store.bin','rb').read()
//     w = list(struct.unpack('<%dI' % (len(d)//4), d))
//     w += [0x00000013] * (256 - len(w))
//     open('store.hex','w').write('\n'.join('%08x' % x for x in w) + '\n)"
//   ⚠ -mno-relax / --no-relax 必加（原因见 ../utype/NOTES.md）
//
// 运行（在 test/store/ 目录下，$readmemh 相对的是进程 cwd）:
//   iverilog -g2012 -o ../../build/store.vvp store-tb.v ../../cpu.v ../../device/sram/sram_core.v ../../device/sram/sram.v
//   vvp ../../build/store.vvp            # 程序大小变化时用 +end=<字节数> 覆盖
//
// 内存 = ../../device/sram/ 的虚拟 SRAM：写选通 valid && ack && bt_en!=0，
// 按 bt_en 字节道合并写入——写逻辑在 SRAM 模型内（bt_en 由 CPU 在 ma 级给出，非 ma 周期恒 0）
//
// 用例: case0 sw roundtrip / case1 sw 非零偏移 / case2-3 sb lane0/3
//       case4-5 sh lane0/1 / case6 背靠背双 sw / case7 sw x0
// 数据段各字地址(word index): dat_w=75, dat_w+4=76, dat_s0=77, dat_s3=78,
//                             dat_h0=79, dat_h1=80, dat_bb=81/82, dat_z=83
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
    $readmemh("store.hex", u_sram.core.mem, 0, 255);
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
        $display("[t=%0t] bus  pc=%0d addr=%h bt_en=%b wdata=%h",
                 $time, dut.pc, addr, bt_en, wdata);
      end
      // 越界检查用 dut.pc：store/load 的 req_addr 会短暂指向数据段
      if (!end_seen && dut.pc >= prog_bytes) begin
        end_seen = 1;
        reason   = "pc ran past program end => 结尾自旋没有被 taken";
        report;
        $finish;
      end
    end

  task report;
    begin
      $display("\n======== store 测试结果（%0s）========", reason);
      $display("total bus ops = %0d, final pc = %0d", nfetch, addr);
      $display("---- 各用例（fail 标志 = 1 即失败）----");
      if (dut.regf[8]  === 32'h1) begin $display("case00 sw roundtrip      -> FAIL"); f=f+1; end
      if (dut.regf[9]  === 32'h1) begin $display("case01 sw 4(x1) 非零偏移 -> FAIL"); f=f+1; end
      if (dut.regf[10] === 32'h1) begin $display("case02 sb lane0          -> FAIL: 期望 FFFFFF12"); f=f+1; end
      if (dut.regf[11] === 32'h1) begin $display("case03 sb lane3          -> FAIL: 期望 7FFFFFFF"); f=f+1; end
      if (dut.regf[12] === 32'h1) begin $display("case04 sh lane0          -> FAIL: 期望 FFFF0012"); f=f+1; end
      if (dut.regf[13] === 32'h1) begin $display("case05 sh lane1          -> FAIL: 期望 0012FFFF"); f=f+1; end
      if (dut.regf[14] === 32'h1) begin $display("case06 背靠背两条 sw     -> FAIL"); f=f+1; end
      if (dut.regf[15] === 32'h1) begin $display("case07 sw x0             -> FAIL"); f=f+1; end
      $display("---- 汇总 ----");
      $display("marker x20 = %0d (期望 8, 表示跑完全部用例)", dut.regf[20]);
      $display("失败用例数 = %0d / 8", f);
      if (f == 0 && dut.regf[20] === 32'd8)
        $display(">>> PASS: store 全部通过");
      else
        $display(">>> FAIL");
      $display("---- 寄存器现场 ----");
      for (i = 1; i < 32; i = i + 1)
        $display("x%0d = %h", i, dut.regf[i]);
      // 数据段现场：word index 见文件头注释
      $display("---- 数据段现场 ----");
      $display("dat_w  = %h (期望 00000123)", u_sram.core.mem[75]);
      $display("dat_w4 = %h (期望 00000456, case1 非零偏移)", u_sram.core.mem[76]);
      $display("dat_s0 = %h (期望 FFFFFF12)", u_sram.core.mem[77]);
      $display("dat_s3 = %h (期望 7FFFFFFF)", u_sram.core.mem[78]);
      $display("dat_h0 = %h (期望 FFFF0012)", u_sram.core.mem[79]);
      $display("dat_h1 = %h (期望 0012FFFF)", u_sram.core.mem[80]);
      $display("dat_bb = %h / %h (期望 00000001 / 00000002)", u_sram.core.mem[81], u_sram.core.mem[82]);
      $display("dat_z  = %h (期望 00000000)", u_sram.core.mem[83]);
    end
  endtask

  initial begin
    if (!$value$plusargs("end=%d", prog_bytes)) prog_bytes = 300;
    repeat (3) @(posedge clk);
    rst <= 1'b0;
    repeat (20000) @(posedge clk);
    reason = "timeout: pc 仍在程序内（自旋循环活着）";
    report;
    $finish;
  end
endmodule

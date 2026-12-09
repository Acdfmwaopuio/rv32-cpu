// alu-tb.v — R-type + I-type 运算指令测试平台（配合 alu.S；判定约定见 alu.S 头部）
//
// 生成 hex（仓库根目录执行，gcc 工具链，勿手编指令；alu.hex 属生成产物不入库）:
//   riscv64-unknown-elf-gcc -march=rv32i -mabi=ilp32 -mno-relax -nostdlib -nostartfiles -static \
//     -Wl,-Ttext=0x0,-e,_start,--build-id=none,--no-relax -o build/alu.elf test/alu/alu.S
//   riscv64-unknown-elf-objcopy -O binary build/alu.elf build/alu.bin
//   python3 -c "
//     import struct
//     d = open('build/alu.bin','rb').read()
//     w = list(struct.unpack('<%dI' % (len(d)//4), d))
//     w += [0x00000013] * (256 - len(w))
//     open('build/alu.hex','w').write('\n'.join('%08x' % x for x in w) + '\n)"
//   ⚠ -mno-relax / --no-relax 必加（原因见 ../utype/NOTES.md）
//
// 运行（仓库根目录，$readmemh 相对 cwd）:
//   iverilog -g2012 -o build/alu.vvp test/alu/alu-tb.v cpu.v \
//            device/sram/sram_core.v device/sram/sram.v
//   vvp build/alu.vvp            # 程序大小变化时用 +end=<字节数> 覆盖
//
// 用例: case0 ADDI冒烟(x0投毒/符号扩展/写后读) / case1 add/sub回卷
//       case2 R型逻辑 / case3 R型移位(srl/sra反例) / case4 slt/sltu反例
//       case5 I型逻辑 / case6 I型移位 / case7 slti/sltiu(立即数符号扩展)
//       case8 移位量取低5位 / case9 恒等式与取负
// 内存 = device/sram/ 的虚拟 SRAM（时序契约见其 NOTES.md）
`timescale 1ns/1ps
module tb;
  reg clk = 1'b0, rst = 1'b1;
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

  // 上电内容：nop 填充 + 程序 hex（层次化写入虚拟 SRAM）
  integer i;
  initial begin
    for (i = 0; i < 16384; i = i + 1) u_sram.core.mem[i] = 32'h00000013; // nop 填充
    $readmemh("build/alu.hex", u_sram.core.mem, 0, 255);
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
      $display("\n======== alu（rtype+itype）测试结果（%0s）========", reason);
      $display("total fetches = %0d, final pc = %0d", nfetch, addr);
      $display("---- 各用例（fail 标志 = 1 即失败）----");
      if (dut.regf[8]  === 32'h1) begin $display("case00 ADDI 冒烟(投毒/符号扩展) -> FAIL"); f=f+1; end
      if (dut.regf[9]  === 32'h1) begin $display("case01 add/sub 回卷              -> FAIL"); f=f+1; end
      if (dut.regf[10] === 32'h1) begin $display("case02 R型逻辑 xor/or/and        -> FAIL"); f=f+1; end
      if (dut.regf[11] === 32'h1) begin $display("case03 R型移位 sll/srl/sra       -> FAIL"); f=f+1; end
      if (dut.regf[12] === 32'h1) begin $display("case04 slt/sltu 有符号性         -> FAIL"); f=f+1; end
      if (dut.regf[13] === 32'h1) begin $display("case05 I型逻辑 xori/ori/andi     -> FAIL"); f=f+1; end
      if (dut.regf[14] === 32'h1) begin $display("case06 I型移位 slli/srli/srai    -> FAIL"); f=f+1; end
      if (dut.regf[15] === 32'h1) begin $display("case07 slti/sltiu                -> FAIL"); f=f+1; end
      if (dut.regf[16] === 32'h1) begin $display("case08 移位量取低5位             -> FAIL"); f=f+1; end
      if (dut.regf[17] === 32'h1) begin $display("case09 恒等式与取负              -> FAIL"); f=f+1; end
      $display("---- 汇总 ----");
      $display("marker x20 = %0d (期望 10, 表示跑完全部用例)", dut.regf[20]);
      $display("失败用例数 = %0d / 10", f);
      if (f == 0 && dut.regf[20] === 32'd10)
        $display(">>> PASS: alu（rtype+itype）全部通过");
      else
        $display(">>> FAIL");
      $display("---- 寄存器现场 ----");
      for (i = 1; i < 32; i = i + 1)
        $display("x%0d = %h", i, dut.regf[i]);
    end
  endtask

  initial begin
    $dumpfile("build/alu.vcd"); 
    $dumpvars(0);    
    if (!$value$plusargs("end=%d", prog_bytes)) prog_bytes = 552;
    repeat (3) @(posedge clk);
    rst <= 1'b0;
    repeat (20000) @(posedge clk);
    reason = "timeout: pc 仍在程序内（自旋循环活着）";
    report;
    $finish;
  end
endmodule

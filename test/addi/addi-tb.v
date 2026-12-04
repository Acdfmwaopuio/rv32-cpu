`timescale 1ns/1ps
module tb;
  reg clk = 1'b0, rst = 1'b1;
  wire [31:0] addr, wdata;
  wire [3:0]  bt_en;
  wire        valid;
  reg         ack = 1'b0;

  // 测试程序：5 条 ADDI
  reg [31:0] mem [0:15];
  initial begin
    mem[0] = 32'h00500093;  // addi x1, x0, 5    -> x1 = 5
    mem[1] = 32'h00108093;  // addi x1, x1, 1    -> x1 = 6   (写后读)
    mem[2] = 32'h00100013;  // addi x0, x0, 1  (注意: 0x...093 是 x1, 0x...013 才是 x0)    -> x0 必须仍是 0 (投毒)
    mem[3] = 32'h00700193;  // addi x3, x0, 7    -> x3 = 7   (若 x0 被污染会是 8)
    mem[4] = 32'hfff00113;  // addi x2, x0, -1   -> x2 = ffffffff (符号扩展)
  end

  always #5 clk = ~clk;

  rv32_cpu dut
    (.clk(clk), .rst(rst),
     .req_addr(addr),
     .req_rdata(mem[addr[5:2]]),
     .req_wdata(wdata), .req_bt_en(bt_en),
     .req_valid(valid), .req_ack(ack));

  always @(posedge clk) ack <= valid;   // 从端：应答慢一拍

  // 取指踪迹
  always @(posedge clk)
    if (valid && ack)
      $display("[t=%0t] fetch  pc=%0d  instr=%h", $time, addr, mem[addr[5:2]]);

  initial begin
    repeat (3) @(posedge clk);
    rst <= 1'b0;
    repeat (60) @(posedge clk);

    $display("-------- 结果 --------");
    $display("x1 = %h  (期望 00000006)", dut.regf[1]);
    $display("x2 = %h  (期望 ffffffff)", dut.regf[2]);
    $display("x3 = %h  (期望 00000007)", dut.regf[3]);

    if (dut.regf[1] === 32'h0000_0006 &&
        dut.regf[2] === 32'hffff_ffff &&
        dut.regf[3] === 32'h0000_0007)
      $display(">>> PASS: addi 跑通了");
    else
      $display(">>> FAIL");
    $finish;
  end
endmodule

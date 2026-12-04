module sram_core #(
    parameter AW = 14
) (
    input           clk,
    input           cs,
    input  [AW-1:0] addr,
    input  [31:0]   wdata,
    input  [3:0]    wren,
    output [31:0]   rdata
);

   reg [31:0] mem [0:(1<<AW)-1];
   reg [31:0] q;

   always @(posedge clk) begin
      if (cs) begin
         if (wren[0]) mem[addr][ 7: 0] <= wdata[ 7: 0];
         if (wren[1]) mem[addr][15: 8] <= wdata[15: 8];
         if (wren[2]) mem[addr][23:16] <= wdata[23:16];
         if (wren[3]) mem[addr][31:24] <= wdata[31:24];
         q <= mem[addr];
      end
   end

   assign rdata = q;

endmodule

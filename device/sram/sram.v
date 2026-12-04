module sram #(
    parameter WORDS = 16 * 1024
) (
    input           clk,
    input           req_valid,
    input  [31:0]   req_addr,
    input  [31:0]   req_wdata,
    input  [3:0]    req_bt_en,
    output          req_ack,
    output [31:0]   req_rdata
);

   localparam AW = $clog2(WORDS);

   sram_core #(.AW(AW)) core (
      .clk    (clk),
      .cs     (req_valid),
      .addr   (req_addr[AW+1:2]),
      .wdata  (req_wdata),
      .wren   (req_bt_en),
      .rdata  (req_rdata)
   );

   reg ack_r;
   always @(posedge clk) ack_r <= req_valid;
   assign req_ack = ack_r;

endmodule

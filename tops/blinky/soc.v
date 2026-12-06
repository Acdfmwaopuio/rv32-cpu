module rv32_soc
  ( clk, ex_rst, P0, P1 );
   input clk, ex_rst;
   inout [7:0] P0, P1;

   reg [2:0]   por = 7;
   always@(posedge clk) if(por != 0)por = por - 1;
   wire rst = ex_rst || por > 0;
   
   //mosi
   wire	       req_valid_w;
   wire [3:0]  req_bt_en_w;
   wire [31:0] req_addr_w, req_wdata_w;
   
   reg	       req_valid;
   reg [3:0]   req_bt_en;
   reg [31:0]  req_addr, req_wdata;
   
`define mosi_signals {req_valid, req_bt_en, req_addr, req_wdata}
   always@(posedge clk)
     if(rst) `mosi_signals <= 0;
     else `mosi_signals <= {req_valid_w, req_bt_en_w, req_addr_w, req_wdata_w};
   
   //miso
   reg [31:0]  req_rdata;
   wire [31:0] req_rdata_ch[1:0];
   reg	       req_ack;
   wire	       req_ack_ch[1:0];
   
   rv32_cpu cpu( .clk(clk), .rst(rst), .irq(1'b0),
		 .req_addr(req_addr_w), .req_wdata(req_wdata_w), .req_bt_en(req_bt_en_w),
		 .req_valid(req_valid_w), 
		 .req_ack(req_ack), .req_rdata(req_rdata) 
		 );

   localparam sram_mem_ch = 0, p0_ctrl_ch = 1;
   
   wire sram_mem_sel;
   localparam sram_capacity = 16*1024;
   sram  #(.WORDS(sram_capacity))
   sram_mem( .clk(clk), .rst(rst), 
	     .req_addr(req_addr), .req_wdata(req_wdata), .req_bt_en(req_bt_en),
	     .req_valid(sram_mem_sel && req_valid), 
	     .req_ack(req_ack_ch[sram_mem_ch]), .req_rdata(req_rdata_ch[sram_mem_ch])
	     );
   assign sram_mem_sel = req_addr >= 0 && req_addr < sram_capacity;

   wire p0_ctrl_sel;
   gpio_ctrl p0_ctrl( .clk(clk), .rst(rst), 
		      .req_addr(req_addr[0]), .req_wdata(req_wdata[7:0]), .req_bt_en(req_bt_en[0]),
		      .req_valid(p0_ctrl_sel && req_valid), 
		      .req_ack(req_ack_ch[p0_ctrl_ch]), .req_rdata(req_rdata_ch[p0_ctrl_ch][7:0]),
		      .pins(P0)
		      );
   assign p0_ctrl_sel = req_addr > sram_capacity && req_addr <= sram_capacity + 2;
   assign req_rdata_ch[p0_ctrl_ch][31:8] = 0;
   
`define assign_resp(ch) {req_rdata, req_ack} <= {req_rdata_ch[ch], req_ack_ch[ch]}
   always@(posedge clk) begin//response decode
     if(rst) {req_rdata, req_ack} <= 0; 
     else
       (* parallel_case *)
       case(1)
	 sram_mem_sel:  `assign_resp(sram_mem_ch);
	 p0_ctrl_sel:   `assign_resp(p0_ctrl_ch);
	 
	 default:       {req_rdata, req_ack} <= 0; 
       endcase // case (1)
      //to brake the double valid on one ack condiition
      if({req_valid, req_ack} == 2'b01) req_ack <= 0;
   end
endmodule

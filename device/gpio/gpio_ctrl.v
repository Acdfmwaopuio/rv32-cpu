module gpio_ctrl
  (clk, rst, pins, 
   req_valid, req_addr, req_wdata, req_bt_en, req_ack, req_rdata);
   input rst, clk;
   input req_valid;
   input [0:0]	req_addr;
   input [7:0]	req_wdata;
   input	req_bt_en;
   output reg	req_ack;
   output reg [7:0] req_rdata;
   
   inout [7:0]	    pins;
   
   reg [7:0]	    odr, idr;
   assign pins = odr;
   wire	       odr_sel = req_addr == 0, 
	       idr_sel = req_addr == 1;
   
   always@(posedge clk)
     if(rst) {odr, idr, req_ack, req_rdata} <= 0;
     else begin
	idr <= pins;
	if(req_valid)
	  case(1)
	    odr_sel: begin
	       req_ack <= 1;
	       req_rdata <= odr;
	       if(req_bt_en) odr <= req_wdata;
	    end
	    idr_sel: begin
	       req_ack <= 1;
	       req_rdata <= idr;
	    end
	    default:;
	  endcase // case (1)
	else req_ack <= 0;
     end
endmodule

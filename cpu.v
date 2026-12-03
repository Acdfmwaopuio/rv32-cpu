module rv32_cpu
  (
   input	 clk,rst,

   input [31:0]	 req_rdata,
   output [31:0] req_wdata,
   output [3:0]	 req_bt_en,
   output	 req_valid,
   input	 req_ack
   );


   //decode
   wire ir_we = 0; //todo
   reg [31:0] ir, imm;
   wire [6:0] opcode = ir[6:0], funct7 = ir[31:25];   
   wire [2:0] funct3 = ir[14:12];   
   wire [4:0] rd = ir[11:7], rs1 = ir[19:15], rs2 = ir[24:20];
   wire [31:0] itype_imm = $signed(ir[31:20]),
	       stype_imm = $signed({ir[31:25], ir[11:7]}),
	       btype_imm = $signed({ir[31], ir[7], ir[30:25], ir[11:8], 1'b0}),
	       utype_imm = {ir[31:12], 12'b0},
	       jtype_imm = $signed({ir[31], ir[19:12], ir[20], ir[30:21], 1'b0}),
	       ztype_imm = ir[19:15];
   wire [11:0] csr_addr = ir[31:20];
   
   wire is_rtype = opcode == 7'b0110011, is_itype = opcode == 7'b0010011,
	is_stype = opcode == 7'b0100011, is_btype = opcode == 7'b1100011,
	is_lui   = opcode == 7'b0110111, is_auipc = opcode == 7'b0010111,
	is_jalr  = opcode == 7'b1100111, is_jal   = opcode == 7'b1101111,
	is_sys   = opcode == 7'b1110011, is_load  = opcode == 7'b0000011;
   
   always@(*)
     case(1)
       is_itype, is_load, is_jalr: imm = itype_imm;
       is_stype: imm = stype_imm;
       is_btype: imm = btype_imm;
       is_lui, is_auipc: imm = utype_imm;
       is_jal: imm = jtype_imm;
       is_sys  : imm = ztype_imm;
       
       default: imm = 0;
     endcase
endmodule

module rv32_cpu
  (
   input	 clk,rst,

   input [31:0]	 req_rdata,
   output [31:0] req_addr, req_wdata,
   output [3:0]	 req_bt_en,
   output	 req_valid,
   input	 req_ack
   );
   reg [2:0] status;
   localparam stat_if = 0, stat_ex = 1, stat_wb = 2;
   always@(posedge clk)if(rst) status <= 0;
   else
     case(status)
       stat_if: if(req_ack) status <= status + 1;
       stat_ex: status <= status + 1;
       stat_wb: status <= stat_if;
       default: status <= 0;
     endcase
       
   //ifetch
   wire pc_en = status == stat_if && req_ack;
   reg [31:0] pc;
   always@(posedge clk)if(rst) pc <= 0;
   else if(pc_en) pc <= pc + 4;
   //decode
   wire ir_we = status == stat_if && req_ack; 
   reg [31:0] ir, imm;
   always@(posedge clk) if(rst) ir <= 0;
   else if(ir_we) ir <= req_rdata;
      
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

   //大类解码
   wire is_rtype = opcode == 7'b0110011, is_itype = opcode == 7'b0010011,
	is_stype = opcode == 7'b0100011, is_btype = opcode == 7'b1100011,
	is_lui   = opcode == 7'b0110111, is_auipc = opcode == 7'b0010111,
	is_jalr  = opcode == 7'b1100111, is_jal   = opcode == 7'b1101111,
	is_sys   = opcode == 7'b1110011, is_load  = opcode == 7'b0000011;
   //具体解码
   wire	is_addi = is_itype && funct3 == 0;   
   
   always@(*)
     case(1)
       is_itype, is_load, is_jalr: imm = itype_imm;
       is_stype: imm = stype_imm;
       is_btype: imm = btype_imm;
       is_lui, is_auipc: imm = utype_imm;
       is_jal: imm = jtype_imm;
       is_sys  : imm = ztype_imm;
       
       default: imm = 0;
     endcase // case (1)

   //exec
   //regf
   wire rf_we = status == stat_wb && is_itype && (rd != 0);
   reg [31:0] rf_wd, rf_rd1, rf_rd2;
   wire [4:0] rf_wa = rd, rf_ra1 = rs1, rf_ra2 = rs2;
   reg [31:0] regf [1:31];
   always@(posedge clk) if(rf_we) regf[rf_wa] <= rf_wd;
   always@(posedge clk) begin
      rf_rd1 <= rf_ra1 == 0 ? 0 : regf[rf_ra1];
      rf_rd2 <= rf_ra2 == 0 ? 0 : regf[rf_ra2];
   end
   //alu
   reg [31:0] alu_res;
   always@(*)
     case(1)
       is_addi:  alu_res = rf_rd1 + itype_imm;
       default:  alu_res = 0;
     endcase // case (1)
   
   //ma todo: now if only
   assign req_addr = pc;
   assign req_valid = status == stat_if;
   assign req_bt_en = 0;
   //wb todo
   always@(*)
     case(1)
       is_itype:  begin
	  rf_wd = alu_res;
       end
       
       default:  begin
	  rf_wd = 0;
       end
     endcase // case (1)
   
endmodule

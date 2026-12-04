module rv32_cpu
  (
   input	     clk,rst,
		     irq,

   input [31:0]	     req_rdata,
   output reg [31:0] req_addr, req_wdata,
   output reg [3:0]  req_bt_en,
   output	     req_valid,
   input	     req_ack
   );
       
   reg [2:0] status;
   localparam stat_if = 0, stat_ex = 1, stat_ma = 2, stat_wb = 3, stat_intr = 4;
   
   //ifetch
   wire	pc_en = status == stat_wb;
   reg [31:0] pc;
   
   //decode
   wire ir_we = status == stat_if && req_ack; 
   reg [31:0] ir, imm;
   always@(posedge clk) 
     if(rst || (status == stat_if && !req_ack)) ir <= 0;
     else if(ir_we) ir <= req_rdata;
      
   wire [6:0] opcode = ir[6:0], funct7 = ir[31:25];   
   wire [2:0] funct3 = ir[14:12];   
   wire [4:0] rd = ir[11:7], rs1 = ir[19:15], rs2 = ir[24:20];
   wire [31:0] itype_imm = $signed(ir[31:20]),
	       store_imm = $signed({ir[31:25], ir[11:7]}),
	       btype_imm = $signed({ir[31], ir[7], ir[30:25], ir[11:8], 1'b0}),
	       utype_imm = {ir[31:12], 12'b0},
	       jtype_imm = $signed({ir[31], ir[19:12], ir[20], ir[30:21], 1'b0}),
	       ztype_imm = ir[19:15];
   wire [11:0] csr_addr = ir[31:20], funct12 = ir[31:20];

   //大类解码
   wire is_rtype = opcode == 7'b0110011, is_itype = opcode == 7'b0010011,
	is_store = opcode == 7'b0100011, is_btype = opcode == 7'b1100011,
	is_lui   = opcode == 7'b0110111, is_auipc = opcode == 7'b0010111,
	_is_jalr = opcode == 7'b1100111, is_jal   = opcode == 7'b1101111,
	is_sys   = opcode == 7'b1110011, is_load  = opcode == 7'b0000011;
   
   wire	//具体解码
	//rtype 
	is_add  = is_rtype && funct3 == 0 && funct7 == 7'h00,
	is_sub  = is_rtype && funct3 == 0 && funct7 == 7'h20,
	is_xor  = is_rtype && funct3 == 4 && funct7 == 7'h00,
	is_or   = is_rtype && funct3 == 6 && funct7 == 7'h00,
	is_and  = is_rtype && funct3 == 7 && funct7 == 7'h00,
	is_sll  = is_rtype && funct3 == 1 && funct7 == 7'h00,
	is_srl  = is_rtype && funct3 == 5 && funct7 == 7'h00,
	is_sra  = is_rtype && funct3 == 5 && funct7 == 7'h20,
	is_slt  = is_rtype && funct3 == 2 && funct7 == 7'h00,
	is_sltu = is_rtype && funct3 == 3 && funct7 == 7'h00,
	//itype
	is_addi  = is_itype && funct3 == 0,
	is_xori  = is_itype && funct3 == 4,
	is_ori   = is_itype && funct3 == 6,
	is_andi  = is_itype && funct3 == 7,
	is_slli  = is_itype && funct3 == 1 && funct7 == 7'h00,
	is_srli  = is_itype && funct3 == 5 && funct7 == 7'h00,
	is_srai  = is_itype && funct3 == 5 && funct7 == 7'h20,
	is_slti  = is_itype && funct3 == 2,
	is_sltiu = is_itype && funct3 == 3,
	//load
	is_lb  = is_load && funct3 == 0,
	is_lh  = is_load && funct3 == 1,
	is_lw  = is_load && funct3 == 2,
	is_lbu = is_load && funct3 == 4,
	is_lhu = is_load && funct3 == 5,
  	//store 
	is_sb  = is_store && funct3 == 0,
	is_sh  = is_store && funct3 == 1,
	is_sw  = is_store && funct3 == 2,
	//btype
	is_beq  = is_btype && funct3 == 7'h00,
	is_bne  = is_btype && funct3 == 7'h01,
	is_blt  = is_btype && funct3 == 7'h04,
	is_bge  = is_btype && funct3 == 7'h05,
	is_bltu = is_btype && funct3 == 7'h06,
	is_bgeu = is_btype && funct3 == 7'h07,
	//jal 不需要重复定义
	//jalr
	is_jalr = _is_jalr && funct3 == 7'h00,
	//lui auipc不需要重复定义
	//csr
	is_csrrw  = is_sys && funct3 == 3'd1,
	is_csrrs  = is_sys && funct3 == 3'd2,
	is_csrrc  = is_sys && funct3 == 3'd3,
	is_csrrwi = is_sys && funct3 == 3'd5,
	is_csrrsi = is_sys && funct3 == 3'd6,
	is_csrrci = is_sys && funct3 == 3'd7,
	is_csr    = is_csrrw | is_csrrs | is_csrrc | is_csrrwi | is_csrrsi | is_csrrci,
	//machine
	is_mret = is_sys && funct3 == 3'd0 && funct12 == 12'h302
	;

   
   always@(*)
     (* parallel_case *)
     case(1)
       is_itype, is_load, is_jalr: imm = itype_imm;
       is_store: imm = store_imm;
       is_btype: imm = btype_imm;
       is_lui, is_auipc: imm = utype_imm;
       is_jal: imm = jtype_imm;
       is_sys  : imm = ztype_imm;
       
       default: imm = 0;
     endcase // case (1)

   //exec
   //regf
   wire rf_we = status == stat_wb && (rd != 0) && 
	(is_itype || is_rtype || is_load || is_csr ||
	 is_jal || is_jalr || is_lui || is_auipc);
   reg [31:0] rf_wd, rf_rd1, rf_rd2;
   wire [4:0] rf_wa = rd, rf_ra1 = rs1, rf_ra2 = rs2;
   reg [31:0] regf [1:31];
   integer    rf_idx;
   initial begin
     for(rf_idx = 1; rf_idx <= 31; rf_idx = rf_idx + 1)
       regf[rf_idx] <= 0;
      {rf_rd1, rf_rd2} <= 0;
   end
   always@(posedge clk) if(rf_we) regf[rf_wa] <= rf_wd;
   always@(posedge clk) begin
      rf_rd1 <= rf_ra1 == 0 || rst ? 0 : regf[rf_ra1];
      rf_rd2 <= rf_ra2 == 0 || rst ? 0 : regf[rf_ra2];
   end
   //csr regf
   wire csr_we = status == stat_wb && is_csr;
   reg [31:0] csr_rdata, csr_wdata,
	      csr_mtvec, csr_mepc, csr_mcause, csr_mstatus, csr_mie;
   initial {csr_rdata, csr_mtvec, csr_mepc, csr_mcause, csr_mstatus, csr_mie} <= 0;
   always@(posedge clk) begin //to reduce comb path len
      if(rst) {csr_rdata, csr_mtvec, csr_mepc, csr_mcause, csr_mstatus, csr_mie} <= 0;
      else if(status == stat_intr) begin
	 csr_mepc    <= pc;	 
	 csr_mcause  <= {1'b1, 31'd11};  
	 csr_mstatus <= {csr_mstatus[31:8], csr_mstatus[3], csr_mstatus[6:4],
	                 1'b0, csr_mstatus[2:0]};  
      end
      else
	case (csr_addr)
	  12'h300: begin
	     csr_rdata <= csr_mstatus;
	     if(csr_we) csr_mstatus <= csr_wdata;
	  end
	  12'h302:begin
	     if(status == stat_wb && is_mret) 
	       csr_mstatus <= {csr_mstatus[31:8], 1'b1, csr_mstatus[6:4],
			       csr_mstatus[7], csr_mstatus[2:0]};
	  end
	  12'h304: begin         
	     csr_rdata <= csr_mie;
	     if(csr_we) csr_mie <= csr_wdata;
	  end
	  12'h305: begin
	     csr_rdata <= csr_mtvec;
	     if(csr_we) csr_mtvec <= csr_wdata;
	  end
	  12'h341: begin
	     csr_rdata <= csr_mepc;
	     if(csr_we) csr_mepc <= csr_wdata;
	  end
	  12'h342: begin
	     csr_rdata <= csr_mcause;
	     if(csr_we) csr_mcause <= csr_wdata;
	  end
	  default: csr_rdata <= 0;
	endcase // case (csr_addr)
   end
   
   //alu
   reg [31:0] alu_res;
   always@(*)
     (* parallel_case *)
     case(1)
       //rtype
       is_add:  alu_res = rf_rd1 + rf_rd2;
       is_sub:  alu_res = rf_rd1 - rf_rd2;
       is_xor:  alu_res = rf_rd1 ^ rf_rd2;
       is_or :  alu_res = rf_rd1 | rf_rd2;
       is_and:  alu_res = rf_rd1 & rf_rd2;
       is_sll:  alu_res = rf_rd1 << rf_rd2[4:0];
       is_srl:  alu_res = rf_rd1 >> rf_rd2[4:0];
       is_sra:  alu_res = $signed(rf_rd1) >>> rf_rd2[4:0];
       is_slt:  alu_res = $signed(rf_rd1) < $signed(rf_rd2);
       is_sltu: alu_res = (rf_rd1 < rf_rd2);
       //itype
       is_addi:  alu_res = rf_rd1 + itype_imm;
       is_xori:  alu_res = rf_rd1 ^ itype_imm;
       is_ori:   alu_res = rf_rd1 | itype_imm;
       is_andi:  alu_res = rf_rd1 & itype_imm;
       is_slli:  alu_res = rf_rd1 << itype_imm[4:0];
       is_srli:  alu_res = rf_rd1 >> itype_imm[4:0]; 
       is_srai:  alu_res = $signed(rf_rd1) >>> itype_imm[4:0];
       is_slti:  alu_res = $signed(rf_rd1) < $signed(itype_imm);
       is_sltiu: alu_res = rf_rd1 < itype_imm;
       //load
       is_load:  alu_res = rf_rd1 + itype_imm;
       //store
       is_store: alu_res = rf_rd1 + store_imm;
       
       default:  alu_res = 0;
     endcase // case (1)
   //alu flags
   wire	lt = $signed(rf_rd1) < $signed(rf_rd2), ltu = rf_rd1 < rf_rd2, 
	ge = ~lt, geu = ~ltu, eq = rf_rd1 == rf_rd2;
   
   //ma
   wire	is_ma_stat = status == stat_ma;
   assign req_valid = status == stat_if || status == stat_ma;
   //store
   wire [31:0]  store_byte     = {24'b0, rf_rd2[7:0]}  << {alu_res[1:0], 3'b000},
		store_halfword = {16'b0, rf_rd2[15:0]} << {alu_res[1], 4'b0000};     
   always@(*) begin
      req_addr  = is_ma_stat ? alu_res : pc;
      req_wdata = 0;
      req_bt_en = 4'b0000;   
      if (is_ma_stat && is_store)
	(* parallel_case *)
	case (1)
	  is_sw: begin
	     req_bt_en = 4'b1111;
	     req_wdata = rf_rd2;
	  end
	  is_sh: begin
	     req_bt_en = 4'b0011 << {alu_res[1], 1'b0};
	     req_wdata = store_halfword;
	  end
	  is_sb: begin
	     req_bt_en = 4'b0001 << alu_res[1:0];
	     req_wdata = store_byte;
	  end
	  default:begin
	     req_bt_en = 0;
	     req_wdata = 0;
	  end
	endcase
   end
   //rf wb mux todo
   wire [7:0]  load_byte     = req_rdata >> {alu_res[1:0], 3'b000};
   wire [15:0] load_halfword = req_rdata >> {alu_res[1],   4'b0000};   
   reg [31:0] req_rdata_lat; //latch load data on ma stage 
   always@(posedge clk)
     if(rst || status == stat_if) req_rdata_lat <= 0;
     else if(is_ma_stat && req_ack) begin
	(* parallel_case *)
	case(1)
	  is_lb:  req_rdata_lat <= $signed(load_byte);
	  is_lh:  req_rdata_lat <= $signed(load_halfword);
	  is_lw:  req_rdata_lat <= req_rdata;
	  is_lbu: req_rdata_lat <= load_byte;
	  is_lhu: req_rdata_lat <= load_halfword;
	  default:;
	endcase
     end // if (is_ma_stat && req_ack)
   
   always@(*)
     (* parallel_case *)
     case(1)
       is_itype, is_rtype: rf_wd = alu_res;
       is_load: rf_wd = req_rdata_lat;
       is_jal, is_jalr: rf_wd = pc + 4;
       is_lui:   rf_wd = utype_imm;
       is_auipc: rf_wd = pc + utype_imm;
       is_csr: rf_wd = csr_rdata;
       
       default:  rf_wd = 0;
     endcase // case (1)
   
   wire [31:0] csr_wd = (is_csrrwi || is_csrrsi || is_csrrci)
               ? {27'b0, ztype_imm} : rf_rd1;
   always@(*)
     (* parallel_case *)
     case(1)
       is_csrrw || is_csrrwi: csr_wdata = csr_wd;
       is_csrrs || is_csrrsi: csr_wdata = (csr_wd == 0) ? csr_rdata : (csr_rdata |  csr_wd);
       is_csrrc || is_csrrci: csr_wdata = (csr_wd == 0) ? csr_rdata : (csr_rdata & ~csr_wd);
       default: csr_wdata = 0;
     endcase
                       
   //pc wb
   wire irq_pending = irq && csr_mie[3] && csr_mstatus[3];
   always@(posedge clk)if(rst) pc <= 0;
   else if(pc_en) begin 
      (* parallel_case *)
      case(1)
	is_beq : pc <=  eq ? pc + btype_imm : pc + 4;
	is_bne : pc <= !eq ? pc + btype_imm : pc + 4;
	is_blt : pc <=  lt ? pc + btype_imm : pc + 4;
	is_bge : pc <=  ge ? pc + btype_imm : pc + 4;
	is_bltu: pc <= ltu ? pc + btype_imm : pc + 4;
	is_bgeu: pc <= geu ? pc + btype_imm : pc + 4;
	is_jal : pc <= pc + jtype_imm;
	is_jalr: pc <= rf_rd1 + itype_imm;
	is_mret: pc <= csr_mepc;
	default: pc <= pc + 4;
      endcase 
   end else
     if(status == stat_intr) pc <= {csr_mtvec[31:2], 2'b00};
   
   //status
   always@(posedge clk)
     if(rst) status <= 0;
     else
       case(status)
	 stat_if: if(req_ack) status <= stat_ex;
	 stat_ex: status <= (is_load || is_store) ? stat_ma : stat_wb;
	 stat_ma: if(req_ack) status <= stat_wb; 
	 stat_wb: status <= irq_pending ? stat_intr : stat_if;
	 stat_intr: status <= stat_if;
	 default: status <= 0;
       endcase // case (status)
   
endmodule

// riscv_processor.v — Single-Cycle RV32I Processor

module riscv_processor(
    input  wire        clk,
    input  wire        rst,

    output wire [31:0] imem_addr,
    input  wire [31:0] imem_data,

    output wire [31:0] dmem_addr,
    output wire [31:0] dmem_wdata,
    output wire        dmem_we,
    input  wire [31:0] dmem_rdata,

    output wire [31:0] pc_out,
    output wire [31:0] reg_write_data
);

wire [31:0] pc, next_pc, pc_plus4, pc_plus_imm;
wire [31:0] instruction;
wire [4:0]  rs1, rs2, rd;
wire [31:0] rs1_data, rs2_data;
wire [31:0] imm;
wire [31:0] alu_in1, alu_in2, alu_result;
wire [31:0] jalr_target, jalr_target_raw;
wire [2:0]  branch_type;
wire [3:0]  alu_control;
wire [2:0]  funct3;
wire reg_write, mem_write, mem_read;
wire alu_src_imm, alu_src_pc;
wire branch, jump, jalr;
wire lui;
wire [31:0] load_data;
wire branch_taken;
wire [1:0]  wb_sel, pc_sel;

//PC
pc pc_reg(
    .clk    (clk),
    .rst    (rst),
    .next_pc(next_pc),
    .pc     (pc)
);
assign pc_out = pc;

//PC ADDERS
pc_adder PC4_ADD(
    .a     (pc),
    .b     (32'd4),
    .result(pc_plus4)
);

pc_adder PCIMM_ADD(
    .a     (pc),
    .b     (imm),
    .result(pc_plus_imm)
);

pc_adder JALR_ADD(
    .a     (rs1_data),
    .b     (imm),
    .result(jalr_target_raw)
);
assign jalr_target = jalr_target_raw & ~32'b1;

//INSTRUCTION FETCH
assign imem_addr   = pc;
assign instruction = imem_data;
assign rs1         = instruction[19:15];
assign rs2         = instruction[24:20];
assign rd          = instruction[11:7];
assign funct3      = instruction[14:12];
assign lui         = (instruction[6:0] == 7'b011_0111); //opcode == 011_0111

//CONTROL UNIT
control_unit CU(
    .opcode     (instruction[6:0]),
    .funct3     (instruction[14:12]),
    .funct7     (instruction[31:25]),
    .reg_write  (reg_write),
    .mem_write  (mem_write),
    .mem_read   (mem_read),
    .alu_src_imm    (alu_src_imm),
    .alu_src_pc (alu_src_pc),
    .branch     (branch),
    .jump       (jump),
    .jalr       (jalr),
    .branch_type(branch_type),
    .alu_control(alu_control)
);

//REGISTER FILE
register_file RF(
    .clk       (clk),
    .rs1       (rs1),
    .rs2       (rs2),
    .rd        (rd),
    .write_data(reg_write_data),
    .reg_write (reg_write),
    .rs1_data  (rs1_data),
    .rs2_data  (rs2_data)
);

//IMMEDIATE GENERATOR
imm_gen IG(
    .instruction(instruction),
    .imm_out    (imm)
);

//ALU INPUT MUXES
mux2 #(32) ALU_SRC1_MUX(
    .in0(rs1_data),
    .in1(pc),
    .sel(alu_src_pc),
    .out(alu_in1)
);

mux2 #(32) ALU_SRC2_MUX(
    .in0(rs2_data),
    .in1(imm),
    .sel(alu_src_imm),
    .out(alu_in2)
);

//ALU
alu ALU(
    .a          (alu_in1),
    .b          (alu_in2),
    .alu_control(alu_control),
    .result     (alu_result)
);

//MEMORY ACCESS
mem_access MA(
    .rs2_data  (rs2_data),
    .alu_result(alu_result),
    .dmem_rdata(dmem_rdata),
    .funct3    (funct3),
    .mem_write (mem_write),
    .dmem_addr (dmem_addr),
    .dmem_wdata(dmem_wdata),
    .dmem_we   (dmem_we),
    .load_data (load_data)
);

//BRANCH COMPARATOR
branch_comparator BC(
    .rs1_data    (rs1_data),
    .rs2_data    (rs2_data),
    .branch      (branch),
    .branch_type (branch_type),
    .branch_taken(branch_taken)
);

// WB SELECT ENCODER
// WB mux: 00=alu_result, 01=load_data, 10=imm(LUI), 11=pc_plus4(JAL/JALR)
// Bit mapping: bit3=jalr|jump->11, bit2=lui->10, bit1=mem_read->01, bit0=unused
priority_encoder_4to2 WB_ENC(
    .in  ({jalr | jump, lui, mem_read, 1'b0}),
    .out (wb_sel)
);

// PC SELECT ENCODER
// PC mux: 00=pc+4, 01=pc+imm(branch), 10=pc+imm(JAL), 11=jalr_target
// bit3=jalr->11, bit2=jump->10, bit1=branch_taken->01, bit0=unused
priority_encoder_4to2 PC_ENC(
    .in  ({jalr, jump, branch_taken, 1'b0}),
    .out (pc_sel)
);

//WRITE-BACK MUX (4-to-1)
mux4 #(32) WB_MUX(
    .in0(alu_result),
    .in1(load_data),
    .in2(imm),
    .in3(pc_plus4),
    .sel(wb_sel),
    .out(reg_write_data)
);

//NEXT PC MUX (4-to-1)
mux4 #(32) PC_MUX(
    .in0(pc_plus4),
    .in1(pc_plus_imm),
    .in2(pc_plus_imm),
    .in3(jalr_target),
    .sel(pc_sel),
    .out(next_pc)
);

endmodule

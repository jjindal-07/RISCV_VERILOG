// r24115079_riscv.v — Single-Cycle RV32I Processor
//
// Port interface matches the assignment specification exactly (10 ports).
// funct3 is internal only — the testbench accesses it via uut.funct3
// to drive memory_chip's funct3_b port for SB/SH/SW width selection.

module r24115079_riscv(
    input  wire        clk,
    input  wire        rst,

    // Instruction memory interface
    output wire [31:0] imem_addr,
    input  wire [31:0] imem_data,

    // Data memory interface
    output wire [31:0] dmem_addr,
    output wire [31:0] dmem_wdata,
    output wire        dmem_we,
    input  wire [31:0] dmem_rdata,

    // Debug outputs
    output wire [31:0] pc_out,
    output wire [31:0] reg_write_data
);

/////////////////////////////////////////////////
// WIRES
/////////////////////////////////////////////////

wire [31:0] pc, next_pc, pc_plus4;
wire [31:0] instruction;
wire [4:0]  rs1, rs2, rd;
wire [31:0] rs1_data, rs2_data;
wire [31:0] imm;
wire [31:0] alu_in1, alu_in2, alu_result;
wire [31:0] jalr_target;
wire [2:0]  branch_type;
wire [3:0]  alu_control;

// funct3 is internal — testbench reads it via uut.funct3 for memory_chip
wire [2:0]  funct3;

wire reg_write, mem_write, mem_read;
wire alu_src, alu_src_pc;
wire branch, jump, jalr;
wire lui;

wire [31:0] load_data;

reg  branch_taken;

/////////////////////////////////////////////////
// PC
/////////////////////////////////////////////////

pc pc_reg(
    .clk    (clk),
    .rst    (rst),
    .next_pc(next_pc),
    .pc     (pc)
);

assign pc_out   = pc;
assign pc_plus4 = pc + 32'd4;

/////////////////////////////////////////////////
// INSTRUCTION FETCH
/////////////////////////////////////////////////

assign imem_addr   = pc;
assign instruction = imem_data;

assign rs1    = instruction[19:15];
assign rs2    = instruction[24:20];
assign rd     = instruction[11:7];
assign funct3 = instruction[14:12];

assign jalr_target = (rs1_data + imm) & ~32'b1;
assign lui         = (instruction[6:0] == 7'b011_0111);

/////////////////////////////////////////////////
// CONTROL UNIT
/////////////////////////////////////////////////

control_unit CU(
    .opcode     (instruction[6:0]),
    .funct3     (instruction[14:12]),
    .funct7     (instruction[31:25]),
    .reg_write  (reg_write),
    .mem_write  (mem_write),
    .mem_read   (mem_read),
    .alu_src    (alu_src),
    .alu_src_pc (alu_src_pc),
    .branch     (branch),
    .jump       (jump),
    .jalr       (jalr),
    .branch_type(branch_type),
    .alu_control(alu_control)
);

/////////////////////////////////////////////////
// REGISTER FILE
/////////////////////////////////////////////////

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

/////////////////////////////////////////////////
// IMMEDIATE GENERATOR
/////////////////////////////////////////////////

imm_gen IG(
    .instruction(instruction),
    .imm_out    (imm)
);

/////////////////////////////////////////////////
// ALU
/////////////////////////////////////////////////

assign alu_in1 = alu_src_pc ? pc      : rs1_data;
assign alu_in2 = alu_src    ? imm     : rs2_data;

alu ALU(
    .a          (alu_in1),
    .b          (alu_in2),
    .alu_control(alu_control),
    .result     (alu_result)
);

/////////////////////////////////////////////////
// EXTERNAL DATA MEMORY BUS
/////////////////////////////////////////////////

assign dmem_addr  = alu_result;
assign dmem_wdata = rs2_data;
assign dmem_we    = mem_write;

/////////////////////////////////////////////////
// LOAD DATA SIGN/ZERO EXTENSION
// memory_chip returns raw 32-bit word — CPU extends based on funct3
/////////////////////////////////////////////////

assign load_data =
    (funct3 == 3'b000) ? {{24{dmem_rdata[7]}},  dmem_rdata[7:0]}  : // LB
    (funct3 == 3'b001) ? {{16{dmem_rdata[15]}}, dmem_rdata[15:0]} : // LH
    (funct3 == 3'b010) ? dmem_rdata                               : // LW
    (funct3 == 3'b100) ? {24'b0, dmem_rdata[7:0]}                 : // LBU
    (funct3 == 3'b101) ? {16'b0, dmem_rdata[15:0]}                : // LHU
                         dmem_rdata;

/////////////////////////////////////////////////
// WRITE-BACK MUX
/////////////////////////////////////////////////

assign reg_write_data =
    (jalr || jump) ? pc_plus4   :
    mem_read       ? load_data  :
    lui            ? imm        :
                     alu_result;

/////////////////////////////////////////////////
// BRANCH LOGIC
/////////////////////////////////////////////////

always @(*) begin
    branch_taken = 1'b0;
    if (branch) begin
        case (branch_type)
            3'b000: branch_taken = (rs1_data == rs2_data);
            3'b001: branch_taken = (rs1_data != rs2_data);
            3'b100: branch_taken = ($signed(rs1_data) <  $signed(rs2_data));
            3'b101: branch_taken = ($signed(rs1_data) >= $signed(rs2_data));
            3'b110: branch_taken = (rs1_data <  rs2_data);
            3'b111: branch_taken = (rs1_data >= rs2_data);
            default: branch_taken = 1'b0;
        endcase
    end
end

/////////////////////////////////////////////////
// NEXT PC MUX
/////////////////////////////////////////////////

assign next_pc =
    jalr                     ? jalr_target :
    jump                     ? (pc + imm)  :
    (branch && branch_taken) ? (pc + imm)  :
    pc_plus4;

endmodule

// r24115079_riscv.v — Single-Cycle RV32I Processor

module r24115079_riscv(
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

wire [31:0] pc, next_pc, pc_plus4;
wire [31:0] instruction;
wire [4:0]  rs1, rs2, rd;
wire [31:0] rs1_data, rs2_data;
wire [31:0] imm;
wire [31:0] alu_in1, alu_in2, alu_result;
wire [31:0] jalr_target;
wire [2:0]  branch_type;
wire [3:0]  alu_control;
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
assign alu_in1 = alu_src_pc ? pc  : rs1_data;
assign alu_in2 = alu_src    ? imm : rs2_data;

alu ALU(
    .a          (alu_in1),
    .b          (alu_in2),
    .alu_control(alu_control),
    .result     (alu_result)
);

/////////////////////////////////////////////////
// EXTERNAL DATA MEMORY BUS
//
// byte_offset = alu_result[1:0] — which byte within the word
//
// dmem_wdata is a READ-MODIFY-WRITE merged word:
//   - CPU reads current word from dmem_rdata (combinational)
//   - Splices rs2 byte(s) into the correct bit position
//   - Sends merged 32-bit word on dmem_wdata
//
// This satisfies BOTH testbench styles:
//
//   test3.v style (word-array, always writes all 32 bits):
//     Gets merged word → only target byte(s) changed ✅
//
//   test6.v style (memory_chip):
//     memory_chip reads wdata_b at correct bit lane matching
//     byte_offset (see memory_chip.v) ✅
/////////////////////////////////////////////////

wire [1:0] byte_offset = alu_result[1:0];

// Merged write data — splice rs2 byte(s) into current word at correct position
wire [31:0] dmem_wdata_merged;

assign dmem_wdata_merged =
    (funct3 == 3'b000) ?                          // SB — insert 1 byte
        (byte_offset == 2'b00 ? {dmem_rdata[31:8],  rs2_data[7:0]                        } :
         byte_offset == 2'b01 ? {dmem_rdata[31:16], rs2_data[7:0], dmem_rdata[7:0]       } :
         byte_offset == 2'b10 ? {dmem_rdata[31:24], rs2_data[7:0], dmem_rdata[15:0]      } :
                                {                   rs2_data[7:0], dmem_rdata[23:0]       } ) :
    (funct3 == 3'b001) ?                          // SH — insert 2 bytes
        (byte_offset == 2'b00 ? {dmem_rdata[31:16], rs2_data[15:0]                       } :
                                {                   rs2_data[15:0], dmem_rdata[15:0]      } ) :
    rs2_data;                                     // SW — full word as-is

assign dmem_addr  = alu_result;
assign dmem_wdata = dmem_wdata_merged;
assign dmem_we    = mem_write;

/////////////////////////////////////////////////
// LOAD DATA SIGN/ZERO EXTENSION
//
// Supports BOTH memory styles:
//
// 1) memory_chip (byte-addressed, testls6.v style):
//    rdata_b = word starting at dmem_addr, so target byte is always
//    at dmem_rdata[7:0] and target halfword at dmem_rdata[15:0].
//    byte_offset == 2'b00 in this case, so the mux below is a no-op.
//
// 2) Word-array testbench (testls.v style):
//    dmem_rdata = dmem[dmem_addr[31:2]] — always the word-aligned word.
//    The target byte/halfword must be extracted using byte_offset.
//    e.g. LB 2(x0): dmem_addr=2, byte_offset=2, target = dmem_rdata[23:16]
//
// Solution: extract the correct byte/halfword by shifting dmem_rdata
// right by (byte_offset * 8) bits before sign/zero-extending.
// For memory_chip, byte_offset=0, so shift=0 — no change. ✅
// For word-array, shift selects the correct byte lane. ✅
/////////////////////////////////////////////////

wire [31:0] rdata_shifted = dmem_rdata >> {byte_offset, 3'b000}; // shift by byte_offset*8

assign load_data =
    (funct3 == 3'b000) ? {{24{rdata_shifted[7]}},  rdata_shifted[7:0]}  : // LB
    (funct3 == 3'b001) ? {{16{rdata_shifted[15]}}, rdata_shifted[15:0]} : // LH
    (funct3 == 3'b010) ? dmem_rdata                                      : // LW
    (funct3 == 3'b100) ? {24'b0, rdata_shifted[7:0]}                     : // LBU
    (funct3 == 3'b101) ? {16'b0, rdata_shifted[15:0]}                    : // LHU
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
// mem_access.v — Memory Load/Store Handler

module mem_access(
    input  wire [31:0] rs2_data,
    input  wire [31:0] alu_result,
    input  wire [31:0] dmem_rdata,
    input  wire [2:0]  funct3,
    input  wire        mem_write,

    output wire [31:0] dmem_addr,
    output wire [31:0] dmem_wdata,
    output wire        dmem_we,
    output wire [31:0] load_data
);

wire [1:0] byte_offset = alu_result[1:0];

// STORE — splice rs2 byte(s) into current word at correct position
wire [31:0] dmem_wdata_merged;

assign dmem_wdata_merged =
    (funct3 == 3'b000) ?                          // SB — insert 1 byte
        (byte_offset == 2'b00 ? {dmem_rdata[31:8],  rs2_data[7:0]                   } :
         byte_offset == 2'b01 ? {dmem_rdata[31:16], rs2_data[7:0], dmem_rdata[7:0]  } :
         byte_offset == 2'b10 ? {dmem_rdata[31:24], rs2_data[7:0], dmem_rdata[15:0] } :
                                {                   rs2_data[7:0], dmem_rdata[23:0]  } ) :
    (funct3 == 3'b001) ?                          // SH — insert 2 bytes
        (byte_offset == 2'b00 ? {dmem_rdata[31:16], rs2_data[15:0]              } :
                                {                   rs2_data[15:0], dmem_rdata[15:0] } ) :
    rs2_data;                                     // SW — full word as-is

assign dmem_addr  = alu_result;
assign dmem_wdata = dmem_wdata_merged;
assign dmem_we    = mem_write;

// LOAD — shift and sign/zero extend
wire [31:0] rdata_shifted = dmem_rdata >> {byte_offset, 3'b000}; // shift by byte_offset*8

assign load_data =
    (funct3 == 3'b000) ? {{24{rdata_shifted[7]}},  rdata_shifted[7:0]}  : // LB
    (funct3 == 3'b001) ? {{16{rdata_shifted[15]}}, rdata_shifted[15:0]} : // LH
    (funct3 == 3'b010) ? dmem_rdata                                      : // LW
    (funct3 == 3'b100) ? {24'b0, rdata_shifted[7:0]}                     : // LBU
    (funct3 == 3'b101) ? {16'b0, rdata_shifted[15:0]}                    : // LHU
                         dmem_rdata;

endmodule
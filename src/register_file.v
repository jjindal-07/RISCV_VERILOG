// register_file.v — 32 x 32-bit Register File
//
// Change from academic version:
//   sp (x2) updated from 0x2000 to 0x4000 because memory_chip is now
//   16 KB (0x0000–0x3FFF) and the stack must start at the very top.

module register_file(
    input             clk,
    input      [4:0]  rs1,
    input      [4:0]  rs2,
    input      [4:0]  rd,
    input      [31:0] write_data,
    input             reg_write,
    output     [31:0] rs1_data,
    output     [31:0] rs2_data
);

reg [31:0] regs [0:31];

integer i;
initial begin
    for (i = 0; i < 32; i = i + 1)
        regs[i] = 32'b0;
    regs[2] = 32'h0000_4000;   // sp = top of 16 KB memory_chip
end

assign rs1_data = regs[rs1];
assign rs2_data = regs[rs2];

always @(posedge clk) begin
    if (reg_write && rd != 5'b0)
        regs[rd] <= write_data;
end

endmodule
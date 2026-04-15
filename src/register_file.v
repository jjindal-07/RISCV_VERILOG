`timescale 1ns / 1ps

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

    // Combinational read: x0 is always 0
    assign rs1_data = (rs1 == 5'b0) ? 32'b0 : regs[rs1];
    assign rs2_data = (rs2 == 5'b0) ? 32'b0 : regs[rs2];

    integer i;
    initial begin
        for (i = 0; i < 32; i = i + 1)
            regs[i] = 32'b0;
        regs[2] = 32'h0000_1000; // Initialize Stack Pointer
    end

    always @(posedge clk) begin
        if (reg_write && rd != 5'b0)
            regs[rd] <= write_data;
    end

endmodule
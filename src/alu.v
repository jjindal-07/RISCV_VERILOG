// alu.v  —  Arithmetic Logic Unit
// No functional changes needed. All 10 RV32I ALU operations are correct.
// Note: zero and lt outputs are kept for potential future use but are not
//       consumed by r24115079_riscv.v (branch logic uses register values directly).

module alu(
    input      [31:0] a,
    input      [31:0] b,
    input      [3:0]  alu_control,
    output reg [31:0] result,
    output            zero,
    output            lt
);

always @(*) begin
    case(alu_control)
        4'b0000: result = a + b;                          // ADD / ADDI / AUIPC / load/store addr
        4'b0001: result = a - b;                          // SUB
        4'b0010: result = a & b;                          // AND / ANDI
        4'b0011: result = a | b;                          // OR  / ORI
        4'b0100: result = a ^ b;                          // XOR / XORI
        4'b0101: result = a << b[4:0];                    // SLL / SLLI
        4'b0110: result = a >> b[4:0];                    // SRL / SRLI
        4'b0111: result = $signed(a) >>> b[4:0];          // SRA / SRAI  (msb-extends)
        4'b1000: result = ($signed(a) < $signed(b))       // SLT / SLTI
                          ? 32'd1 : 32'd0;
        4'b1001: result = (a < b)                         // SLTU / SLTIU  (zero-extends)
                          ? 32'd1 : 32'd0;
        default: result = 32'b0;
    endcase
end

assign zero = (result == 32'b0);
assign lt   = ($signed(a) < $signed(b));

endmodule
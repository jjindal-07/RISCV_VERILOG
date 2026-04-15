// pc_adder.v — Dedicated Adder for PC Arithmetic

module pc_adder(
    input  wire [31:0] a,
    input  wire [31:0] b,
    output wire [31:0] result
);

assign result = a + b;

endmodule
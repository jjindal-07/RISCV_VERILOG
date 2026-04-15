// 4-to-1 mux built from three mux2 instances
// sel: 2-bit — 00->in0, 01->in1, 10->in2, 11->in3
module mux4 #(parameter WIDTH = 32)(
    input  wire [WIDTH-1:0] in0,
    input  wire [WIDTH-1:0] in1,
    input  wire [WIDTH-1:0] in2,
    input  wire [WIDTH-1:0] in3,
    input  wire [1:0]       sel,
    output wire [WIDTH-1:0] out
);

wire [WIDTH-1:0] lo, hi;

mux2 #(WIDTH) M_LO (.in0(in0), .in1(in1), .sel(sel[0]), .out(lo));
mux2 #(WIDTH) M_HI (.in0(in2), .in1(in3), .sel(sel[0]), .out(hi));
mux2 #(WIDTH) M_OUT(.in0(lo),  .in1(hi),  .sel(sel[1]), .out(out));

endmodule
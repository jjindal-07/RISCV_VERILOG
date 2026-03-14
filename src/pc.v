// pc.v  —  Program Counter
// No changes needed. Resets to 0 on rst, advances to next_pc on posedge clk.

module pc(
    input             clk,
    input             rst,
    input      [31:0] next_pc,
    output reg [31:0] pc
);

always @(posedge clk or posedge rst) begin
    if (rst)
        pc <= 32'b0;
    else
        pc <= next_pc;
end

endmodule
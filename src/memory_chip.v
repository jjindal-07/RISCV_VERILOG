module memory_chip (
    input  wire        clk,

    // Port A — instruction fetch (combinational, word-aligned read)
    input  wire [31:0] addr_a,
    output wire [31:0] data_a,

    // Port B — data read/write
    input  wire [31:0] addr_b,
    input  wire [31:0] wdata_b,  // processor supplies pre-merged word
    input  wire        we_b,
    output wire [31:0] rdata_b   // always returns full aligned 32-bit word
);

reg [7:0] mem [0:16383];

integer init_i;
initial begin
    for (init_i = 0; init_i < 16384; init_i = init_i + 1)
        mem[init_i] = 8'h00;
end

// Port A — combinational instruction read (word-aligned)
assign data_a = { mem[addr_a+3], mem[addr_a+2],
                  mem[addr_a+1], mem[addr_a]   };

// Port B — synchronous write (always full 32-bit word)
wire [31:0] addr_b_aligned = {addr_b[31:2], 2'b00};

always @(posedge clk) begin
    if (we_b) begin
        mem[addr_b_aligned]   <= wdata_b[7:0];
        mem[addr_b_aligned+1] <= wdata_b[15:8];
        mem[addr_b_aligned+2] <= wdata_b[23:16];
        mem[addr_b_aligned+3] <= wdata_b[31:24];
    end
end

// Port B — combinational read (always full aligned 32-bit word)
assign rdata_b = { mem[addr_b_aligned+3], mem[addr_b_aligned+2],
                   mem[addr_b_aligned+1], mem[addr_b_aligned]   };

endmodule
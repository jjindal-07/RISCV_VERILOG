// memory_chip.v — Unified Dual-Port Memory (16 KB)
//
// Models a real SRAM chip sitting outside the CPU on the board.
// Both instruction fetch and data load/store share ONE physical array
// (von Neumann architecture — same as microcontrollers, small SoCs).
//
// Memory map (16 KB = 0x0000 to 0x3FFF):
//   0x0000 – 0x0FFF   Program  (instructions, loaded by testbench)
//   0x1000 – 0x1FFF   Data     (results, variables)
//   0x2000 – 0x3FFF   Stack    (grows downward from sp = 0x4000)
//
// PORT A — Instruction fetch (read-only, combinational, always-on)
//   CPU sends a byte address; chip returns the 32-bit word.
//
// PORT B — Data read / write
//   Writes : synchronous on posedge clk. funct3_b selects width.
//   Reads  : combinational, returns RAW 32-bit word.
//            Sign/zero extension is done inside the CPU, not here.
//            Real RAM chips always return raw bits; the CPU decides
//            how to interpret them (LB vs LBU vs LH etc).

module memory_chip (
    input  wire        clk,

    // Port A — instruction fetch
    input  wire [31:0] addr_a,
    output wire [31:0] data_a,

    // Port B — data read/write
    input  wire [31:0] addr_b,
    input  wire [31:0] wdata_b,
    input  wire        we_b,
    input  wire [2:0]  funct3_b,
    output wire [31:0] rdata_b
);

reg [7:0] mem [0:16383];

integer init_i;
initial begin
    for (init_i = 0; init_i < 16384; init_i = init_i + 1)
        mem[init_i] = 8'h00;
end

// Port A — combinational instruction read
assign data_a = { mem[addr_a+3], mem[addr_a+2],
                  mem[addr_a+1], mem[addr_a]   };

// Port B — synchronous write (SB / SH / SW)
always @(posedge clk) begin
    if (we_b) begin
        case (funct3_b)
            3'b000: mem[addr_b]                                           <= wdata_b[7:0];
            3'b001: {mem[addr_b+1], mem[addr_b]}                         <= wdata_b[15:0];
            3'b010: {mem[addr_b+3], mem[addr_b+2],
                     mem[addr_b+1], mem[addr_b]}                         <= wdata_b;
        endcase
    end
end

// Port B — combinational read, always returns raw 32-bit word
assign rdata_b = { mem[addr_b+3], mem[addr_b+2],
                   mem[addr_b+1], mem[addr_b]   };

endmodule
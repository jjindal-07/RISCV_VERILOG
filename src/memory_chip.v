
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

// Port B — synchronous write

wire [31:0] addr_b_aligned = {addr_b[31:2], 2'b00};
wire [1:0] boff = addr_b[1:0];

always @(posedge clk) begin
    if (we_b) begin
        case (funct3_b)
            3'b000: begin // SB — write 1 byte, extracted from merged word's correct lane
                case (boff)
                    2'b00: mem[addr_b_aligned]   <= wdata_b[7:0];
                    2'b01: mem[addr_b_aligned+1] <= wdata_b[15:8];
                    2'b10: mem[addr_b_aligned+2] <= wdata_b[23:16];
                    2'b11: mem[addr_b_aligned+3] <= wdata_b[31:24];
                endcase
            end
            3'b001: begin // SH — write 2 bytes
                case (boff)
                    2'b00: begin
                        mem[addr_b_aligned]   <= wdata_b[7:0];
                        mem[addr_b_aligned+1] <= wdata_b[15:8];
                    end
                    2'b10: begin
                        mem[addr_b_aligned+2] <= wdata_b[23:16];
                        mem[addr_b_aligned+3] <= wdata_b[31:24];
                    end
                    default: begin
                    end
                endcase
            end
            3'b010: begin // SW — write 4 bytes
                mem[addr_b_aligned]   <= wdata_b[7:0];
                mem[addr_b_aligned+1] <= wdata_b[15:8];
                mem[addr_b_aligned+2] <= wdata_b[23:16];
                mem[addr_b_aligned+3] <= wdata_b[31:24];
            end
        endcase
    end
end

// Port B — combinational read

assign rdata_b = { mem[addr_b_aligned+3], mem[addr_b_aligned+2],
                   mem[addr_b_aligned+1], mem[addr_b_aligned]   };

endmodule
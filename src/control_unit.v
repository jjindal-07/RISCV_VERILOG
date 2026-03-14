// control_unit.v  —  Main Decoder
//
// FIX 1 (Issue 3 — JALR): Added dedicated 'jalr' output.
//   Previously, JALR set jump=1. This made the next_pc mux in
//   r24115079_riscv.v work only because jalr was checked before jump
//   in the ternary chain — a fragile accident. Now:
//     JAL  → jump=1, jalr=0
//     JALR → jump=0, jalr=1   (mutually exclusive, unambiguous)
//
// FIX 2 (Issue 4 — SRAI): Changed SRAI detection from 'else' (any
//   funct7 != 0) to an explicit check for funct7 == 0b0100000.
//   A malformed shift with garbage funct7 now suppresses the register
//   write instead of silently executing SRAI.
//
// FIX 3 (Issue 5 — R-type default): The inner case({funct7,funct3})
//   now has a default that clears reg_write. Previously, an unknown
//   funct7/funct3 combination would still write rs1+rs2 into rd
//   because reg_write was set to 1 before the inner case.

module control_unit(
    input      [6:0] opcode,
    input      [2:0] funct3,
    input      [6:0] funct7,

    output reg       reg_write,
    output reg       mem_write,
    output reg       mem_read,
    output reg       alu_src,
    output reg       branch,
    output reg       jump,
    output reg       jalr,        // FIX 1: new dedicated JALR signal

    output reg [2:0] branch_type,
    output reg [3:0] alu_control,
    output reg       alu_src_pc
);

always @(*) begin

    // Safe defaults — all signals deasserted
    reg_write   = 1'b0;
    mem_write   = 1'b0;
    mem_read    = 1'b0;
    alu_src     = 1'b0;
    branch      = 1'b0;
    jump        = 1'b0;
    jalr        = 1'b0;
    branch_type = 3'b000;
    alu_control = 4'b0000;
    alu_src_pc  = 1'b0;

    case (opcode)

        //----------------------------------------------------------
        // R-TYPE  (ADD SUB XOR OR AND SLL SRL SRA SLT SLTU)
        //----------------------------------------------------------
        7'b0110011: begin
            reg_write = 1'b1;
            case ({funct7, funct3})
                10'b000_0000_000: alu_control = 4'b0000; // ADD
                10'b010_0000_000: alu_control = 4'b0001; // SUB
                10'b000_0000_100: alu_control = 4'b0100; // XOR
                10'b000_0000_110: alu_control = 4'b0011; // OR
                10'b000_0000_111: alu_control = 4'b0010; // AND
                10'b000_0000_001: alu_control = 4'b0101; // SLL
                10'b000_0000_101: alu_control = 4'b0110; // SRL
                10'b010_0000_101: alu_control = 4'b0111; // SRA
                10'b000_0000_010: alu_control = 4'b1000; // SLT
                10'b000_0000_011: alu_control = 4'b1001; // SLTU
                // FIX 3: unknown encoding — do NOT write register
                default: reg_write = 1'b0;
            endcase
        end

        //----------------------------------------------------------
        // I-TYPE ALU  (ADDI XORI ORI ANDI SLTI SLTIU SLLI SRLI SRAI)
        //----------------------------------------------------------
        7'b0010011: begin
            reg_write = 1'b1;
            alu_src   = 1'b1;
            case (funct3)
                3'b000: alu_control = 4'b0000; // ADDI
                3'b100: alu_control = 4'b0100; // XORI
                3'b110: alu_control = 4'b0011; // ORI
                3'b111: alu_control = 4'b0010; // ANDI
                3'b010: alu_control = 4'b1000; // SLTI
                3'b011: alu_control = 4'b1001; // SLTIU
                3'b001: alu_control = 4'b0101; // SLLI
                3'b101: begin
                    // FIX 2: explicit funct7 check instead of 'else'
                    if      (funct7 == 7'b000_0000) alu_control = 4'b0110; // SRLI
                    else if (funct7 == 7'b010_0000) alu_control = 4'b0111; // SRAI
                    else begin
                        // Malformed encoding — suppress write
                        reg_write   = 1'b0;
                        alu_control = 4'b0000;
                    end
                end
            endcase
        end

        //----------------------------------------------------------
        // LOAD  (LB LH LW LBU LHU)
        //----------------------------------------------------------
        7'b0000011: begin
            reg_write   = 1'b1;
            mem_read    = 1'b1;
            alu_src     = 1'b1;
            alu_control = 4'b0000; // addr = rs1 + imm
        end

        //----------------------------------------------------------
        // STORE  (SB SH SW)
        //----------------------------------------------------------
        7'b0100011: begin
            mem_write   = 1'b1;
            alu_src     = 1'b1;
            alu_control = 4'b0000; // addr = rs1 + imm
        end

        //----------------------------------------------------------
        // BRANCH  (BEQ BNE BLT BGE BLTU BGEU)
        //----------------------------------------------------------
        7'b1100011: begin
            branch      = 1'b1;
            branch_type = funct3;
            alu_control = 4'b0001; // SUB (conventionally set, result unused)
        end

        //----------------------------------------------------------
        // JAL
        //----------------------------------------------------------
        7'b1101111: begin
            jump      = 1'b1;  // PC = PC + J-imm
            reg_write = 1'b1;  // rd = PC+4
        end

        //----------------------------------------------------------
        // JALR  — FIX 1: uses jalr=1, NOT jump=1
        //----------------------------------------------------------
        7'b1100111: begin
            jalr      = 1'b1;  // PC = (rs1 + I-imm) & ~1
            reg_write = 1'b1;  // rd = PC+4
            alu_src   = 1'b1;
        end

        //----------------------------------------------------------
        // LUI
        //----------------------------------------------------------
        7'b0110111: begin
            reg_write = 1'b1;  // rd = U-imm  (writeback mux selects imm)
        end

        //----------------------------------------------------------
        // AUIPC
        //----------------------------------------------------------
        7'b0010111: begin
            reg_write   = 1'b1;
            alu_src     = 1'b1;
            alu_src_pc  = 1'b1;
            alu_control = 4'b0000; // rd = PC + (imm<<12)
        end

    endcase
end

endmodule
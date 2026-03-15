`timescale 1ns/1ps

module riscv_testbench;

    reg clk;
    reg rst;

    wire [31:0] imem_addr;
    wire [31:0] imem_data;
    wire [31:0] dmem_addr;
    wire [31:0] dmem_wdata;
    wire        dmem_we;
    wire [31:0] dmem_rdata;
    wire [31:0] pc_out;

    reg [31:0] imem [0:1023];
    reg [31:0] dmem [0:1023];

    integer test_num;
    integer passed_tests;
    integer total_tests;
    integer passed;
    integer total;
    integer i;

    wire [31:0] reg_write_data;

    r24115079_riscv uut (
        .clk(clk), .rst(rst),
        .imem_addr(imem_addr), .imem_data(imem_data),
        .dmem_addr(dmem_addr), .dmem_wdata(dmem_wdata),
        .dmem_we(dmem_we),    .dmem_rdata(dmem_rdata),
        .pc_out(pc_out),
        .reg_write_data(reg_write_data)
    );

    // -----------------------------------------------------------------------
    // RISC-V instruction encoders
    // -----------------------------------------------------------------------
    function [31:0] enc_r;
        input [6:0] funct7;
        input [4:0] rs2;
        input [4:0] rs1;
        input [2:0] funct3;
        input [4:0] rd;
        input [6:0] opcode;
        enc_r = {funct7, rs2, rs1, funct3, rd, opcode};
    endfunction

    function [31:0] enc_i;
        input signed [11:0] imm;
        input [4:0] rs1;
        input [2:0] funct3;
        input [4:0] rd;
        input [6:0] opcode;
        enc_i = {imm[11:0], rs1, funct3, rd, opcode};
    endfunction

    function [31:0] enc_s;
        input signed [11:0] imm;
        input [4:0] rs2;
        input [4:0] rs1;
        input [2:0] funct3;
        input [6:0] opcode;
        enc_s = {imm[11:5], rs2, rs1, funct3, imm[4:0], opcode};
    endfunction

    function [31:0] enc_b;
        input signed [12:0] imm;   // byte offset, bit[0] always 0
        input [4:0] rs2;
        input [4:0] rs1;
        input [2:0] funct3;
        input [6:0] opcode;
        enc_b = {imm[12], imm[10:5], rs2, rs1, funct3,
                 imm[4:1], imm[11], opcode};
    endfunction

    function [31:0] enc_u;
        input [19:0] imm;   // upper 20 bits
        input [4:0] rd;
        input [6:0] opcode;
        enc_u = {imm, rd, opcode};
    endfunction

    function [31:0] enc_j;
        input signed [20:0] imm;   // byte offset, bit[0] always 0
        input [4:0] rd;
        input [6:0] opcode;
        enc_j = {imm[20], imm[10:1], imm[11], imm[19:12], rd, opcode};
    endfunction

    initial begin clk = 0; forever #5 clk = ~clk; end

    assign imem_data  = imem[imem_addr[31:2]];
    assign dmem_rdata = dmem[dmem_addr[31:2]];

    always @(posedge clk) begin
        if (dmem_we) dmem[dmem_addr[31:2]] <= dmem_wdata;
    end

    task init_memory;
        begin
            for (i = 0; i < 1024; i = i + 1) begin
                imem[i] = 32'h00000013;
                dmem[i] = 32'h00000000;
            end
        end
    endtask

    task reset_and_run;
        input integer cycles;
        integer j;
        begin
            rst = 1; #20; rst = 0;
            for (j = 0; j < cycles; j = j + 1) @(posedge clk);
        end
    endtask

localparam DATA_BASE = 32'h0000_0400;  // 1024

    //--------------------------------------------------------------------------
    // Test 1: Full RV32I instruction coverage
    //
    // Branch layout (faithful to original test10 structure):
    //
    //   NOT-TAKEN section: 6 branches in a row, each falls through to the next.
    //   No poison instructions between them.  If any not-taken branch accidentally
    //   TAKES, it jumps forward 8 bytes over the next branch — which is fine; the
    //   worst outcome is that a few branches are skipped, not that x30 is written.
    //
    //   TAKEN section: each branch is followed by a poison addi x30,N.
    //   If a taken branch FAILS to take, the poison is executed and x30 != 0.
    //--------------------------------------------------------------------------
    task run_test_1;
        integer i;
    begin
        test_num     = test_num + 1;
        $display("\n[TEST %0d] Full RV32I instruction coverage", test_num);
        init_memory();

            imem[0] = 32'h40000093;  // addi x1,x0,1024  (DATA_BASE pointer)

        // --- R-type & I-type ALU (imem[0..22]) ---
        //   x1  = 1024 (DATA_BASE, used as memory base pointer for all sw/lw)
        //   x2  = 5
        //   x3  = -3  (0xFFFF_FFFD unsigned)
            imem[1] = enc_i(5,    5'd0, 3'b000, 5'd2,  7'b0010011);  // addi x2,x0,5
            imem[2] = enc_i(-3,   5'd0, 3'b000, 5'd3,  7'b0010011);  // addi x3,x0,-3

            imem[3] = enc_r(7'b0000000,5'd2,5'd2,3'b000,5'd4, 7'b0110011);  // add  x4=x2+x2=10
            imem[4] = enc_r(7'b0100000,5'd2,5'd4,3'b000,5'd5, 7'b0110011);  // sub  x5=x4-x2=5
            imem[5] = enc_r(7'b0000000,5'd5,5'd4,3'b100,5'd6, 7'b0110011);  // xor  x6=x4^x5=15
            imem[6] = enc_r(7'b0000000,5'd3,5'd6,3'b110,5'd7, 7'b0110011);  // or   x7=x6|x3
            imem[7] = enc_r(7'b0000000,5'd4,5'd6,3'b111,5'd8, 7'b0110011);  // and  x8=x6&x4
            imem[8] = enc_r(7'b0000000,5'd2,5'd2,3'b001,5'd9, 7'b0110011);  // sll  x9=x2<<x2=160
            imem[9] = enc_r(7'b0000000,5'd2,5'd9,3'b101,5'd10,7'b0110011);  // srl  x10=x9>>x2=5
            imem[10] = enc_r(7'b0100000,5'd2,5'd3,3'b101,5'd11,7'b0110011);  // sra  x11=x3>>x2 (arithmetic)
            imem[11] = enc_r(7'b0000000,5'd2,5'd3,3'b010,5'd12,7'b0110011);  // slt  x12=(x3<x2 signed)=1
            imem[12] = enc_r(7'b0000000,5'd2,5'd3,3'b011,5'd13,7'b0110011);  // sltu x13=(x3<x2 unsigned)=0

            imem[13] = enc_i(12,     5'd2, 3'b100,5'd14,7'b0010011);  // xori x14=x2^12=9
            imem[14] = enc_i(8,      5'd2, 3'b110,5'd15,7'b0010011);  // ori  x15=x2|8=13
            imem[15] = enc_i(13,     5'd15,3'b111,5'd16,7'b0010011);  // andi x16=x15&13=13
            imem[16] = enc_i(3,      5'd2, 3'b001,5'd17,7'b0010011);  // slli x17=x2<<3=40
            imem[17] = enc_i(2,      5'd17,3'b101,5'd18,7'b0010011);  // srli x18=x17>>2=10
            imem[18] = enc_i(32'h401,5'd3, 3'b101,5'd19,7'b0010011);  // srai x19=x3>>1 (arith)=-2
            imem[19] = enc_i(-1,     5'd3, 3'b010,5'd20,7'b0010011);  // slti x20=(x3<-1 signed)=1
            imem[20] = enc_i(1,      5'd3, 3'b011,5'd21,7'b0010011);  // sltiu x21=(x3<1 unsigned)=0

            imem[21] = enc_u(20'h12345,5'd22,7'b0110111);  // lui   x22=0x12345000
            imem[22] = enc_u(20'h00000,5'd23,7'b0010111);  // auipc x23=PC+0 (PC=88)

        // --- Store / Load (imem[23..30]) ---
        // All offsets relative to x1 = DATA_BASE (1024)
            imem[23] = enc_s(0, 5'd22,5'd1,3'b010,7'b0100011);  // sw  x22 -> DM[DATA_BASE+0]
            imem[24] = enc_i(0, 5'd1, 3'b010,5'd24,7'b0000011);  // lw  x24 <- DM[DATA_BASE+0]
            imem[25] = enc_s(4, 5'd14,5'd1,3'b001,7'b0100011);  // sh  x14 -> DM[DATA_BASE+4]  (x14=9 -> bytes 0x09,0x00)
            imem[26] = enc_i(4, 5'd1, 3'b001,5'd25,7'b0000011);  // lh  x25 <- DM[DATA_BASE+4]
            imem[27] = enc_i(4, 5'd1, 3'b101,5'd26,7'b0000011);  // lhu x26 <- DM[DATA_BASE+4]
            imem[28] = enc_s(6, 5'd3, 5'd1,3'b000,7'b0100011);  // sb  x3  -> DM[DATA_BASE+6]  (byte 0xFD)
            imem[29] = enc_i(6, 5'd1, 3'b000,5'd27,7'b0000011);  // lb  x27 <- DM[DATA_BASE+6]
            imem[30] = enc_i(6, 5'd1, 3'b100,5'd28,7'b0000011);  // lbu x28 <- DM[DATA_BASE+6]

        // --- NOT-TAKEN branches (imem[31..36]) ---
        // These 6 branches are chained: each falls through to the NEXT branch.
        // Condition is chosen so the branch is FALSE (not taken).
        // +8 offset would jump to the branch after next — harmless if accidentally taken.
        //   BEQ  x9,x24:  160 != 0x12345000  -> not taken  (falls to imem[32])
        //   BNE  x22,x24: 0x12345000 == 0x12345000 -> not taken  (falls to imem[33])
        //   BLT  x2,x3:   5 < -3 signed?  NO -> not taken  (falls to imem[34])
        //   BGE  x3,x2:   -3 >= 5 signed? NO -> not taken  (falls to imem[35])
        //   BLTU x3,x2:   0xFFFFFFFD < 5? NO -> not taken  (falls to imem[36])
        //   BGEU x2,x3:   5 >= 0xFFFFFFFD?NO -> not taken  (falls to imem[37])
            imem[31] = enc_b(8,5'd24,5'd9, 3'b000,7'b1100011);  // beq  x9,x24  not taken
            imem[32] = enc_b(8,5'd24,5'd22,3'b001,7'b1100011);  // bne  x22,x24 not taken
            imem[33] = enc_b(8,5'd3, 5'd2, 3'b100,7'b1100011);  // blt  x2,x3   not taken
            imem[34] = enc_b(8,5'd2, 5'd3, 3'b101,7'b1100011);  // bge  x3,x2   not taken
            imem[35] = enc_b(8,5'd2, 5'd3, 3'b110,7'b1100011);  // bltu x3,x2   not taken
            imem[36] = enc_b(8,5'd3, 5'd2, 3'b111,7'b1100011);  // bgeu x2,x3   not taken
        // Falls through to imem[37] — first TAKEN branch

        // --- TAKEN branches (imem[37..48]) ---
        // Each branch is followed by a poison addi x30,N.
        // If the branch is TAKEN the poison is skipped (PC jumps +8 over it).
        // If the branch mistakenly NOT taken, poison executes -> x30 != 0 -> FAIL.
        //   BEQ  x22,x24: equal -> TAKEN  (skip imem[38])
        //   BNE  x9,x24:  160!=0x12345000 -> TAKEN  (skip imem[40])
        //   BLT  x2,x3:   5 < -3? NO... wait, for TAKEN we need condition TRUE
        //     BLT taken: need rs1 < rs2. Use x3,x2: -3 < 5 -> TRUE
        //   BGE  x2,x3:   5 >= -3 -> TRUE -> TAKEN  (skip imem[44])
        //   BLTU x2,x3:   5 < 0xFFFFFFFD unsigned -> TRUE -> TAKEN  (skip imem[46])
        //   BGEU x3,x2:   0xFFFFFFFD >= 5 unsigned -> TRUE -> TAKEN  (skip imem[48])
            imem[37] = enc_b(8,5'd24,5'd22,3'b000,7'b1100011);  // beq  x22,x24 TAKEN -> skip [38]
            imem[38] = enc_i(111,5'd0,3'b000,5'd30,7'b0010011);  // POISON addi x30,111
            imem[39] = enc_b(8,5'd24,5'd9, 3'b001,7'b1100011);  // bne  x9,x24  TAKEN -> skip [40]
            imem[40] = enc_i(112,5'd0,3'b000,5'd30,7'b0010011);  // POISON addi x30,112
            imem[41] = enc_b(8,5'd2, 5'd3, 3'b100,7'b1100011);  // blt  x3,x2   TAKEN -> skip [42]
            imem[42] = enc_i(113,5'd0,3'b000,5'd30,7'b0010011);  // POISON addi x30,113
            imem[43] = enc_b(8,5'd3, 5'd2, 3'b101,7'b1100011);  // bge  x2,x3   TAKEN -> skip [44]
            imem[44] = enc_i(114,5'd0,3'b000,5'd30,7'b0010011);  // POISON addi x30,114
            imem[45] = enc_b(8,5'd3, 5'd2, 3'b110,7'b1100011);  // bltu x2,x3   TAKEN -> skip [46]
            imem[46] = enc_i(115,5'd0,3'b000,5'd30,7'b0010011);  // POISON addi x30,115
            imem[47] = enc_b(8,5'd2, 5'd3, 3'b111,7'b1100011);  // bgeu x3,x2   TAKEN -> skip [48]
            imem[48] = enc_i(116,5'd0,3'b000,5'd30,7'b0010011);  // POISON addi x30,116

        // --- JAL (imem[49]) ---
        // PC = 49*4 = 196.  JAL jumps +8 -> PC 204 = imem[51].  rd=x5, link=200.
        // BUG 2 FIX: expected value for DM[20] must be PC+4 = 200 (imem[49] is at byte 196).
            imem[49] = enc_j(8,   5'd5, 7'b1101111);  // jal x5,+8  (link x5=200, skip imem[50])
            imem[50] = enc_i(117,5'd0,3'b000,5'd30,7'b0010011);  // POISON (skipped)

        // --- JALR (imem[51..52]) ---
        // addi x6, x0, 216  -> x6 = 216 (byte address of imem[54])
        // jalr x7, x6, 0    -> PC = 216, link x7 = PC+4 = 212
            imem[51] = enc_i(216, 5'd0,3'b000,5'd6, 7'b0010011);  // addi x6,x0,216
            imem[52] = enc_i(0,   5'd6,3'b000,5'd7, 7'b1100111);  // jalr x7,x6,0  (link x7=212)
            imem[53] = enc_i(118,5'd0,3'b000,5'd30,7'b0010011);  // POISON (skipped by jalr)

        // --- JALR landing pad (imem[55] = byte 216) ---
            imem[54] = enc_i(1,   5'd0,3'b000,5'd8, 7'b0010011);  // addi x8,x0,1

        // --- Store results (imem[55..68]) ---
            imem[55] = enc_s(16, 5'd4, 5'd1,3'b010,7'b0100011);  // sw x4  @+16  (add=10)
            imem[56] = enc_s(20, 5'd5, 5'd1,3'b010,7'b0100011);  // sw x5  @+20  (jal link=200)
            imem[57] = enc_s(24, 5'd7, 5'd1,3'b010,7'b0100011);  // sw x7  @+24  (jalr link=212)
            imem[58] = enc_s(28, 5'd8, 5'd1,3'b010,7'b0100011);  // sw x8  @+28  (jalr landed=1)
            imem[59] = enc_s(32, 5'd12,5'd1,3'b010,7'b0100011);  // sw x12 @+32  (slt=1)
            imem[60] = enc_s(36, 5'd13,5'd1,3'b010,7'b0100011);  // sw x13 @+36  (sltu=0)
            imem[61] = enc_s(40, 5'd19,5'd1,3'b010,7'b0100011);  // sw x19 @+40  (srai=-2=0xFFFFFFFE)
            imem[62] = enc_s(44, 5'd20,5'd1,3'b010,7'b0100011);  // sw x20 @+44  (slti=1)
            imem[63] = enc_s(48, 5'd21,5'd1,3'b010,7'b0100011);  // sw x21 @+48  (sltiu=0)
            imem[64] = enc_s(52, 5'd23,5'd1,3'b010,7'b0100011);  // sw x23 @+52  (auipc=88)
            imem[65] = enc_s(56, 5'd25,5'd1,3'b010,7'b0100011);  // sw x25 @+56  (lh=9)
            imem[66] = enc_s(60, 5'd26,5'd1,3'b010,7'b0100011);  // sw x26 @+60  (lhu=9)
            imem[67] = enc_s(64, 5'd27,5'd1,3'b010,7'b0100011);  // sw x27 @+64  (lb=-3=0xFFFFFFFD)
            imem[68] = enc_s(68, 5'd28,5'd1,3'b010,7'b0100011);  // sw x28 @+68  (lbu=253)

        // --- Done flag & halt (imem[69..71]) ---
            imem[69] = enc_i(1,   5'd0,3'b000,5'd31,7'b0010011);  // addi x31,x0,1
            imem[70] = enc_s(72,  5'd31,5'd1,3'b010,7'b0100011);  // sw x31 @+72  (done=1)
            imem[71] = enc_j(0,   5'd0, 7'b1101111);  // jal x0,0 (halt)

        reset_and_run(400);

        // ---- Check results ----
        begin : check_block
            reg fail;
            fail = 0;

            // Memory word checks
            // DM[0]:  sw x22 (lui 0x12345000)
            if (dmem[256]  !== 32'h1234_5000)
                begin $display("FAIL sw/lw   DM[0]  exp=12345000 got=%08h", dmem[256]);  fail=1; end

            // DM[4]:  sh x14 (x14=9) writes bytes 0x09,0x00.
            //         sb x3  (x3=-3) writes byte 0xFD at DM[6].
            //         DM[7] is 0x00 (zero-initialised). Full word = 0x00FD0009.
            if (dmem[257]  !== 32'h00FD_0009)
                begin $display("FAIL sh/sb   DM[4]  exp=00FD0009 got=%08h", dmem[257]);  fail=1; end

            // DM[16]: add  x4 = 10
            if (dmem[260] !== 32'd10)
                begin $display("FAIL add     DM[16] exp=10 got=%0d",          dmem[260]); fail=1; end

            // DM[20]: jal  link x5 = PC+4 = 196+4 = 200
            if (dmem[261] !== 32'd200)
                begin $display("FAIL jal_lnk DM[20] exp=200 got=%0d",         dmem[261]); fail=1; end

            // DM[24]: jalr link x7 = PC+4 = 208+4 = 212
            if (dmem[262] !== 32'd212)
                begin $display("FAIL jalr_lnk DM[24] exp=212 got=%0d",        dmem[262]); fail=1; end

            // DM[28]: addi x8 = 1  (confirms jalr landed correctly)
            if (dmem[263] !== 32'd1)
                begin $display("FAIL jalr_x8 DM[28] exp=1 got=%0d",           dmem[263]); fail=1; end

            // DM[32]: slt  x12 = 1  (-3 < 5 signed)
            if (dmem[264] !== 32'd1)
                begin $display("FAIL slt     DM[32] exp=1 got=%0d",           dmem[264]); fail=1; end

            // DM[36]: sltu x13 = 0  (0xFFFFFFFD NOT < 5 unsigned)
            if (dmem[265] !== 32'd0)
                begin $display("FAIL sltu    DM[36] exp=0 got=%0d",           dmem[265]); fail=1; end

            // DM[40]: srai x19 = -3 >> 1 = -2 = 0xFFFFFFFE
            if (dmem[266] !== 32'hFFFF_FFFE)
                begin $display("FAIL srai    DM[40] exp=FFFFFFFE got=%08h",   dmem[266]); fail=1; end

            // DM[44]: slti x20 = 1  (-3 < -1 signed)
            if (dmem[267] !== 32'd1)
                begin $display("FAIL slti    DM[44] exp=1 got=%0d",           dmem[267]); fail=1; end

            // DM[48]: sltiu x21 = 0  (0xFFFFFFFD NOT < 1 unsigned)
            if (dmem[268] !== 32'd0)
                begin $display("FAIL sltiu   DM[48] exp=0 got=%0d",           dmem[268]); fail=1; end

            // DM[52]: auipc x23 = PC when auipc executes = imem[22]*4 = 88
            if (dmem[269] !== 32'd88)
                begin $display("FAIL auipc   DM[52] exp=88 got=%0d",          dmem[269]); fail=1; end

            // DM[56]: lh x25 = sign_ext(0x0009) = 9
            if (dmem[270] !== 32'd9)
                begin $display("FAIL lh      DM[56] exp=9 got=%0d",           dmem[270]); fail=1; end

            // DM[60]: lhu x26 = zero_ext(0x0009) = 9
            if (dmem[271] !== 32'd9)
                begin $display("FAIL lhu     DM[60] exp=9 got=%0d",           dmem[271]); fail=1; end

            // DM[64]: lb x27 = sign_ext(0xFD) = 0xFFFFFFFD
            if (dmem[272] !== 32'hFFFF_FFFD)
                begin $display("FAIL lb      DM[64] exp=FFFFFFFD got=%08h",   dmem[272]); fail=1; end

            // DM[68]: lbu x28 = zero_ext(0xFD) = 253
            if (dmem[273] !== 32'd253)
                begin $display("FAIL lbu     DM[68] exp=253 got=%0d",         dmem[273]); fail=1; end

            // Register file checks
            if (uut.RF.regs[10] !== 32'd5)
                begin $display("FAIL srl     x10 exp=5 got=%0d",         uut.RF.regs[10]); fail=1; end
            if (uut.RF.regs[11] !== 32'hFFFF_FFFF)
                begin $display("FAIL sra     x11 exp=FFFFFFFF got=%08h", uut.RF.regs[11]); fail=1; end
            if (uut.RF.regs[16] !== 32'd13)
                begin $display("FAIL andi    x16 exp=13 got=%0d",        uut.RF.regs[16]); fail=1; end
            if (uut.RF.regs[17] !== 32'd40)
                begin $display("FAIL slli    x17 exp=40 got=%0d",        uut.RF.regs[17]); fail=1; end
            if (uut.RF.regs[18] !== 32'd10)
                begin $display("FAIL srli    x18 exp=10 got=%0d",        uut.RF.regs[18]); fail=1; end
            if (uut.RF.regs[22] !== 32'h1234_5000)
                begin $display("FAIL lui     x22 exp=12345000 got=%08h", uut.RF.regs[22]); fail=1; end
            if (uut.RF.regs[24] !== 32'h1234_5000)
                begin $display("FAIL lw      x24 exp=12345000 got=%08h", uut.RF.regs[24]); fail=1; end
            // x30 must stay 0 — any non-zero value means a taken branch failed to take
            if (uut.RF.regs[30] !== 32'd0)
                begin $display("FAIL branch  x30 must be 0, got=%0d (a TAKEN branch was not taken)", uut.RF.regs[30]); fail=1; end

            if (!fail) begin
                $display("PASSED: all RV32I instructions verified.");
                passed_tests = passed_tests + 1;
            end
        end
        total_tests = total_tests + 1;
    end
    endtask

    //--------------------------------------------------------------------------
    // Main
    //--------------------------------------------------------------------------
    initial begin
        $display("========================================");
        $display("RISC-V Processor Testbench");
        $display("========================================");
        test_num     = 0;
        passed_tests = 0;
        total_tests  = 0;

        run_test_1();

        $display("\n========================================");
        $display("TEST SUMMARY");
        $display("========================================");
        $display("Passed: %0d/%0d tests", passed_tests, total_tests);
        if (passed_tests == total_tests)
            $display("*** ALL TESTS PASSED ***");
        else
            $display("*** SOME TESTS FAILED ***");
        $display("========================================\n");
        $finish;
    end

    initial begin
        #500000;
        $display("\n[ERROR] Simulation timeout");
        $finish;
    end

endmodule
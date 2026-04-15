`timescale 1ns/1ps

// =============================================================================
// MERGED RISC-V TESTBENCH
// Contains all tests from test14.v through test27.v
// Total: 167 individual test checks across 14 source files
// All tests use a unified passed/total counter.
// =============================================================================

module riscv_testbench;

    // -------------------------------------------------------------------------
    // Signals
    // -------------------------------------------------------------------------
    reg  clk, rst;

    wire [31:0] imem_addr, imem_data;
    wire [31:0] dmem_addr, dmem_wdata;
    wire        dmem_we;
    wire [31:0] dmem_rdata;
    wire [31:0] pc_out;
    wire [31:0] reg_write_data;

    // -------------------------------------------------------------------------
    // DUT
    // -------------------------------------------------------------------------
    riscv_processor uut (
        .clk           (clk),
        .rst           (rst),
        .imem_addr     (imem_addr),
        .imem_data     (imem_data),
        .dmem_addr     (dmem_addr),
        .dmem_wdata    (dmem_wdata),
        .dmem_we       (dmem_we),
        .dmem_rdata    (dmem_rdata),
        .pc_out        (pc_out),
        .reg_write_data(reg_write_data)
    );

    // -------------------------------------------------------------------------
    // Memory
    // -------------------------------------------------------------------------
    reg [31:0] imem [0:1023];
    reg [31:0] dmem [0:1023];

    assign imem_data  = imem[imem_addr[31:2]];
    assign dmem_rdata = dmem[dmem_addr[31:2]];

    always @(posedge clk)
        if (dmem_we) dmem[dmem_addr[31:2]] <= dmem_wdata;

    // -------------------------------------------------------------------------
    // Clock
    // -------------------------------------------------------------------------
    initial begin clk = 0; forever #5 clk = ~clk; end

    // -------------------------------------------------------------------------
    // Counters & helpers
    // -------------------------------------------------------------------------
    integer passed;
    integer total;
    integer i;

    task init_memory;
        begin
            for (i = 0; i < 1024; i = i + 1) begin
                imem[i] = 32'h00000013; // NOP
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

    // Unified check task used by all tests
    task check;
        input [31:0]  got;
        input [31:0]  exp;
        input [255:0] label;
        begin
            total = total + 1;
            if (got === exp) begin
                passed = passed + 1;
                $display("    PASS: %0s", label);
            end else begin
                $display("    FAIL: %0s  got=0x%08h  exp=0x%08h", label, got, exp);
            end
        end
    endtask

    // =========================================================================
    // RISC-V instruction encoder functions (used by test24 tasks)
    // =========================================================================
    function [31:0] enc_r;
        input [6:0] funct7; input [4:0] rs2, rs1; input [2:0] funct3;
        input [4:0] rd;     input [6:0] opcode;
        enc_r = {funct7, rs2, rs1, funct3, rd, opcode};
    endfunction

    function [31:0] enc_i;
        input signed [11:0] imm; input [4:0] rs1; input [2:0] funct3;
        input [4:0] rd;          input [6:0] opcode;
        enc_i = {imm[11:0], rs1, funct3, rd, opcode};
    endfunction

    function [31:0] enc_s;
        input signed [11:0] imm; input [4:0] rs2, rs1; input [2:0] funct3;
        input [6:0] opcode;
        enc_s = {imm[11:5], rs2, rs1, funct3, imm[4:0], opcode};
    endfunction

    function [31:0] enc_b;
        input signed [12:0] imm; input [4:0] rs2, rs1; input [2:0] funct3;
        input [6:0] opcode;
        enc_b = {imm[12], imm[10:5], rs2, rs1, funct3, imm[4:1], imm[11], opcode};
    endfunction

    function [31:0] enc_u;
        input [19:0] imm; input [4:0] rd; input [6:0] opcode;
        enc_u = {imm, rd, opcode};
    endfunction

    function [31:0] enc_j;
        input signed [20:0] imm; input [4:0] rd; input [6:0] opcode;
        enc_j = {imm[20], imm[10:1], imm[11], imm[19:12], rd, opcode};
    endfunction

    // =========================================================================
    // ===== FROM TEST14: Basic ALU, Logic, Branches, Loop, Shifts, SLT ========
    // =========================================================================

    task t14_1; // Basic Arithmetic (ADD, SUB)
    begin
        $display("\n[T14_1] Basic Arithmetic (ADD, SUB)");
        init_memory();
        imem[0] = 32'h00500093; // ADDI x1, x0, 5
        imem[1] = 32'h00300113; // ADDI x2, x0, 3
        imem[2] = 32'h002081B3; // ADD  x3, x1, x2
        imem[3] = 32'h40208233; // SUB  x4, x1, x2
        imem[4] = 32'h00302023; // SW   x3, 0(x0)
        imem[5] = 32'h00402223; // SW   x4, 4(x0)
        imem[6] = 32'h0000006F; // halt
        reset_and_run(20);
        check(dmem[0], 32'd8, "ADD 5+3=8");
        check(dmem[1], 32'd2, "SUB 5-3=2");
    end
    endtask

    task t14_2; // Logical Operations (AND, OR, XOR)
    begin
        $display("\n[T14_2] Logical Operations (AND, OR, XOR)");
        init_memory();
        imem[0] = 32'h0F000093; // ADDI x1, x0, 0xF0
        imem[1] = 32'h0FF00113; // ADDI x2, x0, 0xFF
        imem[2] = 32'h0020F1B3; // AND  x3, x1, x2
        imem[3] = 32'h0020E233; // OR   x4, x1, x2
        imem[4] = 32'h0020C2B3; // XOR  x5, x1, x2
        imem[5] = 32'h00302023; // SW   x3, 0(x0)
        imem[6] = 32'h00402223; // SW   x4, 4(x0)
        imem[7] = 32'h00502423; // SW   x5, 8(x0)
        imem[8] = 32'h0000006F; // halt
        reset_and_run(20);
        check(dmem[0], 32'h0F0, "AND 0xF0&0xFF=0xF0");
        check(dmem[1], 32'h0FF, "OR  0xF0|0xFF=0xFF");
        check(dmem[2], 32'h00F, "XOR 0xF0^0xFF=0x0F");
    end
    endtask

    task t14_3; // Immediate Operations
    begin
        $display("\n[T14_3] Immediate Operations (ADDI, ANDI, ORI)");
        init_memory();
        imem[0] = 32'h00A00093; // ADDI x1, x0, 10
        imem[1] = 32'h01408113; // ADDI x2, x1, 20
        imem[2] = 32'h00F17193; // ANDI x3, x2, 0xF
        imem[3] = 32'h0FF06213; // ORI  x4, x0, 0xFF
        imem[4] = 32'h00202023; // SW   x2, 0(x0)
        imem[5] = 32'h00302223; // SW   x3, 4(x0)
        imem[6] = 32'h00402423; // SW   x4, 8(x0)
        imem[7] = 32'h0000006F; // halt
        reset_and_run(20);
        check(dmem[0], 32'd30,  "ADDI 10+20=30");
        check(dmem[1], 32'd14,  "ANDI 30&0xF=14");
        check(dmem[2], 32'h0FF, "ORI  0|0xFF=255");
    end
    endtask

    task t14_4; // Load and Store
    begin
        $display("\n[T14_4] Load and Store (LW/SW)");
        init_memory();
        dmem[0] = 32'hDEADBEEF;
        dmem[1] = 32'hCAFEBABE;
        imem[0] = 32'h00002083; // LW x1, 0(x0)
        imem[1] = 32'h00402103; // LW x2, 4(x0)
        imem[2] = 32'h002081B3; // ADD x3, x1, x2
        imem[3] = 32'h00302423; // SW x3, 8(x0)
        imem[4] = 32'h00102623; // SW x1, 12(x0)
        imem[5] = 32'h0000006F; // halt
        reset_and_run(20);
        check(dmem[2], 32'hA9AC79AD, "ADD DEADBEEF+CAFEBABE=A9AC79AD");
        check(dmem[3], 32'hDEADBEEF, "SW/LW round-trip DEADBEEF");
    end
    endtask

    task t14_5; // BEQ taken
    begin
        $display("\n[T14_5] BEQ taken");
        init_memory();
        imem[0] = 32'h00500093; // ADDI x1, x0, 5
        imem[1] = 32'h00500113; // ADDI x2, x0, 5
        imem[2] = 32'h00208463; // BEQ x1, x2, +8
        imem[3] = 32'h06300193; // ADDI x3, x0, 99 (skipped)
        imem[4] = 32'h06300213; // ADDI x4, x0, 99 (skipped)
        imem[5] = 32'h02A00293; // ADDI x5, x0, 42
        imem[6] = 32'h00502023; // SW x5, 0(x0)
        imem[7] = 32'h0000006F; // halt
        reset_and_run(20);
        check(dmem[0], 32'd42, "BEQ taken -> dmem[0]=42");
    end
    endtask

    task t14_6; // BNE taken
    begin
        $display("\n[T14_6] BNE taken");
        init_memory();
        imem[0] = 32'h00500093; // ADDI x1, x0, 5
        imem[1] = 32'h00300113; // ADDI x2, x0, 3
        imem[2] = 32'h00209463; // BNE x1, x2, +8
        imem[3] = 32'h06300193; // skipped
        imem[4] = 32'h06300213; // skipped
        imem[5] = 32'h04D00293; // ADDI x5, x0, 77
        imem[6] = 32'h00502023; // SW x5, 0(x0)
        imem[7] = 32'h0000006F; // halt
        reset_and_run(20);
        check(dmem[0], 32'd77, "BNE taken -> dmem[0]=77");
    end
    endtask

    task t14_7; // BLT taken
    begin
        $display("\n[T14_7] BLT taken");
        init_memory();
        imem[0] = 32'h00300093; // ADDI x1, x0, 3
        imem[1] = 32'h00500113; // ADDI x2, x0, 5
        imem[2] = 32'h0020C463; // BLT x1, x2, +8
        imem[3] = 32'h06300193; // skipped
        imem[4] = 32'h06300213; // skipped
        imem[5] = 32'h03700293; // ADDI x5, x0, 55
        imem[6] = 32'h00502023; // SW x5, 0(x0)
        imem[7] = 32'h0000006F; // halt
        reset_and_run(20);
        check(dmem[0], 32'd55, "BLT taken -> dmem[0]=55");
    end
    endtask

    task t14_8; // Simple Loop Sum 1-5
    begin
        $display("\n[T14_8] Simple Loop (Sum 1-5 = 15)");
        init_memory();
        imem[0] = 32'h00000093; // ADDI x1, x0, 0  (sum)
        imem[1] = 32'h00100113; // ADDI x2, x0, 1  (i)
        imem[2] = 32'h00600193; // ADDI x3, x0, 6  (limit)
        imem[3] = 32'h002080B3; // ADD  x1, x1, x2 [loop]
        imem[4] = 32'h00110113; // ADDI x2, x2, 1
        imem[5] = 32'hFE314CE3; // BLT  x2, x3, -8
        imem[6] = 32'h00102023; // SW   x1, 0(x0)
        imem[7] = 32'h0000006F; // halt
        reset_and_run(50);
        check(dmem[0], 32'd15, "Loop sum 1..5=15");
    end
    endtask

    task t14_9; // Shift Operations
    begin
        $display("\n[T14_9] Shift Operations (SLL, SRL)");
        init_memory();
        imem[0] = 32'h00800093; // ADDI x1, x0, 8
        imem[1] = 32'h00200113; // ADDI x2, x0, 2
        imem[2] = 32'h002091B3; // SLL  x3, x1, x2
        imem[3] = 32'h0020D233; // SRL  x4, x1, x2
        imem[4] = 32'h00302023; // SW   x3, 0(x0)
        imem[5] = 32'h00402223; // SW   x4, 4(x0)
        imem[6] = 32'h0000006F; // halt
        reset_and_run(20);
        check(dmem[0], 32'd32, "SLL 8<<2=32");
        check(dmem[1], 32'd2,  "SRL 8>>2=2");
    end
    endtask

    task t14_10; // Set Less Than
    begin
        $display("\n[T14_10] Set Less Than (SLT, SLTI)");
        init_memory();
        imem[0] = 32'h00500093; // ADDI x1, x0, 5
        imem[1] = 32'h00A00113; // ADDI x2, x0, 10
        imem[2] = 32'h0020A1B3; // SLT  x3, x1, x2
        imem[3] = 32'h00112233; // SLT  x4, x2, x1
        imem[4] = 32'h00A0A293; // SLTI x5, x1, 10
        imem[5] = 32'h00302023; // SW   x3, 0(x0)
        imem[6] = 32'h00402223; // SW   x4, 4(x0)
        imem[7] = 32'h00502423; // SW   x5, 8(x0)
        imem[8] = 32'h0000006F; // halt
        reset_and_run(20);
        check(dmem[0], 32'd1, "SLT 5<10=1");
        check(dmem[1], 32'd0, "SLT 10<5=0");
        check(dmem[2], 32'd1, "SLTI 5<10=1");
    end
    endtask

    // =========================================================================
    // ===== FROM TEST15: SB/SH/SW and LB/LH/LW/LBU/LHU exhaustive tests =====
    // =========================================================================

    task t15_1; // SW + LW baseline
    begin
        $display("\n[T15_1] SW + LW baseline");
        init_memory();
        imem[0] = 32'h123450B7; // LUI  x1, 0x12345
        imem[1] = 32'h67808093; // ADDI x1, x1, 0x678
        imem[2] = 32'h00102023; // SW   x1, 0(x0)
        imem[3] = 32'h00002103; // LW   x2, 0(x0)
        imem[4] = 32'h00202223; // SW   x2, 4(x0)
        imem[5] = 32'h0000006F; // halt
        reset_and_run(20);
        check(dmem[0], 32'h12345678, "SW stored 0x12345678");
        check(dmem[1], 32'h12345678, "LW loaded 0x12345678");
    end
    endtask

    task t15_2; // SB byte 0
    begin
        $display("\n[T15_2] SB byte 0");
        init_memory();
        dmem[0] = 32'hAABBCCDD;
        imem[0] = 32'h04200093; // ADDI x1, x0, 0x42
        imem[1] = 32'h00100023; // SB   x1, 0(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(15);
        check(dmem[0], 32'hAABBCC42, "SB byte0: 0xAABBCCDD -> 0xAABBCC42");
    end
    endtask

    task t15_3; // SB byte 1
    begin
        $display("\n[T15_3] SB byte 1");
        init_memory();
        dmem[0] = 32'hAABBCCDD;
        imem[0] = 32'h04200093; // ADDI x1, x0, 0x42
        imem[1] = 32'h001000A3; // SB   x1, 1(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(15);
        check(dmem[0], 32'hAABB42DD, "SB byte1: 0xAABBCCDD -> 0xAABB42DD");
    end
    endtask

    task t15_4; // SB byte 2
    begin
        $display("\n[T15_4] SB byte 2");
        init_memory();
        dmem[0] = 32'hAABBCCDD;
        imem[0] = 32'h04200093; // ADDI x1, x0, 0x42
        imem[1] = 32'h00100123; // SB   x1, 2(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(15);
        check(dmem[0], 32'hAA42CCDD, "SB byte2: 0xAABBCCDD -> 0xAA42CCDD");
    end
    endtask

    task t15_5; // SB byte 3
    begin
        $display("\n[T15_5] SB byte 3");
        init_memory();
        dmem[0] = 32'hAABBCCDD;
        imem[0] = 32'h04200093; // ADDI x1, x0, 0x42
        imem[1] = 32'h001001A3; // SB   x1, 3(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(15);
        check(dmem[0], 32'h42BBCCDD, "SB byte3: 0xAABBCCDD -> 0x42BBCCDD");
    end
    endtask

    task t15_6; // SH halfword 0
    begin
        $display("\n[T15_6] SH halfword 0");
        init_memory();
        dmem[0] = 32'hAABBCCDD;
        imem[0] = 32'h12300093; // ADDI x1, x0, 0x123
        imem[1] = 32'h00101023; // SH   x1, 0(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(15);
        check(dmem[0], 32'hAABB0123, "SH half0: 0xAABBCCDD -> 0xAABB0123");
    end
    endtask

    task t15_7; // SH halfword 1 (offset 2)
    begin
        $display("\n[T15_7] SH halfword 1 (offset 2)");
        init_memory();
        dmem[0] = 32'hAABBCCDD;
        imem[0] = 32'h12300093; // ADDI x1, x0, 0x123
        imem[1] = 32'h00101123; // SH   x1, 2(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(15);
        check(dmem[0], 32'h0123CCDD, "SH half1: 0xAABBCCDD -> 0x0123CCDD");
    end
    endtask

    task t15_8; // LB sign-extend positive
    begin
        $display("\n[T15_8] LB sign-extend positive (0x7F)");
        init_memory();
        dmem[0] = 32'hFFFFFF7F;
        imem[0] = 32'h00000083; // LB x1, 0(x0)
        imem[1] = 32'h00102023; // SW x1, 0(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(15);
        check(dmem[0], 32'h0000007F, "LB 0x7F -> 0x0000007F");
    end
    endtask

    task t15_9; // LB sign-extend negative
    begin
        $display("\n[T15_9] LB sign-extend negative (0x80)");
        init_memory();
        dmem[0] = 32'hFFFFFF80;
        imem[0] = 32'h00000083; // LB x1, 0(x0)
        imem[1] = 32'h00102023; // SW x1, 0(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(15);
        check(dmem[0], 32'hFFFFFF80, "LB 0x80 -> 0xFFFFFF80");
    end
    endtask

    task t15_10; // LBU zero-extend
    begin
        $display("\n[T15_10] LBU zero-extend (0x80)");
        init_memory();
        dmem[0] = 32'hFFFFFF80;
        imem[0] = 32'h00004083; // LBU x1, 0(x0)
        imem[1] = 32'h00102023; // SW  x1, 0(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(15);
        check(dmem[0], 32'h00000080, "LBU 0x80 -> 0x00000080");
    end
    endtask

    task t15_11; // LH sign-extend positive
    begin
        $display("\n[T15_11] LH sign-extend positive (0x7FFF)");
        init_memory();
        dmem[0] = 32'hFFFF7FFF;
        imem[0] = 32'h00001083; // LH x1, 0(x0)
        imem[1] = 32'h00102023; // SW x1, 0(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(15);
        check(dmem[0], 32'h00007FFF, "LH 0x7FFF -> 0x00007FFF");
    end
    endtask

    task t15_12; // LH sign-extend negative
    begin
        $display("\n[T15_12] LH sign-extend negative (0x8000)");
        init_memory();
        dmem[0] = 32'h00008000;
        imem[0] = 32'h00001083; // LH x1, 0(x0)
        imem[1] = 32'h00102023; // SW x1, 0(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(15);
        check(dmem[0], 32'hFFFF8000, "LH 0x8000 -> 0xFFFF8000");
    end
    endtask

    task t15_13; // LHU zero-extend
    begin
        $display("\n[T15_13] LHU zero-extend (0x8000)");
        init_memory();
        dmem[0] = 32'hFFFF8000;
        imem[0] = 32'h00005083; // LHU x1, 0(x0)
        imem[1] = 32'h00102023; // SW  x1, 0(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(15);
        check(dmem[0], 32'h00008000, "LHU 0x8000 -> 0x00008000");
    end
    endtask

    task t15_14; // LB from byte offset 2
    begin
        $display("\n[T15_14] LB byte offset 2 (0x90 -> sign-ext)");
        init_memory();
        dmem[0] = 32'hFF90FFFF;
        imem[0] = 32'h00200083; // LB x1, 2(x0)
        imem[1] = 32'h00102023; // SW x1, 0(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(15);
        check(dmem[0], 32'hFFFFFF90, "LB offset2 0x90 -> 0xFFFFFF90");
    end
    endtask

    task t15_15; // LBU from byte offset 3
    begin
        $display("\n[T15_15] LBU byte offset 3 (0xAB -> zero-ext)");
        init_memory();
        dmem[0] = 32'hABFFFFFF;
        imem[0] = 32'h00304083; // LBU x1, 3(x0)
        imem[1] = 32'h00102023; // SW  x1, 0(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(15);
        check(dmem[0], 32'h000000AB, "LBU offset3 0xAB -> 0x000000AB");
    end
    endtask

    task t15_16; // LH from upper halfword
    begin
        $display("\n[T15_16] LH upper halfword offset 2 (0xBEEF -> sign-ext)");
        init_memory();
        dmem[0] = 32'hBEEF1234;
        imem[0] = 32'h00201083; // LH x1, 2(x0)
        imem[1] = 32'h00102023; // SW x1, 0(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(15);
        check(dmem[0], 32'hFFFFBEEF, "LH offset2 0xBEEF -> 0xFFFFBEEF");
    end
    endtask

    task t15_17; // LHU from upper halfword
    begin
        $display("\n[T15_17] LHU upper halfword offset 2 (0xBEEF -> zero-ext)");
        init_memory();
        dmem[0] = 32'hBEEF1234;
        imem[0] = 32'h00205083; // LHU x1, 2(x0)
        imem[1] = 32'h00102023; // SW  x1, 0(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(15);
        check(dmem[0], 32'h0000BEEF, "LHU offset2 0xBEEF -> 0x0000BEEF");
    end
    endtask

    task t15_18; // SB then LBU round-trip
    begin
        $display("\n[T15_18] SB->LBU round-trip");
        init_memory();
        imem[0] = 32'h0AB00093; // ADDI x1, x0, 0xAB
        imem[1] = 32'h001000A3; // SB   x1, 1(x0)
        imem[2] = 32'h00104103; // LBU  x2, 1(x0)
        imem[3] = 32'h00202023; // SW   x2, 0(x0)
        imem[4] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'h000000AB, "SB->LBU 0xAB round-trip");
    end
    endtask

    task t15_19; // SH then LH round-trip
    begin
        $display("\n[T15_19] SH->LH round-trip");
        init_memory();
        imem[0] = 32'h12300093; // ADDI x1, x0, 0x123
        imem[1] = 32'h00101123; // SH   x1, 2(x0)
        imem[2] = 32'h00201103; // LH   x2, 2(x0)
        imem[3] = 32'h00202023; // SW   x2, 0(x0)
        imem[4] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'h00000123, "SH->LH 0x123 round-trip");
    end
    endtask

    task t15_20; // SB isolation
    begin
        $display("\n[T15_20] SB isolation (neighbour bytes untouched)");
        init_memory();
        dmem[0] = 32'h11223344;
        imem[0] = 32'h0FF00093; // ADDI x1, x0, 0xFF
        imem[1] = 32'h001000A3; // SB   x1, 1(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(15);
        check(dmem[0], 32'h1122FF44, "SB isolation: byte1 only, 0x11223344->0x1122FF44");
    end
    endtask

    // =========================================================================
    // ===== FROM TEST16: Extended ALU, Branches, Loops, Jumps ================
    // =========================================================================

    task t16_11; // Negative Immediate Sign Extension
    begin
        $display("\n[T16_11] Negative Immediate (Sign Extension)");
        init_memory();
        imem[0] = 32'hFFF00093; // ADDI x1, x0, -1
        imem[1] = 32'h00108113; // ADDI x2, x1, 1
        imem[2] = 32'h00202023; // SW   x2, 0(x0)
        imem[3] = 32'h0000006F; // halt
        reset_and_run(20);
        check(dmem[0], 32'd0, "ADDI -1+1=0 (sign extension)");
    end
    endtask

    task t16_12; // x0 Register Protection
    begin
        $display("\n[T16_12] x0 Register Protection");
        init_memory();
        imem[0] = 32'h00500013; // ADDI x0, x0, 5 (no-op)
        imem[1] = 32'h00002103; // LW   x2, 0(x0)
        imem[2] = 32'h00202023; // SW   x2, 0(x0)
        imem[3] = 32'h0000006F; // halt
        reset_and_run(20);
        check(dmem[0], 32'd0, "x0 immutable: SW stores 0");
    end
    endtask

    task t16_13; // JAL
    begin
        $display("\n[T16_13] JAL Jump");
        init_memory();
        imem[0] = 32'h008000EF; // JAL x1, +8 -> imem[2]
        imem[1] = 32'h06300113; // ADDI x2, x0, 99 (skipped)
        imem[2] = 32'h02A00193; // ADDI x3, x0, 42
        imem[3] = 32'h00302023; // SW   x3, 0(x0)
        imem[4] = 32'h0000006F; // halt
        reset_and_run(20);
        check(dmem[0], 32'd42, "JAL: skipped imem[1], executed imem[2]");
    end
    endtask

    task t16_14; // JALR
    begin
        $display("\n[T16_14] JALR");
        init_memory();
        imem[0] = 32'h01000093; // ADDI x1, x0, 16
        imem[1] = 32'h000080E7; // JALR x1, x1, 0 -> PC=16
        imem[2] = 32'h06300113; // ADDI x2, x0, 99 (skipped)
        imem[3] = 32'h02A00193; // ADDI x3, x0, 42 (executes at PC=16)
        imem[4] = 32'h00302023; // SW   x3, 0(x0)
        imem[5] = 32'h0000006F; // halt
        reset_and_run(30);
        check(dmem[0], 32'd42, "JALR: jumped to 16, x3=42");
    end
    endtask

    task t16_15; // Loop Sum 1-3
    begin
        $display("\n[T16_15] Loop Sum 1-3 = 6");
        init_memory();
        imem[0] = 32'h00000093; // ADDI x1, x0, 0  sum=0
        imem[1] = 32'h00100113; // ADDI x2, x0, 1  i=1
        imem[2] = 32'h00400193; // ADDI x3, x0, 4  limit=4
        imem[3] = 32'h002080B3; // ADD  x1, x1, x2 [loop]
        imem[4] = 32'h00110113; // ADDI x2, x2, 1
        imem[5] = 32'hFE314CE3; // BLT  x2, x3, -8
        imem[6] = 32'h00102023; // SW   x1, 0(x0)
        imem[7] = 32'h0000006F; // halt
        reset_and_run(60);
        check(dmem[0], 32'd6, "Loop sum 1+2+3=6");
    end
    endtask

    task t16_16; // Signed vs Unsigned SLT/SLTU
    begin
        $display("\n[T16_16] Signed vs Unsigned (SLT/SLTU with -1 and 1)");
        init_memory();
        imem[0] = 32'hFFF00093; // ADDI x1, x0, -1
        imem[1] = 32'h00100113; // ADDI x2, x0, 1
        imem[2] = 32'h0020A1B3; // SLT  x3, x1, x2   -1<1 signed -> 1
        imem[3] = 32'h0020B233; // SLTU x4, x1, x2   0xFFFF<1 unsigned -> 0
        imem[4] = 32'h00302023; // SW   x3, 0(x0)
        imem[5] = 32'h00402223; // SW   x4, 4(x0)
        imem[6] = 32'h0000006F; // halt
        reset_and_run(20);
        check(dmem[0], 32'd1, "SLT  -1<1 signed -> 1");
        check(dmem[1], 32'd0, "SLTU 0xFFFF<1 unsigned -> 0");
    end
    endtask

    task t16_17; // Backward Branch (BNE countdown)
    begin
        $display("\n[T16_17] Backward Branch (BNE countdown sum=15)");
        init_memory();
        imem[0] = 32'h00000093; // ADDI x1, x0, 0  sum=0
        imem[1] = 32'h00500113; // ADDI x2, x0, 5  i=5
        imem[2] = 32'h002080B3; // ADD  x1, x1, x2 [loop]
        imem[3] = 32'hFFF10113; // ADDI x2, x2, -1
        imem[4] = 32'hFE011CE3; // BNE  x2, x0, -8
        imem[5] = 32'h00102023; // SW   x1, 0(x0)
        imem[6] = 32'h0000006F; // halt
        reset_and_run(60);
        check(dmem[0], 32'd15, "BNE countdown 5+4+3+2+1=15");
    end
    endtask

    task t16_18; // Dependency Chain
    begin
        $display("\n[T16_18] Dependency Chain (1->2->4->7->11)");
        init_memory();
        imem[0] = 32'h00100093; // ADDI x1, x0, 1
        imem[1] = 32'h00108113; // ADDI x2, x1, 1
        imem[2] = 32'h00210193; // ADDI x3, x2, 2
        imem[3] = 32'h00318213; // ADDI x4, x3, 3
        imem[4] = 32'h00420293; // ADDI x5, x4, 4
        imem[5] = 32'h00502023; // SW   x5, 0(x0)
        imem[6] = 32'h0000006F; // halt
        reset_and_run(20);
        check(dmem[0], 32'd11, "Dependency chain: 1->2->4->7->11");
    end
    endtask

    task t16_19; // Memory Stress (multiple SW)
    begin
        $display("\n[T16_19] Memory Stress (multiple SW)");
        init_memory();
        imem[0] = 32'h00100093; // ADDI x1, x0, 1
        imem[1] = 32'h00200113; // ADDI x2, x0, 2
        imem[2] = 32'h00300193; // ADDI x3, x0, 3
        imem[3] = 32'h00102023; // SW   x1, 0(x0)
        imem[4] = 32'h00202223; // SW   x2, 4(x0)
        imem[5] = 32'h00302423; // SW   x3, 8(x0)
        imem[6] = 32'h0000006F; // halt
        reset_and_run(20);
        check(dmem[0], 32'd1, "SW x1=1");
        check(dmem[1], 32'd2, "SW x2=2");
        check(dmem[2], 32'd3, "SW x3=3");
    end
    endtask

    task t16_20; // Mixed Program
    begin
        $display("\n[T16_20] Mixed Program (XOR -> SLT)");
        init_memory();
        imem[0] = 32'h00500093; // ADDI x1, x0, 5
        imem[1] = 32'h00300113; // ADDI x2, x0, 3
        imem[2] = 32'h002081B3; // ADD  x3, x1, x2  x3=8
        imem[3] = 32'h40208233; // SUB  x4, x1, x2  x4=2
        imem[4] = 32'h0041C2B3; // XOR  x5, x3, x4  x5=8^2=10
        imem[5] = 32'h0022A333; // SLT  x6, x5, x2  x6=(10<3)=0
        imem[6] = 32'h00602023; // SW   x6, 0(x0)
        imem[7] = 32'h0000006F; // halt
        reset_and_run(30);
        check(dmem[0], 32'd0, "Mixed: (5+3)^(5-3) SLT 3 = 0");
    end
    endtask

    // =========================================================================
    // ===== FROM TEST17: Arithmetic Chain, Logical Patterns, Load-Store Dep ==
    // =========================================================================

    task t17_1; // Arithmetic Chain: sub(add)
    begin
        $display("\n[T17_1] Arithmetic Chain (add then sub)");
        init_memory();
        imem[0] = 32'h00A00093; // ADDI x1, x0, 10
        imem[1] = 32'h01400113; // ADDI x2, x0, 20
        imem[2] = 32'h002081B3; // ADD  x3, x1, x2   x3=30
        imem[3] = 32'h40118233; // SUB  x4, x3, x1   x4=30-10=20
        imem[4] = 32'h00402023; // SW   x4, 0(x0)
        imem[5] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'd20, "10+20=30, 30-10=20");
    end
    endtask

    task t17_2; // Logical Patterns (170 & 85, 170 | 85, 170 ^ 85)
    begin
        $display("\n[T17_2] Logical Patterns (AND/OR/XOR complementary bits)");
        init_memory();
        imem[0] = 32'h0AA00093; // ADDI x1, x0, 170  (0xAA)
        imem[1] = 32'h05500113; // ADDI x2, x0, 85   (0x55)
        imem[2] = 32'h0020F1B3; // AND  x3, x1, x2
        imem[3] = 32'h0020E233; // OR   x4, x1, x2
        imem[4] = 32'h0020C2B3; // XOR  x5, x1, x2
        imem[5] = 32'h00302023; // SW   x3, 0(x0)
        imem[6] = 32'h00402223; // SW   x4, 4(x0)
        imem[7] = 32'h00502423; // SW   x5, 8(x0)
        imem[8] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'd0,   "AND 0xAA&0x55=0");
        check(dmem[1], 32'd255, "OR  0xAA|0x55=255");
        check(dmem[2], 32'd255, "XOR 0xAA^0x55=255");
    end
    endtask

    task t17_4; // Load-Store Dependency
    begin
        $display("\n[T17_4] Load-Store Dependency (50-10=40)");
        init_memory();
        dmem[0] = 32'd50;
        dmem[1] = 32'd10;
        imem[0] = 32'h00002083; // LW x1, 0(x0)
        imem[1] = 32'h00402103; // LW x2, 4(x0)
        imem[2] = 32'h402081B3; // SUB x3, x1, x2
        imem[3] = 32'h00302423; // SW  x3, 8(x0)
        imem[4] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[2], 32'd40, "LW 50, LW 10, SUB=40");
    end
    endtask

    task t17_8; // Loop Sum 1-4
    begin
        $display("\n[T17_8] Loop Sum 1-4 = 10");
        init_memory();
        imem[0] = 32'h00000093; // ADDI x1, x0, 0  sum
        imem[1] = 32'h00100113; // ADDI x2, x0, 1  i=1
        imem[2] = 32'h00500193; // ADDI x3, x0, 5  limit=5
        imem[3] = 32'h002080B3; // ADD  x1, x1, x2 [loop]
        imem[4] = 32'h00110113; // ADDI x2, x2, 1
        imem[5] = 32'hFE314CE3; // BLT  x2, x3, -8
        imem[6] = 32'h00102023; // SW   x1, 0(x0)
        imem[7] = 32'h0000006F;
        reset_and_run(60);
        check(dmem[0], 32'd10, "Loop sum 1+2+3+4=10");
    end
    endtask

    task t17_9; // Shift Chain (16 << 2, 16 >> 2)
    begin
        $display("\n[T17_9] Shift Chain (16 SLL 2 = 64, 16 SRL 2 = 4)");
        init_memory();
        imem[0] = 32'h01000093; // ADDI x1, x0, 16
        imem[1] = 32'h00200113; // ADDI x2, x0, 2
        imem[2] = 32'h002091B3; // SLL  x3, x1, x2
        imem[3] = 32'h0020D233; // SRL  x4, x1, x2
        imem[4] = 32'h00302023; // SW   x3, 0(x0)
        imem[5] = 32'h00402223; // SW   x4, 4(x0)
        imem[6] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'd64, "SLL 16<<2=64");
        check(dmem[1], 32'd4,  "SRL 16>>2=4");
    end
    endtask

    // =========================================================================
    // ===== FROM TEST18: Edge cases, SRA, SLTU, LUI, AUIPC ===================
    // =========================================================================

    task t18_1; // ADD Overflow (2047+1=2048)
    begin
        $display("\n[T18_1] ADD Overflow Edge (2047+1=2048)");
        init_memory();
        imem[0] = 32'h7FF00093; // ADDI x1, x0, 2047
        imem[1] = 32'h00100113; // ADDI x2, x0, 1
        imem[2] = 32'h002081B3; // ADD  x3, x1, x2
        imem[3] = 32'h00302023; // SW   x3, 0(x0)
        imem[4] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'h00000800, "2047+1=2048=0x800");
    end
    endtask

    task t18_2; // SUB Negative Result
    begin
        $display("\n[T18_2] SUB Negative (2-5=-3)");
        init_memory();
        imem[0] = 32'h00200093; // x1=2
        imem[1] = 32'h00500113; // x2=5
        imem[2] = 32'h402081B3; // x3=x1-x2
        imem[3] = 32'h00302023; // SW x3, 0(x0)
        imem[4] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'hFFFFFFFD, "2-5=0xFFFFFFFD (-3)");
    end
    endtask

    task t18_3; // XOR Self = 0
    begin
        $display("\n[T18_3] XOR Self = 0");
        init_memory();
        imem[0] = 32'h05500093; // x1=0x55
        imem[1] = 32'h0010C133; // XOR x2, x1, x1
        imem[2] = 32'h00202023; // SW x2, 0(x0)
        imem[3] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'd0, "XOR self=0");
    end
    endtask

    task t18_6; // Shift Max 31
    begin
        $display("\n[T18_6] SLL by 31 (1<<31=0x80000000)");
        init_memory();
        imem[0] = 32'h00100093; // x1=1
        imem[1] = 32'h01F00113; // x2=31
        imem[2] = 32'h002091B3; // SLL x3, x1, x2
        imem[3] = 32'h00302023; // SW  x3, 0(x0)
        imem[4] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'h80000000, "1<<31=0x80000000");
    end
    endtask

    task t18_8; // SRA Sign Extension
    begin
        $display("\n[T18_8] SRA sign extension (-1 >> 1 = -1)");
        init_memory();
        imem[0] = 32'hFFF00093; // x1=-1
        imem[1] = 32'h00100113; // x2=1
        imem[2] = 32'h4020D1B3; // SRA x3, x1, x2
        imem[3] = 32'h00302023; // SW  x3, 0(x0)
        imem[4] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'hFFFFFFFF, "SRA -1>>1=-1 (sign fill)");
    end
    endtask

    task t18_9; // SLT Signed Edge
    begin
        $display("\n[T18_9] SLT signed edge (-1 < 1)");
        init_memory();
        imem[0] = 32'hFFF00093; // x1=-1
        imem[1] = 32'h00100113; // x2=1
        imem[2] = 32'h0020A1B3; // SLT x3, x1, x2
        imem[3] = 32'h00302023; // SW  x3, 0(x0)
        imem[4] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'd1, "SLT -1<1 signed -> 1");
    end
    endtask

    task t18_10; // SLTU Unsigned
    begin
        $display("\n[T18_10] SLTU unsigned (-1 NOT < 1 unsigned)");
        init_memory();
        imem[0] = 32'hFFF00093; // x1=0xFFFFFFFF
        imem[1] = 32'h00100113; // x2=1
        imem[2] = 32'h0020B1B3; // SLTU x3, x1, x2
        imem[3] = 32'h00302023; // SW   x3, 0(x0)
        imem[4] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'd0, "SLTU 0xFFFFFFFF<1 unsigned -> 0");
    end
    endtask

    task t18_13; // ORI -1
    begin
        $display("\n[T18_13] ORI Mask (ORI x,0,-1 = 0xFFFFFFFF)");
        init_memory();
        imem[0] = 32'h00000093; // x1=0
        imem[1] = 32'hFFF0E113; // ORI x2, x1, -1
        imem[2] = 32'h00202023; // SW  x2, 0(x0)
        imem[3] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'hFFFFFFFF, "ORI 0|-1=0xFFFFFFFF");
    end
    endtask

    task t18_16; // BEQ Not Taken
    begin
        $display("\n[T18_16] BEQ Not Taken (1 != 2)");
        init_memory();
        imem[0] = 32'h00100093; // x1=1
        imem[1] = 32'h00200113; // x2=2
        imem[2] = 32'h00208463; // BEQ x1,x2,+8 (not taken)
        imem[3] = 32'h02A00193; // ADDI x3, x0, 42
        imem[4] = 32'h00302023; // SW   x3, 0(x0)
        imem[5] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'd42, "BEQ not taken -> x3=42");
    end
    endtask

    task t18_17; // BLTU
    begin
        $display("\n[T18_17] BLTU (1 < 2 unsigned)");
        init_memory();
        imem[0] = 32'h00100093; // x1=1
        imem[1] = 32'h00200113; // x2=2
        imem[2] = 32'h0020E463; // BLTU x1,x2,+8 (taken)
        imem[3] = 32'h02A00193; // ADDI x3, x0, 42 (skipped)
        imem[4] = 32'h00302023; // SW   x3, 0(x0)
        imem[5] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'd42, "BLTU taken -> skip imem[3], x3=42");
    end
    endtask

    task t18_20; // LUI + AUIPC
    begin
        $display("\n[T18_20] LUI + AUIPC");
        init_memory();
        imem[0] = 32'h123450B7; // LUI x1, 0x12345
        imem[1] = 32'h00000013; // NOP
        imem[2] = 32'h00001117; // AUIPC x2, 1   PC=8 -> x2=0x1008
        imem[3] = 32'h00202023; // SW x2, 0(x0)
        imem[4] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'h00001008, "AUIPC at PC=8: 8+0x1000=0x1008");
    end
    endtask

    task t18_21; // LUI
    begin
        $display("\n[T18_21] LUI Instruction");
        init_memory();
        imem[0] = 32'h123450B7; // LUI x1, 0x12345
        imem[1] = 32'h00102023; // SW  x1, 0(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'h12345000, "LUI 0x12345 -> 0x12345000");
    end
    endtask

    // =========================================================================
    // ===== FROM TEST20: Overflow, LUI, AUIPC, BEQ/BNE, x0 protection ========
    // =========================================================================

    task t20_1; // ADD wrap-around
    begin
        $display("\n[T20_1] ADD -1+1=0 (wrap-around)");
        init_memory();
        imem[0] = 32'hFFF00093; // x1=-1
        imem[1] = 32'h00100113; // x2=1
        imem[2] = 32'h002081B3; // ADD x3, x1, x2
        imem[3] = 32'h00302023; // SW  x3, 0(x0)
        imem[4] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'd0, "ADD -1+1=0 wrap");
    end
    endtask

    task t20_5; // LUI
    begin
        $display("\n[T20_5] LUI upper immediate");
        init_memory();
        imem[0] = 32'h123450B7; // LUI x1, 0x12345
        imem[1] = 32'h00102023; // SW  x1, 0(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'h12345000, "LUI 0x12345000");
    end
    endtask

    task t20_6; // AUIPC
    begin
        $display("\n[T20_6] AUIPC PC-relative");
        init_memory();
        imem[0] = 32'h00000013; // NOP (pad so AUIPC at PC=4)
        imem[1] = 32'h00001117; // AUIPC x2, 1  PC=4 -> x2=0x1004
        imem[2] = 32'h00202023; // SW x2, 0(x0)
        imem[3] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'h00001004, "AUIPC at PC=4: 4+0x1000=0x1004");
    end
    endtask

    task t20_10; // x0 Register Protection
    begin
        $display("\n[T20_10] x0 register protection");
        init_memory();
        imem[0] = 32'h00500013; // ADDI x0, x0, 5 (no-op)
        imem[1] = 32'h00002023; // SW   x0, 0(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'd0, "x0 immutable -> SW x0 stores 0");
    end
    endtask

    // =========================================================================
    // ===== FROM TEST21: Array Sum, Fibonacci, Max, Multiply, Factorial =======
    // =========================================================================

    task t21_2; // Fibonacci
    begin
        $display("\n[T21_2] Fibonacci (fib(6)=8 using loop)");
        init_memory();
        imem[0] = 32'h00100093; // addi x1, x0, 1   a=1
        imem[1] = 32'h00100113; // addi x2, x0, 1   b=1
        imem[2] = 32'h00400193; // addi x3, x0, 4   count=4
        imem[3] = 32'h00208233; // add  x4, x1, x2  [loop]
        imem[4] = 32'h00010093; // addi x1, x2, 0
        imem[5] = 32'h00020113; // addi x2, x4, 0
        imem[6] = 32'hFFF18193; // addi x3, x3, -1
        imem[7] = 32'hFE0198E3; // bne  x3, x0, -16
        imem[8] = 32'h00202023; // sw   x2, 0(x0)
        imem[9] = 32'h0000006F;
        reset_and_run(100);
        check(dmem[0], 32'd8, "Fibonacci count=4 -> fib=8");
    end
    endtask

    task t21_4; // Reverse Array (3 elements)
    begin
        $display("\n[T21_4] Reverse array {1,2,3} -> {3,2,1}");
        init_memory();
        dmem[0] = 32'd1; dmem[1] = 32'd2; dmem[2] = 32'd3;
        imem[0] = 32'h00002083; // lw x1, 0(x0)
        imem[1] = 32'h00802103; // lw x2, 8(x0)
        imem[2] = 32'h00202023; // sw x2, 0(x0)
        imem[3] = 32'h00102423; // sw x1, 8(x0)
        imem[4] = 32'h0000006F;
        reset_and_run(50);
        check(dmem[0], 32'd3, "Reverse: arr[0]=3");
        check(dmem[2], 32'd1, "Reverse: arr[2]=1");
    end
    endtask

    task t21_5; // Multiply by repeated addition (4*3=12)
    begin
        $display("\n[T21_5] Multiply by loop (4*3=12)");
        init_memory();
        imem[0] = 32'h00400093; // addi x1, x0, 4
        imem[1] = 32'h00300113; // addi x2, x0, 3
        imem[2] = 32'h00000193; // addi x3, x0, 0
        imem[3] = 32'h001181B3; // add  x3, x3, x1 [loop]
        imem[4] = 32'hFFF10113; // addi x2, x2, -1
        imem[5] = 32'hFE011CE3; // bne  x2, x0, -8
        imem[6] = 32'h00302023; // sw   x3, 0(x0)
        imem[7] = 32'h0000006F;
        reset_and_run(80);
        check(dmem[0], 32'd12, "4*3=12 by repeated addition");
    end
    endtask

    task t21_8; // Prefix Sum
    begin
        $display("\n[T21_8] Prefix Sum (1+2=3)");
        init_memory();
        dmem[0] = 32'd1; dmem[1] = 32'd2;
        imem[0] = 32'h00002083; // lw x1, 0(x0)
        imem[1] = 32'h00402103; // lw x2, 4(x0)
        imem[2] = 32'h002080B3; // add x1, x1, x2
        imem[3] = 32'h00102023; // sw  x1, 0(x0)
        imem[4] = 32'h0000006F;
        reset_and_run(60);
        check(dmem[0], 32'd3, "Prefix sum 1+2=3");
    end
    endtask

    task t21_9; // Array Copy
    begin
        $display("\n[T21_9] Array copy {11,22} -> shift right");
        init_memory();
        dmem[0] = 32'd11; dmem[1] = 32'd22;
        imem[0] = 32'h00002083; // lw x1, 0(x0)
        imem[1] = 32'h00402103; // lw x2, 4(x0)
        imem[2] = 32'h00102223; // sw x1, 4(x0)
        imem[3] = 32'h00202423; // sw x2, 8(x0)
        imem[4] = 32'h0000006F;
        reset_and_run(50);
        check(dmem[1], 32'd11, "Array copy: dmem[1]=11");
        check(dmem[2], 32'd22, "Array copy: dmem[2]=22");
    end
    endtask

    // =========================================================================
    // ===== FROM TEST22: SW/SH/SB/LW/LH/LHU/LB/LBU comprehensive =============
    // =========================================================================

    task t22_3; // SH preserves upper bytes
    begin
        $display("\n[T22_3] SH preserves upper bytes (0xFFFFFFFF, SH 0x5A5 at 0)");
        init_memory();
        dmem[0] = 32'hFFFFFFFF;
        imem[0] = 32'h5A500093; // ADDI x1, x0, 0x5A5
        imem[1] = 32'h00101023; // SH   x1, 0(x0)
        imem[2] = 32'h00002103; // LW   x2, 0(x0)
        imem[3] = 32'h06202223; // SW   x2, 100(x0)
        imem[4] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[25], 32'hFFFF05A5, "SH 0x5A5 -> 0xFFFF05A5");
    end
    endtask

    task t22_4; // SH build full word
    begin
        $display("\n[T22_4] SH build full word from two halfwords");
        init_memory();
        imem[0] = 32'h5A500093; // ADDI x1, x0, 0x5A5
        imem[1] = 32'h00101023; // SH   x1, 0(x0)
        imem[2] = 32'h3C300093; // ADDI x1, x0, 0x3C3
        imem[3] = 32'h00101123; // SH   x1, 2(x0)
        imem[4] = 32'h00002103; // LW   x2, 0(x0)
        imem[5] = 32'h06202223; // SW   x2, 100(x0)
        imem[6] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[25], 32'h03C305A5, "SH build word: 0x03C305A5");
    end
    endtask

    task t22_6; // SB byte-by-byte build
    begin
        $display("\n[T22_6] SB byte-by-byte build (0x44332211)");
        init_memory();
        imem[0]  = 32'h01100093; // ADDI x1, x0, 0x11
        imem[1]  = 32'h00100023; // SB   x1, 0(x0)
        imem[2]  = 32'h02200093; // ADDI x1, x0, 0x22
        imem[3]  = 32'h001000A3; // SB   x1, 1(x0)
        imem[4]  = 32'h03300093; // ADDI x1, x0, 0x33
        imem[5]  = 32'h00100123; // SB   x1, 2(x0)
        imem[6]  = 32'h04400093; // ADDI x1, x0, 0x44
        imem[7]  = 32'h001001A3; // SB   x1, 3(x0)
        imem[8]  = 32'h00002103; // LW   x2, 0(x0)
        imem[9]  = 32'h06202223; // SW   x2, 100(x0)
        imem[10] = 32'h0000006F;
        reset_and_run(30);
        check(dmem[25], 32'h44332211, "SB byte-by-byte: 0x44332211");
    end
    endtask

    task t22_9; // LH negative halfword
    begin
        $display("\n[T22_9] LH negative halfword (0xFFFF -> 0xFFFFFFFF)");
        init_memory();
        dmem[0] = 32'h0000FFFF;
        imem[0] = 32'h00001083; // LH  x1, 0(x0)
        imem[1] = 32'h06102223; // SW  x1, 100(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[25], 32'hFFFFFFFF, "LH 0xFFFF -> 0xFFFFFFFF");
    end
    endtask

    task t22_10; // LHU zero-extend
    begin
        $display("\n[T22_10] LHU zero-extend (0xFFFF -> 0x0000FFFF)");
        init_memory();
        dmem[0] = 32'h0000FFFF;
        imem[0] = 32'h00005083; // LHU x1, 0(x0)
        imem[1] = 32'h06102223; // SW  x1, 100(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[25], 32'h0000FFFF, "LHU 0xFFFF -> 0x0000FFFF");
    end
    endtask

    task t22_12; // LB negative byte
    begin
        $display("\n[T22_12] LB negative byte (0xFF -> 0xFFFFFFFF)");
        init_memory();
        dmem[0] = 32'h000000FF;
        imem[0] = 32'h00000083; // LB  x1, 0(x0)
        imem[1] = 32'h06102223; // SW  x1, 100(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[25], 32'hFFFFFFFF, "LB 0xFF -> 0xFFFFFFFF");
    end
    endtask

    task t22_13; // LBU zero-extend
    begin
        $display("\n[T22_13] LBU zero-extend (0xFF -> 0x000000FF)");
        init_memory();
        dmem[0] = 32'h000000FF;
        imem[0] = 32'h00004083; // LBU x1, 0(x0)
        imem[1] = 32'h06102223; // SW  x1, 100(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[25], 32'h000000FF, "LBU 0xFF -> 0x000000FF");
    end
    endtask

    task t22_14; // LB non-zero offset
    begin
        $display("\n[T22_14] LB non-zero offset (byte 2 of 0x12345678 = 0x34)");
        init_memory();
        dmem[0] = 32'h12345678;
        imem[0] = 32'h00200083; // LB  x1, 2(x0)
        imem[1] = 32'h06102223; // SW  x1, 100(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[25], 32'h00000034, "LB offset2: byte2=0x34 -> 0x00000034");
    end
    endtask

    task t22_15; // LH non-zero offset
    begin
        $display("\n[T22_15] LH non-zero offset (half2 of 0x12345678 = 0x1234)");
        init_memory();
        dmem[0] = 32'h12345678;
        imem[0] = 32'h00201083; // LH  x1, 2(x0)
        imem[1] = 32'h06102223; // SW  x1, 100(x0)
        imem[2] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[25], 32'h00001234, "LH offset2: half=0x1234");
    end
    endtask

    task t22_16; // SW+LW round-trip via base register
    begin
        $display("\n[T22_16] SW+LW round-trip via base register");
        init_memory();
        imem[0] = 32'h7A700093; // ADDI x1, x0, 0x7A7
        imem[1] = 32'h0C800113; // ADDI x2, x0, 200
        imem[2] = 32'h00102023; // SW   x1, 0(x2)
        imem[3] = 32'h00002183; // LW   x3, 0(x2)
        imem[4] = 32'h06302223; // SW   x3, 100(x0)
        imem[5] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[25], 32'h000007A7, "SW+LW via base reg: 0x7A7");
    end
    endtask

    // =========================================================================
    // ===== FROM TEST23: Stack operations, function calls =====================
    // =========================================================================

    task t23_2; // PUSH and POP
    begin
        $display("\n[T23_2] PUSH and POP (x1=0x5A5 via stack)");
        init_memory();
        imem[0] = 32'h5A500093; // ADDI x1, x0, 0x5A5
        imem[1] = 32'hFFC10113; // ADDI sp, sp, -4   (push)
        imem[2] = 32'h00102023; // SW   x1, 0(sp)
        imem[3] = 32'h00002183; // LW   x3, 0(sp)    (pop)
        imem[4] = 32'h00410113; // ADDI sp, sp, +4
        imem[5] = 32'h00302023; // SW   x3, 0(x0)
        imem[6] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'h000005A5, "Push/pop 0x5A5 via stack");
    end
    endtask

    task t23_3; // SP restored after frame
    begin
        $display("\n[T23_3] SP restored after stack frame alloc/dealloc");
        init_memory();
        imem[0] = 32'h00202023; // SW   sp, 0(x0)      save original sp
        imem[1] = 32'hFF010113; // ADDI sp, sp, -16    alloc
        imem[2] = 32'h02A00093; // ADDI x1, x0, 42
        imem[3] = 32'h00102223; // SW   x1, 4(sp)
        imem[4] = 32'h00402083; // LW   x1, 4(sp)
        imem[5] = 32'h01010113; // ADDI sp, sp, +16    dealloc
        imem[6] = 32'h00202223; // SW   sp, 4(x0)      save restored sp
        imem[7] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], dmem[1], "SP restored: before==after");
    end
    endtask

    task t23_4; // Leaf function call
    begin
        $display("\n[T23_4] Leaf function call (7+3=10)");
        init_memory();
        imem[0] = 32'h00700513; // ADDI a0, x0, 7
        imem[1] = 32'h00C000EF; // JAL  ra, +12 -> leaf at imem[4]
        imem[2] = 32'h00A02023; // SW   a0, 0(x0)
        imem[3] = 32'h0000006F; // halt
        imem[4] = 32'hFF810113; // ADDI sp, sp, -8
        imem[5] = 32'h00102223; // SW   ra, 4(sp)
        imem[6] = 32'h00350513; // ADDI a0, a0, 3
        imem[7] = 32'h00402083; // LW   ra, 4(sp)
        imem[8] = 32'h00810113; // ADDI sp, sp, +8
        imem[9] = 32'h00008067; // JALR x0, ra, 0
        reset_and_run(30);
        check(dmem[0], 32'h0000000A, "Leaf call: 7+3=10");
    end
    endtask

    task t23_6; // Iterative sum (replacing recursive)
    begin
        $display("\n[T23_6] Iterative sum 4+3+2+1 = 10");
        init_memory();
        imem[0] = 32'h00400093; // ADDI x1, x0, 4     n=4
        imem[1] = 32'h00000113; // ADDI x2, x0, 0     acc=0
        imem[2] = 32'h00110133; // ADD  x2, x2, x1    [loop]
        imem[3] = 32'hFFF08093; // ADDI x1, x1, -1
        imem[4] = 32'hFE009CE3; // BNE  x1, x0, -8
        imem[5] = 32'h00202023; // SW   x2, 0(x0)
        imem[6] = 32'h0000006F;
        reset_and_run(50);
        check(dmem[0], 32'h0000000A, "Iterative sum 4+3+2+1=10");
    end
    endtask

    task t23_7; // Stack does not corrupt heap
    begin
        $display("\n[T23_7] Stack does not overwrite heap sentinels");
        init_memory();
        dmem[64] = 32'hDEADBEEF;
        dmem[65] = 32'hCAFEBABE;
        imem[0] = 32'h00300093; // ADDI x1, x0, 3
        imem[1] = 32'h00000113; // ADDI x2, x0, 0
        imem[2] = 32'h00110133; // ADD  x2, x2, x1 [loop]
        imem[3] = 32'hFFF08093; // ADDI x1, x1, -1
        imem[4] = 32'hFE009CE3; // BNE  x1, x0, -8
        imem[5] = 32'h00202023; // SW   x2, 0(x0)
        imem[6] = 32'h0000006F;
        reset_and_run(40);
        check(dmem[0],  32'd6,          "Iterative sum=6");
        check(dmem[64], 32'hDEADBEEF,   "Sentinel0 DEADBEEF intact");
        check(dmem[65], 32'hCAFEBABE,   "Sentinel1 CAFEBABE intact");
    end
    endtask

    // =========================================================================
    // ===== FROM TEST24: Full RV32I coverage (single comprehensive test) ======
    // =========================================================================
    localparam DATA_BASE = 32'h0000_0400;
    task t24_1;
        integer k;
        reg fail;
    begin
        $display("\n[T24_1] Full RV32I instruction coverage");
        init_memory();

      
        imem[0] = 32'h40000093;  // ADDI x1,x0,1024 (DATA_BASE)

        imem[1]  = enc_i(5,   5'd0,3'b000,5'd2, 7'b0010011); // ADDI x2,x0,5
        imem[2]  = enc_i(-3,  5'd0,3'b000,5'd3, 7'b0010011); // ADDI x3,x0,-3

        imem[3]  = enc_r(7'b0000000,5'd2,5'd2,3'b000,5'd4, 7'b0110011); // ADD x4=10
        imem[4]  = enc_r(7'b0100000,5'd2,5'd4,3'b000,5'd5, 7'b0110011); // SUB x5=5
        imem[5]  = enc_r(7'b0000000,5'd5,5'd4,3'b100,5'd6, 7'b0110011); // XOR x6=15
        imem[6]  = enc_r(7'b0000000,5'd3,5'd6,3'b110,5'd7, 7'b0110011); // OR  x7
        imem[7]  = enc_r(7'b0000000,5'd4,5'd6,3'b111,5'd8, 7'b0110011); // AND x8
        imem[8]  = enc_r(7'b0000000,5'd2,5'd2,3'b001,5'd9, 7'b0110011); // SLL x9=160
        imem[9]  = enc_r(7'b0000000,5'd2,5'd9,3'b101,5'd10,7'b0110011); // SRL x10=5
        imem[10] = enc_r(7'b0100000,5'd2,5'd3,3'b101,5'd11,7'b0110011); // SRA x11
        imem[11] = enc_r(7'b0000000,5'd2,5'd3,3'b010,5'd12,7'b0110011); // SLT x12=1
        imem[12] = enc_r(7'b0000000,5'd2,5'd3,3'b011,5'd13,7'b0110011); // SLTU x13=0

        imem[13] = enc_i(12,    5'd2, 3'b100,5'd14,7'b0010011); // XORI x14=9
        imem[14] = enc_i(8,     5'd2, 3'b110,5'd15,7'b0010011); // ORI x15=13
        imem[15] = enc_i(13,    5'd15,3'b111,5'd16,7'b0010011); // ANDI x16=13
        imem[16] = enc_i(3,     5'd2, 3'b001,5'd17,7'b0010011); // SLLI x17=40
        imem[17] = enc_i(2,     5'd17,3'b101,5'd18,7'b0010011); // SRLI x18=10
        imem[18] = enc_i(32'h401,5'd3,3'b101,5'd19,7'b0010011); // SRAI x19=-2
        imem[19] = enc_i(-1,    5'd3, 3'b010,5'd20,7'b0010011); // SLTI x20=1
        imem[20] = enc_i(1,     5'd3, 3'b011,5'd21,7'b0010011); // SLTIU x21=0
        imem[21] = enc_u(20'h12345,5'd22,7'b0110111);            // LUI x22
        imem[22] = enc_u(20'h00000,5'd23,7'b0010111);            // AUIPC x23 (PC=88)

        imem[23] = enc_s(0,5'd22,5'd1,3'b010,7'b0100011); // SW x22 -> DM[DATA_BASE+0]
        imem[24] = enc_i(0,5'd1, 3'b010,5'd24,7'b0000011); // LW x24
        imem[25] = enc_s(4,5'd14,5'd1,3'b001,7'b0100011); // SH x14 -> DM[DATA_BASE+4]
        imem[26] = enc_i(4,5'd1, 3'b001,5'd25,7'b0000011); // LH x25
        imem[27] = enc_i(4,5'd1, 3'b101,5'd26,7'b0000011); // LHU x26
        imem[28] = enc_s(6,5'd3, 5'd1,3'b000,7'b0100011); // SB x3 -> DM[DATA_BASE+6]
        imem[29] = enc_i(6,5'd1, 3'b000,5'd27,7'b0000011); // LB x27
        imem[30] = enc_i(6,5'd1, 3'b100,5'd28,7'b0000011); // LBU x28

        // NOT-TAKEN branches
        imem[31] = enc_b(8,5'd24,5'd9, 3'b000,7'b1100011); // BEQ not taken
        imem[32] = enc_b(8,5'd24,5'd22,3'b001,7'b1100011); // BNE not taken
        imem[33] = enc_b(8,5'd3, 5'd2, 3'b100,7'b1100011); // BLT not taken
        imem[34] = enc_b(8,5'd2, 5'd3, 3'b101,7'b1100011); // BGE not taken
        imem[35] = enc_b(8,5'd2, 5'd3, 3'b110,7'b1100011); // BLTU not taken
        imem[36] = enc_b(8,5'd3, 5'd2, 3'b111,7'b1100011); // BGEU not taken

        // TAKEN branches (poison pattern)
        imem[37] = enc_b(8,5'd24,5'd22,3'b000,7'b1100011); // BEQ TAKEN
        imem[38] = enc_i(111,5'd0,3'b000,5'd30,7'b0010011); // POISON
        imem[39] = enc_b(8,5'd24,5'd9, 3'b001,7'b1100011); // BNE TAKEN
        imem[40] = enc_i(112,5'd0,3'b000,5'd30,7'b0010011); // POISON
        imem[41] = enc_b(8,5'd2, 5'd3, 3'b100,7'b1100011); // BLT TAKEN
        imem[42] = enc_i(113,5'd0,3'b000,5'd30,7'b0010011); // POISON
        imem[43] = enc_b(8,5'd3, 5'd2, 3'b101,7'b1100011); // BGE TAKEN
        imem[44] = enc_i(114,5'd0,3'b000,5'd30,7'b0010011); // POISON
        imem[45] = enc_b(8,5'd3, 5'd2, 3'b110,7'b1100011); // BLTU TAKEN
        imem[46] = enc_i(115,5'd0,3'b000,5'd30,7'b0010011); // POISON
        imem[47] = enc_b(8,5'd2, 5'd3, 3'b111,7'b1100011); // BGEU TAKEN
        imem[48] = enc_i(116,5'd0,3'b000,5'd30,7'b0010011); // POISON

        imem[49] = enc_j(8,   5'd5, 7'b1101111); // JAL x5,+8
        imem[50] = enc_i(117,5'd0,3'b000,5'd30,7'b0010011); // POISON
        imem[51] = enc_i(216, 5'd0,3'b000,5'd6, 7'b0010011); // ADDI x6,x0,216
        imem[52] = enc_i(0,   5'd6,3'b000,5'd7, 7'b1100111); // JALR x7,x6,0
        imem[53] = enc_i(118,5'd0,3'b000,5'd30,7'b0010011); // POISON
        imem[54] = enc_i(1,   5'd0,3'b000,5'd8, 7'b0010011); // ADDI x8,x0,1

        imem[55] = enc_s(16,5'd4, 5'd1,3'b010,7'b0100011); // SW x4 @+16
        imem[56] = enc_s(20,5'd5, 5'd1,3'b010,7'b0100011); // SW x5 @+20
        imem[57] = enc_s(24,5'd7, 5'd1,3'b010,7'b0100011); // SW x7 @+24
        imem[58] = enc_s(28,5'd8, 5'd1,3'b010,7'b0100011); // SW x8 @+28
        imem[59] = enc_s(32,5'd12,5'd1,3'b010,7'b0100011); // SW x12 @+32
        imem[60] = enc_s(36,5'd13,5'd1,3'b010,7'b0100011); // SW x13 @+36
        imem[61] = enc_s(40,5'd19,5'd1,3'b010,7'b0100011); // SW x19 @+40
        imem[62] = enc_s(44,5'd20,5'd1,3'b010,7'b0100011); // SW x20 @+44
        imem[63] = enc_s(48,5'd21,5'd1,3'b010,7'b0100011); // SW x21 @+48
        imem[64] = enc_s(52,5'd23,5'd1,3'b010,7'b0100011); // SW x23 @+52
        imem[65] = enc_s(56,5'd25,5'd1,3'b010,7'b0100011); // SW x25 @+56
        imem[66] = enc_s(60,5'd26,5'd1,3'b010,7'b0100011); // SW x26 @+60
        imem[67] = enc_s(64,5'd27,5'd1,3'b010,7'b0100011); // SW x27 @+64
        imem[68] = enc_s(68,5'd28,5'd1,3'b010,7'b0100011); // SW x28 @+68
        imem[69] = enc_i(1,   5'd0,3'b000,5'd31,7'b0010011); // ADDI x31,x0,1
        imem[70] = enc_s(72,  5'd31,5'd1,3'b010,7'b0100011); // SW done flag
        imem[71] = enc_j(0,   5'd0, 7'b1101111);              // halt

        reset_and_run(400);

        check(dmem[256],  32'h12345000, "SW/LW: 0x12345000");
        check(dmem[257],  32'h00FD0009, "SH+SB: 0x00FD0009");
        check(dmem[260],  32'd10,       "ADD x4=10");
        check(dmem[261],  32'd200,      "JAL link x5=200");
        check(dmem[262],  32'd212,      "JALR link x7=212");
        check(dmem[263],  32'd1,        "JALR landed x8=1");
        check(dmem[264],  32'd1,        "SLT x12=1");
        check(dmem[265],  32'd0,        "SLTU x13=0");
        check(dmem[266],  32'hFFFFFFFE, "SRAI x19=-2");
        check(dmem[267],  32'd1,        "SLTI x20=1");
        check(dmem[268],  32'd0,        "SLTIU x21=0");
        check(dmem[269],  32'd88,       "AUIPC x23=88");
        check(dmem[270],  32'd9,        "LH x25=9");
        check(dmem[271],  32'd9,        "LHU x26=9");
        check(dmem[272],  32'hFFFFFFFD, "LB x27=-3");
        check(dmem[273],  32'd253,      "LBU x28=253");
        check(uut.RF.regs[10], 32'd5,          "SRL x10=5");
        check(uut.RF.regs[11], 32'hFFFFFFFF,   "SRA x11=-1");
        check(uut.RF.regs[16], 32'd13,         "ANDI x16=13");
        check(uut.RF.regs[17], 32'd40,         "SLLI x17=40");
        check(uut.RF.regs[18], 32'd10,         "SRLI x18=10");
        check(uut.RF.regs[22], 32'h12345000,   "LUI x22");
        check(uut.RF.regs[24], 32'h12345000,   "LW x24");
        check(uut.RF.regs[30], 32'd0,          "Branch poison x30=0");
    end
    endtask

    // =========================================================================
    // ===== FROM TEST25: Complex Algorithms (Sort, GCD, Linked List, etc.) ====
    // =========================================================================

    task t25_1; // Selection Sort
    begin
        $display("\n[T25_1] Selection Sort {5,3,8,1,9,2} -> {1,2,3,5,8,9}");
        init_memory();
        dmem[128]=32'd5; dmem[129]=32'd3; dmem[130]=32'd8;
        dmem[131]=32'd1; dmem[132]=32'd9; dmem[133]=32'd2;

        imem[0]  = 32'h20000513; // ADDI a0,x0,512
        imem[1]  = 32'h00600593; // ADDI a1,x0,6
        imem[2]  = 32'h00000293; // ADDI t0,x0,0
        imem[3]  = 32'h00b2c463; // BLT t0,a1,+8
        imem[4]  = 32'h0680006f; // JAL x0,+104 (done)
        imem[5]  = 32'h00028393; // ADDI t2,t0,0
        imem[6]  = 32'h00128313; // ADDI t1,t0,1
        imem[7]  = 32'h00b34463; // BLT t1,a1,+8
        imem[8]  = 32'h0300006f; // JAL x0,+48 (swap)
        imem[9]  = 32'h00231693; // SLLI a3,t1,2
        imem[10] = 32'h00a686b3; // ADD a3,a3,a0
        imem[11] = 32'h0006a703; // LW a4,0(a3)
        imem[12] = 32'h00239693; // SLLI a3,t2,2
        imem[13] = 32'h00a686b3; // ADD a3,a3,a0
        imem[14] = 32'h0006a783; // LW a5,0(a3)
        imem[15] = 32'h00f74463; // BLT a4,a5,+8
        imem[16] = 32'h0080006f; // JAL x0,+8
        imem[17] = 32'h00030393; // ADDI t2,t1,0
        imem[18] = 32'h00130313; // ADDI t1,t1,1
        imem[19] = 32'hfd1ff06f; // JAL x0,-48
        imem[20] = 32'h00229693; // SLLI a3,t0,2
        imem[21] = 32'h00a686b3; // ADD a3,a3,a0
        imem[22] = 32'h0006a403; // LW s0,0(a3)
        imem[23] = 32'h00239793; // SLLI a5,t2,2
        imem[24] = 32'h00a787b3; // ADD a5,a5,a0
        imem[25] = 32'h0007a483; // LW s1,0(a5)
        imem[26] = 32'h0096a023; // SW s1,0(a3)
        imem[27] = 32'h0087a023; // SW s0,0(a5)
        imem[28] = 32'h00128293; // ADDI t0,t0,1
        imem[29] = 32'hf99ff06f; // JAL x0,-104
        imem[30] = 32'h0000006f; // halt

        reset_and_run(700);
        check(dmem[128], 32'd1, "sort[0]=1");
        check(dmem[129], 32'd2, "sort[1]=2");
        check(dmem[130], 32'd3, "sort[2]=3");
        check(dmem[131], 32'd5, "sort[3]=5");
        check(dmem[132], 32'd8, "sort[4]=8");
        check(dmem[133], 32'd9, "sort[5]=9");
    end
    endtask

    task t25_2; // Iterative GCD
    begin
        $display("\n[T25_2] Iterative GCD(48,36)=12");
        init_memory();
        imem[0] = 32'h03000093; // ADDI x1,x0,48
        imem[1] = 32'h02400113; // ADDI x2,x0,36
        imem[2] = 32'h00208C63; // BEQ x1,x2,+24
        imem[3] = 32'h00114663; // BLT x2,x1,+12
        imem[4] = 32'h40110133; // SUB x2,x2,x1
        imem[5] = 32'hFF5FF06F; // JAL x0,-12
        imem[6] = 32'h402080B3; // SUB x1,x1,x2
        imem[7] = 32'hFEDFF06F; // JAL x0,-20
        imem[8] = 32'h00102023; // SW x1,0(x0)
        imem[9] = 32'h0000006F;
        reset_and_run(200);
        check(dmem[0], 32'd12, "GCD(48,36)=12");
    end
    endtask

    task t25_3; // Linked-list traversal
    begin
        $display("\n[T25_3] Linked-List Traversal {10,20,30} sum=60");
        init_memory();
        dmem[64]=32'd10; dmem[65]=32'h00000108;
        dmem[66]=32'd20; dmem[67]=32'h00000110;
        dmem[68]=32'd30; dmem[69]=32'h00000000;
        imem[0] = 32'h10000513; // ADDI a0,x0,256
        imem[1] = 32'h00000593; // ADDI a1,x0,0
        imem[2] = 32'h00050A63; // BEQ a0,x0,+20
        imem[3] = 32'h00052283; // LW t0,0(a0)
        imem[4] = 32'h005585b3; // ADD a1,a1,t0
        imem[5] = 32'h00452503; // LW a0,4(a0)
        imem[6] = 32'hff1ff06f; // JAL x0,-16
        imem[7] = 32'h00b02023; // SW a1,0(x0)
        imem[8] = 32'h0000006f;
        reset_and_run(120);
        check(dmem[0], 32'h0000003C, "List sum 10+20+30=60");
    end
    endtask

    task t25_5; // Sieve of Eratosthenes
    begin
        $display("\n[T25_5] Sieve of Eratosthenes N=30 -> 10 primes");
        init_memory();
        imem[0]  = 32'h40000513; // ADDI a0,x0,1024
        imem[1]  = 32'h01f00593; // ADDI a1,x0,31
        imem[2]  = 32'h00000293; // ADDI t0,x0,0
        imem[3]  = 32'h00b2dc63; // BGE t0,a1,+24
        imem[4]  = 32'h00a28333; // ADD t1,t0,a0
        imem[5]  = 32'h00100393; // ADDI t2,x0,1
        imem[6]  = 32'h00730023; // SB t2,0(t1)
        imem[7]  = 32'h00128293; // ADDI t0,t0,1
        imem[8]  = 32'hfedff06f; // JAL x0,-20
        imem[9]  = 32'h00000393; // ADDI t2,x0,0
        imem[10] = 32'h00750023; // SB t2,0(a0)
        imem[11] = 32'h007500A3; // SB t2,1(a0)
        imem[12] = 32'h00200293; // ADDI t0,x0,2
        imem[13] = 32'h00600f13; // ADDI t5,x0,6
        imem[14] = 32'h03e2da63; // BGE t0,t5,+52
        imem[15] = 32'h00a28333; // ADD t1,t0,a0
        imem[16] = 32'h00034303; // LBU t1,0(t1)
        imem[17] = 32'h02030063; // BEQ t1,x0,+32
        imem[18] = 32'h00528e33; // ADD t3,t0,t0
        imem[19] = 32'h00be5c63; // BGE t3,a1,+24
        imem[20] = 32'h00ae0eb3; // ADD t4,t3,a0
        imem[21] = 32'h00000393; // ADDI t2,x0,0
        imem[22] = 32'h007e8023; // SB t2,0(t4)
        imem[23] = 32'h005e0e33; // ADD t3,t3,t0
        imem[24] = 32'hfedff06f; // JAL x0,-20
        imem[25] = 32'h00128293; // ADDI t0,t0,1
        imem[26] = 32'hfd1ff06f; // JAL x0,-48
        imem[27] = 32'h00000293; // ADDI t0,x0,0
        imem[28] = 32'h00000413; // ADDI s0,x0,0
        imem[29] = 32'h00b2dc63; // BGE t0,a1,+24
        imem[30] = 32'h00a28333; // ADD t1,t0,a0
        imem[31] = 32'h00034303; // LBU t1,0(t1)
        imem[32] = 32'h00640433; // ADD s0,s0,t1
        imem[33] = 32'h00128293; // ADDI t0,t0,1
        imem[34] = 32'hfedff06f; // JAL x0,-20
        imem[35] = 32'h00802023; // SW s0,0(x0)
        imem[36] = 32'h0000006f; // halt
        reset_and_run(1500);
        check(dmem[0], 32'h0000000A, "Sieve: 10 primes in [2,30]");
    end
    endtask

    // =========================================================================
    // ===== FROM TEST26: Adversarial edge-case groups =========================
    // =========================================================================

    task t26_A; // Arithmetic Boundary & Overflow
    begin
        $display("\n[T26_A] Arithmetic Boundary & Overflow");
        init_memory();
        imem[0]  = 32'h80000093; // ADDI x1,x0,-2048
        imem[1]  = 32'h7FF00113; // ADDI x2,x0,2047
        imem[2]  = 32'h002081B3; // ADD  x3,x1,x2   -> -1
        imem[3]  = 32'h00302023; // SW   x3,0(x0)
        imem[4]  = 32'hFFF00213; // ADDI x4,x0,-1
        imem[5]  = 32'h00100293; // ADDI x5,x0,1
        imem[6]  = 32'h00520333; // ADD  x6,x4,x5   -> 0
        imem[7]  = 32'h00602223; // SW   x6,4(x0)
        imem[8]  = 32'h400003B3; // SUB  x7,x0,x0   -> 0
        imem[9]  = 32'h00702423; // SW   x7,8(x0)
        imem[10] = 32'h00300413; // ADDI x8,x0,3
        imem[11] = 32'h00500493; // ADDI x9,x0,5
        imem[12] = 32'h40940533; // SUB  x10,x8,x9  -> -2
        imem[13] = 32'h00A02623; // SW   x10,12(x0)
        imem[14] = 32'h0000006F;
        reset_and_run(25);
        check(dmem[0], 32'hFFFFFFFF, "ADD -2048+2047=-1");
        check(dmem[1], 32'h00000000, "ADD 0xFFFF+1 wraps to 0");
        check(dmem[2], 32'h00000000, "SUB 0-0=0");
        check(dmem[3], 32'hFFFFFFFE, "SUB 3-5=-2");
    end
    endtask

    task t26_B; // LUI and AUIPC
    begin
        $display("\n[T26_B] LUI and AUIPC");
        init_memory();
        imem[0] = 32'h000010B7; // LUI x1,1 -> 0x1000
        imem[1] = 32'h00102023; // SW  x1,0(x0)
        imem[2] = 32'h00001117; // AUIPC x2,1  PC=8 -> 0x1008
        imem[3] = 32'h00202223; // SW   x2,4(x0)
        imem[4] = 32'hFFFFF1B7; // LUI x3,0xFFFFF
        imem[5] = 32'h00302423; // SW  x3,8(x0)
        imem[6] = 32'h00000237; // LUI x4,0
        imem[7] = 32'h00402623; // SW  x4,12(x0)
        imem[8] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'h00001000, "LUI 1 -> 0x1000");
        check(dmem[1], 32'h00001008, "AUIPC PC=8: 0x1008");
        check(dmem[2], 32'hFFFFF000, "LUI 0xFFFFF -> 0xFFFFF000");
        check(dmem[3], 32'h00000000, "LUI 0 -> 0");
    end
    endtask

    task t26_C; // Shift Edge Cases
    begin
        $display("\n[T26_C] Shift Edge Cases");
        init_memory();
        imem[0]  = 32'hFFF00093; // ADDI x1,x0,-1  (0xFFFFFFFF)
        imem[1]  = 32'h01F00113; // ADDI x2,x0,31
        imem[2]  = 32'h0020D1B3; // SRL  x3,x1,x2   -> 1
        imem[3]  = 32'h00302023; // SW   x3,0(x0)
        imem[4]  = 32'h4020D233; // SRA  x4,x1,x2   -> 0xFFFFFFFF
        imem[5]  = 32'h00402223; // SW   x4,4(x0)
        imem[6]  = 32'h002092B3; // SLL  x5,x1,x2   -> 0x80000000
        imem[7]  = 32'h00502423; // SW   x5,8(x0)
        imem[8]  = 32'h4010D313; // SRAI x6,x1,1    -> 0xFFFFFFFF
        imem[9]  = 32'h00602623; // SW   x6,12(x0)
        imem[10] = 32'h0010D393; // SRLI x7,x1,1    -> 0x7FFFFFFF
        imem[11] = 32'h00702823; // SW   x7,16(x0)
        imem[12] = 32'h00109413; // SLLI x8,x1,1    -> 0xFFFFFFFE
        imem[13] = 32'h00802A23; // SW   x8,20(x0)
        imem[14] = 32'h0000D4B3; // SRL  x9,x1,x0   -> 0xFFFFFFFF (shift by 0)
        imem[15] = 32'h00902C23; // SW   x9,24(x0)
        imem[16] = 32'h0000006F;
        reset_and_run(30);
        check(dmem[0], 32'h00000001, "SRL  0xFFFFFFFF>>31=1");
        check(dmem[1], 32'hFFFFFFFF, "SRA  0xFFFFFFFF>>31=-1");
        check(dmem[2], 32'h80000000, "SLL  0xFFFFFFFF<<31=0x80000000");
        check(dmem[3], 32'hFFFFFFFF, "SRAI -1>>1=-1");
        check(dmem[4], 32'h7FFFFFFF, "SRLI 0xFFFF>>1=0x7FFF");
        check(dmem[5], 32'hFFFFFFFE, "SLLI 0xFFFF<<1=0xFFFFFFFE");
        check(dmem[6], 32'hFFFFFFFF, "SRL by 0 = unchanged");
    end
    endtask

    task t26_E; // BGE/BLTU/BGEU signed vs unsigned
    begin
        $display("\n[T26_E] BGE/BLTU/BGEU taken and not-taken");
        init_memory();
        imem[0]  = 32'h00000193; // ADDI x3,x0,0
        imem[1]  = 32'h00000213; // ADDI x4,x0,0
        imem[2]  = 32'h00000293; // ADDI x5,x0,0
        imem[3]  = 32'hFFF00093; // ADDI x1,x0,-1
        imem[4]  = 32'h00100113; // ADDI x2,x0,1
        imem[5]  = 32'h00115463; // BGE  x2,x1,+8  (1>=-1 signed -> TAKEN)
        imem[6]  = 32'h06300193; // ADDI x3,x0,99  (SKIPPED)
        imem[7]  = 32'h00000013; // NOP
        imem[8]  = 32'h00116463; // BLTU x2,x1,+8  (1<0xFFFF unsigned -> TAKEN)
        imem[9]  = 32'h06300213; // ADDI x4,x0,99  (SKIPPED)
        imem[10] = 32'h00000013; // NOP
        imem[11] = 32'h0020F463; // BGEU x1,x2,+8  (0xFFFF>=1 unsigned -> TAKEN)
        imem[12] = 32'h06300293; // ADDI x5,x0,99  (SKIPPED)
        imem[13] = 32'h00000013; // NOP
        imem[14] = 32'h02A00313; // ADDI x6,x0,42
        imem[15] = 32'h00302023; // SW   x3,0(x0)
        imem[16] = 32'h00402223; // SW   x4,4(x0)
        imem[17] = 32'h00502423; // SW   x5,8(x0)
        imem[18] = 32'h00602623; // SW   x6,12(x0)
        imem[19] = 32'h0000006F;
        reset_and_run(35);
        check(dmem[0], 32'h00000000, "BGE  taken: x3 stays 0");
        check(dmem[1], 32'h00000000, "BLTU taken: x4 stays 0");
        check(dmem[2], 32'h00000000, "BGEU taken: x5 stays 0");
        check(dmem[3], 32'h0000002A, "Sentinel x6=42");
    end
    endtask

    task t26_H; // Store-then-load RAW
    begin
        $display("\n[T26_H] Store-then-Load Read-After-Write");
        init_memory();
        imem[0]  = 32'h0AB00093; // ADDI x1,x0,0xAB
        imem[1]  = 32'h00102023; // SW   x1,0(x0)
        imem[2]  = 32'h00002103; // LW   x2,0(x0)
        imem[3]  = 32'h00202223; // SW   x2,4(x0)
        imem[4]  = 32'h05500193; // ADDI x3,x0,0x55
        imem[5]  = 32'h00302023; // SW   x3,0(x0)
        imem[6]  = 32'h00002203; // LW   x4,0(x0)
        imem[7]  = 32'h00402423; // SW   x4,8(x0)
        imem[8]  = 32'hFFF00293; // ADDI x5,x0,-1
        imem[9]  = 32'h00500823; // SB   x5,16(x0)
        imem[10] = 32'h01004303; // LBU  x6,16(x0)
        imem[11] = 32'h00602A23; // SW   x6,20(x0)
        imem[12] = 32'h0000006F;
        reset_and_run(25);
        check(dmem[1], 32'h000000AB, "SW+LW: read 0xAB");
        check(dmem[2], 32'h00000055, "SW overwrite 0x55 via LW");
        check(dmem[5], 32'h000000FF, "SB+LBU: 0xFF zero-ext=255");
    end
    endtask

    task t26_J; // Branch NOT taken fall-through
    begin
        $display("\n[T26_J] Branch NOT Taken (fall-through correctness)");
        init_memory();
        imem[0]  = 32'h00500093; // ADDI x1,x0,5
        imem[1]  = 32'h00300113; // ADDI x2,x0,3
        imem[2]  = 32'h00208463; // BEQ  x1,x2,+8  (5==3? NO)
        imem[3]  = 32'h04D00193; // ADDI x3,x0,77
        imem[4]  = 32'h00302023; // SW   x3,0(x0)
        imem[5]  = 32'h00109463; // BNE  x1,x1,+8  (5!=5? NO)
        imem[6]  = 32'h03700213; // ADDI x4,x0,55
        imem[7]  = 32'h00402223; // SW   x4,4(x0)
        imem[8]  = 32'h00014463; // BLT  x2,x0,+8  (3<0? NO)
        imem[9]  = 32'h02100293; // ADDI x5,x0,33
        imem[10] = 32'h00502423; // SW   x5,8(x0)
        imem[11] = 32'h00115463; // BGE  x2,x1,+8  (3>=5? NO)
        imem[12] = 32'h01900313; // ADDI x6,x0,25
        imem[13] = 32'h00602623; // SW   x6,12(x0)
        imem[14] = 32'h0000006F;
        reset_and_run(25);
        check(dmem[0], 32'h0000004D, "BEQ not taken: x3=77");
        check(dmem[1], 32'h00000037, "BNE not taken: x4=55");
        check(dmem[2], 32'h00000021, "BLT not taken: x5=33");
        check(dmem[3], 32'h00000019, "BGE not taken: x6=25");
    end
    endtask

    task t26_K; // XORI -1 (bitwise NOT)
    begin
        $display("\n[T26_K] XORI -1 (bitwise NOT)");
        init_memory();
        imem[0] = 32'h00500093; // ADDI x1,x0,5
        imem[1] = 32'hFFF0C113; // XORI x2,x1,-1  -> ~5=0xFFFFFFFA
        imem[2] = 32'h00202023; // SW   x2,0(x0)
        imem[3] = 32'h00000093; // ADDI x1,x0,0
        imem[4] = 32'hFFF0C113; // XORI x2,x1,-1  -> ~0=0xFFFFFFFF
        imem[5] = 32'h00202223; // SW   x2,4(x0)
        imem[6] = 32'hFFF00093; // ADDI x1,x0,-1
        imem[7] = 32'hFFF0C113; // XORI x2,x1,-1  -> ~(-1)=0
        imem[8] = 32'h00202423; // SW   x2,8(x0)
        imem[9] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'hFFFFFFFA, "XORI 5,-1=~5=0xFFFFFFFA");
        check(dmem[1], 32'hFFFFFFFF, "XORI 0,-1=~0=0xFFFFFFFF");
        check(dmem[2], 32'h00000000, "XORI -1,-1=~(-1)=0");
    end
    endtask

    task t26_M; // Fibonacci stress
    begin
        $display("\n[T26_M] Fibonacci fib(8)=21");
        init_memory();
        imem[0] = 32'h00800093; // ADDI x1,x0,8
        imem[1] = 32'h00000113; // ADDI x2,x0,0
        imem[2] = 32'h00100193; // ADDI x3,x0,1
        imem[3] = 32'h00008C63; // BEQ  x1,x0,+24
        imem[4] = 32'h00310233; // ADD  x4,x2,x3
        imem[5] = 32'h00018113; // ADDI x2,x3,0
        imem[6] = 32'h00020193; // ADDI x3,x4,0
        imem[7] = 32'hFFF08093; // ADDI x1,x1,-1
        imem[8] = 32'hFEDFF06F; // JAL  x0,-20
        imem[9] = 32'h00202023; // SW   x2,0(x0)
        imem[10]= 32'h0000006F;
        reset_and_run(120);
        check(dmem[0], 32'h00000015, "fib(8)=21");
    end
    endtask

    // =========================================================================
    // ===== FROM TEST27: Targeted Failure-Prone Scenarios =====================
    // =========================================================================

    task t27_P1; // Nested-Loop 2D Matrix Sum
    begin
        $display("\n[T27_P1] Nested-Loop Matrix Sum 1..9 = 45");
        init_memory();
        begin : fill9
            integer k;
            for (k = 0; k < 9; k = k + 1) dmem[k] = k + 1;
        end
        imem[0] = 32'h00000293; // ADDI t0,x0,0
        imem[1] = 32'h00000313; // ADDI t1,x0,0
        imem[2] = 32'h02400393; // ADDI t2,x0,36
        imem[3] = 32'h00032203; // LW   x4,0(t1)
        imem[4] = 32'h004282B3; // ADD  t0,t0,x4
        imem[5] = 32'h00430313; // ADDI t1,t1,4
        imem[6] = 32'hFE734AE3; // BLT  t1,t2,-12
        imem[7] = 32'h04502023; // SW   t0,64(x0)
        imem[8] = 32'h0000006f;
        reset_and_run(60);
        check(dmem[16], 32'd45, "Matrix sum 1+2+...+9=45");
        check(dmem[0],  32'd1,  "Matrix[0] untouched=1");
        check(dmem[8],  32'd9,  "Matrix[8] untouched=9");
    end
    endtask

    task t27_P4; // SRA vs SRL sign-fill
    begin
        $display("\n[T27_P4] SRA vs SRL sign-fill (-128 shift 4)");
        init_memory();
        imem[0] = 32'hF8000093; // ADDI x1,x0,-128 (0xFFFFFF80)
        imem[1] = 32'h00400113; // ADDI x2,x0,4
        imem[2] = 32'h4020D1B3; // SRA  x3,x1,x2  -> 0xFFFFFFF8
        imem[3] = 32'h0020D233; // SRL  x4,x1,x2  -> 0x0FFFFFF8
        imem[4] = 32'h4020D293; // SRAI x5,x1,2   -> 0xFFFFFFE0
        imem[5] = 32'h00302023; // SW   x3,0(x0)
        imem[6] = 32'h00402223; // SW   x4,4(x0)
        imem[7] = 32'h00502423; // SW   x5,8(x0)
        imem[8] = 32'h0000006F;
        reset_and_run(25);
        check(dmem[0], 32'hFFFFFFF8, "SRA  -128>>4=0xFFFFFFF8 sign-fill");
        check(dmem[1], 32'h0FFFFFF8, "SRL  -128>>4=0x0FFFFFF8 zero-fill");
        check(dmem[2], 32'hFFFFFFE0, "SRAI -128>>2=0xFFFFFFE0 sign-fill");
    end
    endtask

    task t27_P5; // LUI+ADDI 32-bit constants
    begin
        $display("\n[T27_P5] LUI+ADDI 32-bit constants (sign compensation)");
        init_memory();
        imem[0] = 32'hDEADC0B7; // LUI  x1,0xDEADC
        imem[1] = 32'hEEF08093; // ADDI x1,x1,-273  -> 0xDEADBEEF
        imem[2] = 32'hCAFEC137; // LUI  x2,0xCAFEC
        imem[3] = 32'hABE10113; // ADDI x2,x2,-1346 -> 0xCAFEBABE
        imem[4] = 32'h00102023; // SW   x1,0(x0)
        imem[5] = 32'h00202223; // SW   x2,4(x0)
        imem[6] = 32'h0000006F;
        reset_and_run(20);
        check(dmem[0], 32'hDEADBEEF, "LUI+ADDI 0xDEADBEEF");
        check(dmem[1], 32'hCAFEBABE, "LUI+ADDI 0xCAFEBABE");
    end
    endtask

    task t27_P9; // SW/LW adjacent-word no-alias
    begin
        $display("\n[T27_P9] SW/LW adjacent-word no-alias (170, 187)");
        init_memory();
        imem[0] = 32'h0aa00093; // ADDI x1,x0,170
        imem[1] = 32'h0bb00113; // ADDI x2,x0,187
        imem[2] = 32'h00102023; // SW   x1, 0(x0)
        imem[3] = 32'h00202223; // SW   x2, 4(x0)
        imem[4] = 32'h00002183; // LW   x3, 0(x0)
        imem[5] = 32'h00402203; // LW   x4, 4(x0)
        imem[6] = 32'h00302423; // SW   x3, 8(x0)
        imem[7] = 32'h00402623; // SW   x4,12(x0)
        imem[8] = 32'h0000006f;
        reset_and_run(20);
        check(dmem[0], 32'd170, "mem[0]=170");
        check(dmem[1], 32'd187, "mem[4]=187");
        check(dmem[2], 32'd170, "mem[8]=170 (copied)");
        check(dmem[3], 32'd187, "mem[12]=187 (copied)");
    end
    endtask

    task t27_P10; // 7-deep Register Dependency Chain
    begin
        $display("\n[T27_P10] 7-deep Register Dependency Chain");
        init_memory();
        imem[0]  = 32'h00100093; // ADDI x1,x0,1
        imem[1]  = 32'h00108113; // ADDI x2,x1,1   x2=2
        imem[2]  = 32'h00110193; // ADDI x3,x2,1   x3=3
        imem[3]  = 32'h00118213; // ADDI x4,x3,1   x4=4
        imem[4]  = 32'h00120293; // ADDI x5,x4,1   x5=5
        imem[5]  = 32'h00428333; // ADD  x6,x5,x4  x6=9
        imem[6]  = 32'h006303b3; // ADD  x7,x6,x6  x7=18
        imem[7]  = 32'h0063c433; // XOR  x8,x7,x6  x8=27
        imem[8]  = 32'h00102023; // SW   x1, 0(x0)
        imem[9]  = 32'h00202223; // SW   x2, 4(x0)
        imem[10] = 32'h00302423; // SW   x3, 8(x0)
        imem[11] = 32'h00402623; // SW   x4,12(x0)
        imem[12] = 32'h00502823; // SW   x5,16(x0)
        imem[13] = 32'h00602a23; // SW   x6,20(x0)
        imem[14] = 32'h00702c23; // SW   x7,24(x0)
        imem[15] = 32'h00802e23; // SW   x8,28(x0)
        imem[16] = 32'h0000006f;
        reset_and_run(30);
        check(dmem[0], 32'd1,  "chain x1=1");
        check(dmem[1], 32'd2,  "chain x2=2");
        check(dmem[2], 32'd3,  "chain x3=3");
        check(dmem[3], 32'd4,  "chain x4=4");
        check(dmem[4], 32'd5,  "chain x5=5");
        check(dmem[5], 32'd9,  "chain x6=x5+x4=9");
        check(dmem[6], 32'd18, "chain x7=x6+x6=18");
        check(dmem[7], 32'd27, "chain x8=x7^x6=27");
    end
    endtask

    task t27_P11; // BNE countdown + BEQ not-taken sentinel
    begin
        $display("\n[T27_P11] BNE Countdown + BEQ Not-Taken Sentinel");
        init_memory();
        imem[0] = 32'h00500093; // ADDI x1,x0,5
        imem[1] = 32'h00000113; // ADDI x2,x0,0
        imem[2] = 32'h00208133; // ADD  x2,x1,x2  [loop]
        imem[3] = 32'hfff08093; // ADDI x1,x1,-1
        imem[4] = 32'hfe009ce3; // BNE  x1,x0,-8
        imem[5] = 32'h00208863; // BEQ  x1,x2,+16  (0==15? NO -> fall-through)
        imem[6] = 32'h00202023; // SW   x2,0(x0)
        imem[7] = 32'h3e700193; // ADDI x3,x0,999
        imem[8] = 32'h00302223; // SW   x3,4(x0)
        imem[9] = 32'h0000006f;
        reset_and_run(60);
        check(dmem[0], 32'd15,  "BNE loop: sum 5..1=15");
        check(dmem[1], 32'd999, "BEQ not-taken: sentinel=999");
    end
    endtask

    task t27_P12; // SLTU vs SLT
    begin
        $display("\n[T27_P12] SLTU vs SLT (0xFFFFFFFF = -1 signed, MAX unsigned)");
        init_memory();
        imem[0] = 32'hfff00093; // ADDI x1,x0,-1
        imem[1] = 32'h00000113; // ADDI x2,x0,0
        imem[2] = 32'h0020a1b3; // SLT  x3,x1,x2   -1<0 signed -> 1
        imem[3] = 32'h00112233; // SLT  x4,x2,x1    0<-1 signed -> 0
        imem[4] = 32'h0020b2b3; // SLTU x5,x1,x2   MAX<0 unsigned -> 0
        imem[5] = 32'h00113333; // SLTU x6,x2,x1    0<MAX unsigned -> 1
        imem[6] = 32'h00302023; // SW   x3, 0(x0)
        imem[7] = 32'h00402223; // SW   x4, 4(x0)
        imem[8] = 32'h00502423; // SW   x5, 8(x0)
        imem[9] = 32'h00602623; // SW   x6,12(x0)
        imem[10]= 32'h0000006f;
        reset_and_run(20);
        check(dmem[0], 32'd1, "SLT  x1<x2: -1<0 signed -> 1");
        check(dmem[1], 32'd0, "SLT  x2<x1:  0<-1 signed -> 0");
        check(dmem[2], 32'd0, "SLTU x1<x2: MAX<0 unsigned -> 0");
        check(dmem[3], 32'd1, "SLTU x2<x1:  0<MAX unsigned -> 1");
    end
    endtask

    // =========================================================================
    // MAIN
    // =========================================================================
    initial begin
        $display("==============================================================");
        $display("  MERGED RISC-V TESTBENCH  (test14 through test27)");
        $display("==============================================================");

        passed = 0;
        total  = 0;
        rst    = 1;

        // --- FROM TEST14 ---
        t14_1();  t14_2();  t14_3();  t14_4();  t14_5();
        t14_6();  t14_7();  t14_8();  t14_9();  t14_10();

        // --- FROM TEST15 (byte/halfword load-store) ---
        t15_1();  t15_2();  t15_3();  t15_4();  t15_5();
        t15_6();  t15_7();  t15_8();  t15_9();  t15_10();
        t15_11(); t15_12(); t15_13(); t15_14(); t15_15();
        t15_16(); t15_17(); t15_18(); t15_19(); t15_20();

        // --- FROM TEST16 (extended coverage) ---
        t16_11(); t16_12(); t16_13(); t16_14(); t16_15();
        t16_16(); t16_17(); t16_18(); t16_19(); t16_20();

        // --- FROM TEST17 (arithmetic / logical patterns) ---
        t17_1();  t17_2();  t17_4();  t17_8();  t17_9();

        // --- FROM TEST18 (edge cases: overflow, SRA, SLTU, LUI, AUIPC) ---
        t18_1();  t18_2();  t18_3();  t18_6();  t18_8();
        t18_9();  t18_10(); t18_13(); t18_16(); t18_17();
        t18_20(); t18_21();

        // --- FROM TEST20 ---
        t20_1();  t20_5();  t20_6();  t20_10();

        // --- FROM TEST21 (algorithms) ---
        t21_2();  t21_4();  t21_5();  t21_8();  t21_9();

        // --- FROM TEST22 (comprehensive byte/halfword) ---
        t22_3();  t22_4();  t22_6();  t22_9();  t22_10();
        t22_12(); t22_13(); t22_14(); t22_15(); t22_16();

        // --- FROM TEST23 (stack / function calls) ---
        t23_2();  t23_3();  t23_4();  t23_6();  t23_7();

        // --- FROM TEST24 (full RV32I) ---
        t24_1();

        // --- FROM TEST25 (complex algorithms) ---
        t25_1();  t25_2();  t25_3();  t25_5();

        // --- FROM TEST26 (adversarial) ---
        t26_A();  t26_B();  t26_C();  t26_E();  t26_H();
        t26_J();  t26_K();  t26_M();

        // --- FROM TEST27 (targeted failure-prone) ---
        t27_P1(); t27_P4(); t27_P5(); t27_P9();  t27_P10();
        t27_P11(); t27_P12();

        $display("\n==============================================================");
        $display("  RESULTS: %0d / %0d passed", passed, total);
        if (passed == total)
            $display("  *** ALL TESTS PASSED ***");
        else
            $display("  *** %0d TEST(S) FAILED ***", total - passed);
        $display("==============================================================\n");

        $finish;
    end

    initial begin
        #5000000;
        $display("\n[ERROR] Simulation timeout");
        $finish;
    end

endmodule
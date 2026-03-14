//==============================================================================
// Load / Store Testbench — test6.v style
// Uses memory_chip (unified byte-addressable RAM, dual-port)
// Tests: SB, SH, SW, LB, LH, LW, LBU, LHU
//==============================================================================
`timescale 1ns/1ps

module riscv_testbench;

    // -----------------------------------------------------------------------
    // Memory helpers — direct byte access into mem_chip.mem[]
    // -----------------------------------------------------------------------
    function [31:0] read_word;
        input integer addr;
        begin
            read_word = { mem_chip.mem[addr+3], mem_chip.mem[addr+2],
                          mem_chip.mem[addr+1], mem_chip.mem[addr] };
        end
    endfunction

    function [15:0] read_half;
        input integer addr;
        begin
            read_half = { mem_chip.mem[addr+1], mem_chip.mem[addr] };
        end
    endfunction

    function [7:0] read_byte;
        input integer addr;
        begin
            read_byte = mem_chip.mem[addr];
        end
    endfunction

    task store_word;
        input integer addr;
        input [31:0] value;
        begin
            mem_chip.mem[addr]   = value[7:0];
            mem_chip.mem[addr+1] = value[15:8];
            mem_chip.mem[addr+2] = value[23:16];
            mem_chip.mem[addr+3] = value[31:24];
        end
    endtask

    task store_half;
        input integer addr;
        input [15:0] value;
        begin
            mem_chip.mem[addr]   = value[7:0];
            mem_chip.mem[addr+1] = value[15:8];
        end
    endtask

    task store_byte;
        input integer addr;
        input [7:0] value;
        begin
            mem_chip.mem[addr] = value;
        end
    endtask

    task write_instr;
        input integer byte_addr;
        input [31:0]  instr;
        begin
            mem_chip.mem[byte_addr]   = instr[7:0];
            mem_chip.mem[byte_addr+1] = instr[15:8];
            mem_chip.mem[byte_addr+2] = instr[23:16];
            mem_chip.mem[byte_addr+3] = instr[31:24];
        end
    endtask

    // -----------------------------------------------------------------------
    // Signals
    // -----------------------------------------------------------------------
    reg  clk, rst;

    wire [31:0] imem_addr;
    wire [31:0] imem_data;
    wire [31:0] dmem_addr;
    wire [31:0] dmem_wdata;
    wire        dmem_we;
    wire [31:0] dmem_rdata;
    wire [31:0] pc_out;
    wire [31:0] reg_write_data;

    integer test_num;
    integer passed_tests;
    integer total_tests;
    integer i;

    // -----------------------------------------------------------------------
    // CPU
    // -----------------------------------------------------------------------
    r24115079_riscv uut (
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

    // -----------------------------------------------------------------------
    // Memory chip — unified byte-addressable RAM
    // funct3 tapped from processor internals for SB/SH/SW width
    // -----------------------------------------------------------------------
    memory_chip mem_chip (
        .clk      (clk),
        .addr_a   (imem_addr),
        .data_a   (imem_data),
        .addr_b   (dmem_addr),
        .wdata_b  (dmem_wdata),
        .we_b     (dmem_we),
        .funct3_b (uut.funct3),
        .rdata_b  (dmem_rdata)
    );

    // Clock
    initial begin clk = 0; forever #5 clk = ~clk; end

    // -----------------------------------------------------------------------
    // Infrastructure
    // -----------------------------------------------------------------------
    task init_memory;
        begin
            for (i = 0; i < 4096; i = i + 4)
                store_word(i, 32'h00000013); // NOP
        end
    endtask

    task reset_and_run;
        input integer cycles;
        integer j;
        begin
            rst = 1; #20; rst = 0;
            for (j = 0; j < cycles; j = j + 1)
                @(posedge clk);
        end
    endtask

    // Data area base: 0x1000 (same convention as test6.v)
    // Instructions at 0x0000

    //==========================================================================
    // TEST 1 — SW + LW baseline
    //==========================================================================
    task run_test_1;
    begin
        test_num++;
        $display("\n[TEST %0d] SW + LW baseline", test_num);
        init_memory();

        // LUI x31, 1  → x31 = 0x1000 (data base)
        // LUI x1, 0x12345 → x1 = 0x12345000
        // ADDI x1, x1, 0x678 → x1 = 0x12345678
        // SW x1, 0(x31)  → mem[0x1000] = 0x12345678
        // LW x2, 0(x31)  → x2 = 0x12345678
        // SW x2, 4(x31)  → mem[0x1004] = 0x12345678
        write_instr(  0, 32'h00001FB7); // LUI x31, 1
        write_instr(  4, 32'h123450B7); // LUI x1, 0x12345
        write_instr(  8, 32'h67808093); // ADDI x1, x1, 0x678
        write_instr( 12, 32'h001FA023); // SW x1, 0(x31)
        write_instr( 16, 32'h000FA103); // LW x2, 0(x31)
        write_instr( 20, 32'h002FA223); // SW x2, 4(x31)
        write_instr( 24, 32'h0000006F); // halt

        reset_and_run(20);

        if (read_word(32'h1000) == 32'h12345678 && read_word(32'h1004) == 32'h12345678) begin
            $display("PASSED SW+LW");
            passed_tests++;
        end else
            $display("FAILED  [0x1000]=%h  [0x1004]=%h  (expect 12345678 12345678)",
                     read_word(32'h1000), read_word(32'h1004));
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 2 — SB byte 0 — only lowest byte of word changed
    //==========================================================================
    task run_test_2;
    begin
        test_num++;
        $display("\n[TEST %0d] SB byte offset 0", test_num);
        init_memory();

        store_word(32'h1000, 32'hAABBCCDD); // pre-fill

        // x1 = 0x42
        // SB x1, 0(x31)  → byte 0 of 0x1000 = 0x42
        write_instr(  0, 32'h00001FB7); // LUI x31, 1
        write_instr(  4, 32'h04200093); // ADDI x1, x0, 0x42
        write_instr(  8, 32'h001F8023); // SB x1, 0(x31)
        write_instr( 12, 32'h0000006F); // halt

        reset_and_run(15);

        // Expected: 0xAABBCC42
        if (read_word(32'h1000) == 32'hAABBCC42) begin
            $display("PASSED SB byte0");
            passed_tests++;
        end else
            $display("FAILED  [0x1000]=%h  (expect AABBCC42)", read_word(32'h1000));
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 3 — SB byte offset 1
    //==========================================================================
    task run_test_3;
    begin
        test_num++;
        $display("\n[TEST %0d] SB byte offset 1", test_num);
        init_memory();

        store_word(32'h1000, 32'hAABBCCDD);

        write_instr(  0, 32'h00001FB7); // LUI x31, 1
        write_instr(  4, 32'h04200093); // ADDI x1, x0, 0x42
        write_instr(  8, 32'h001F80A3); // SB x1, 1(x31)
        write_instr( 12, 32'h0000006F);

        reset_and_run(15);

        // Expected: 0xAABB42DD
        if (read_word(32'h1000) == 32'hAABB42DD) begin
            $display("PASSED SB byte1");
            passed_tests++;
        end else
            $display("FAILED  [0x1000]=%h  (expect AABB42DD)", read_word(32'h1000));
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 4 — SB byte offset 2
    //==========================================================================
    task run_test_4;
    begin
        test_num++;
        $display("\n[TEST %0d] SB byte offset 2", test_num);
        init_memory();

        store_word(32'h1000, 32'hAABBCCDD);

        write_instr(  0, 32'h00001FB7);
        write_instr(  4, 32'h04200093); // ADDI x1, x0, 0x42
        write_instr(  8, 32'h001F8123); // SB x1, 2(x31)
        write_instr( 12, 32'h0000006F);

        reset_and_run(15);

        // Expected: 0xAA42CCDD
        if (read_word(32'h1000) == 32'hAA42CCDD) begin
            $display("PASSED SB byte2");
            passed_tests++;
        end else
            $display("FAILED  [0x1000]=%h  (expect AA42CCDD)", read_word(32'h1000));
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 5 — SB byte offset 3
    //==========================================================================
    task run_test_5;
    begin
        test_num++;
        $display("\n[TEST %0d] SB byte offset 3", test_num);
        init_memory();

        store_word(32'h1000, 32'hAABBCCDD);

        write_instr(  0, 32'h00001FB7);
        write_instr(  4, 32'h04200093); // ADDI x1, x0, 0x42
        write_instr(  8, 32'h001F81A3); // SB x1, 3(x31)
        write_instr( 12, 32'h0000006F);

        reset_and_run(15);

        // Expected: 0x42BBCCDD
        if (read_word(32'h1000) == 32'h42BBCCDD) begin
            $display("PASSED SB byte3");
            passed_tests++;
        end else
            $display("FAILED  [0x1000]=%h  (expect 42BBCCDD)", read_word(32'h1000));
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 6 — SH halfword offset 0
    //==========================================================================
    task run_test_6;
    begin
        test_num++;
        $display("\n[TEST %0d] SH halfword offset 0", test_num);
        init_memory();

        store_word(32'h1000, 32'hAABBCCDD);

        // x1 = 0x1234 → but 12-bit imm only: use 0x123
        write_instr(  0, 32'h00001FB7);
        write_instr(  4, 32'h12300093); // ADDI x1, x0, 0x123
        write_instr(  8, 32'h001F9023); // SH x1, 0(x31)
        write_instr( 12, 32'h0000006F);

        reset_and_run(15);

        // Expected: 0xAABB0123
        if (read_word(32'h1000) == 32'hAABB0123) begin
            $display("PASSED SH half0");
            passed_tests++;
        end else
            $display("FAILED  [0x1000]=%h  (expect AABB0123)", read_word(32'h1000));
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 7 — SH halfword offset 2
    //==========================================================================
    task run_test_7;
    begin
        test_num++;
        $display("\n[TEST %0d] SH halfword offset 2", test_num);
        init_memory();

        store_word(32'h1000, 32'hAABBCCDD);

        write_instr(  0, 32'h00001FB7);
        write_instr(  4, 32'h12300093); // ADDI x1, x0, 0x123
        write_instr(  8, 32'h001F9123); // SH x1, 2(x31)
        write_instr( 12, 32'h0000006F);

        reset_and_run(15);

        // Expected: 0x0123CCDD
        if (read_word(32'h1000) == 32'h0123CCDD) begin
            $display("PASSED SH half1");
            passed_tests++;
        end else
            $display("FAILED  [0x1000]=%h  (expect 0123CCDD)", read_word(32'h1000));
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 8 — LB sign-extend positive (byte = 0x7F → 0x0000007F)
    //==========================================================================
    task run_test_8;
    begin
        test_num++;
        $display("\n[TEST %0d] LB sign-extend positive", test_num);
        init_memory();

        store_byte(32'h1000, 8'h7F);

        write_instr(  0, 32'h00001FB7); // LUI x31, 1
        write_instr(  4, 32'h000F8083); // LB x1, 0(x31)
        write_instr(  8, 32'h001FA023); // SW x1, 0(x31)
        write_instr( 12, 32'h0000006F);

        reset_and_run(15);

        if (read_word(32'h1000) == 32'h0000007F) begin
            $display("PASSED LB positive");
            passed_tests++;
        end else
            $display("FAILED  [0x1000]=%h  (expect 0000007F)", read_word(32'h1000));
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 9 — LB sign-extend negative (byte = 0x80 → 0xFFFFFF80)
    //==========================================================================
    task run_test_9;
    begin
        test_num++;
        $display("\n[TEST %0d] LB sign-extend negative", test_num);
        init_memory();

        store_byte(32'h1000, 8'h80);

        write_instr(  0, 32'h00001FB7);
        write_instr(  4, 32'h000F8083); // LB x1, 0(x31)
        write_instr(  8, 32'h001FA023); // SW x1, 0(x31)
        write_instr( 12, 32'h0000006F);

        reset_and_run(15);

        if (read_word(32'h1000) == 32'hFFFFFF80) begin
            $display("PASSED LB negative");
            passed_tests++;
        end else
            $display("FAILED  [0x1000]=%h  (expect FFFFFF80)", read_word(32'h1000));
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 10 — LBU zero-extend (byte = 0x80 → 0x00000080)
    //==========================================================================
    task run_test_10;
    begin
        test_num++;
        $display("\n[TEST %0d] LBU zero-extend", test_num);
        init_memory();

        store_byte(32'h1000, 8'h80);

        write_instr(  0, 32'h00001FB7);
        write_instr(  4, 32'h000FC083); // LBU x1, 0(x31)
        write_instr(  8, 32'h001FA023); // SW x1, 0(x31)
        write_instr( 12, 32'h0000006F);

        reset_and_run(15);

        if (read_word(32'h1000) == 32'h00000080) begin
            $display("PASSED LBU");
            passed_tests++;
        end else
            $display("FAILED  [0x1000]=%h  (expect 00000080)", read_word(32'h1000));
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 11 — LH sign-extend positive (half = 0x7FFF → 0x00007FFF)
    //==========================================================================
    task run_test_11;
    begin
        test_num++;
        $display("\n[TEST %0d] LH sign-extend positive", test_num);
        init_memory();

        store_half(32'h1000, 16'h7FFF);

        write_instr(  0, 32'h00001FB7);
        write_instr(  4, 32'h000F9083); // LH x1, 0(x31)
        write_instr(  8, 32'h001FA023); // SW x1, 0(x31)
        write_instr( 12, 32'h0000006F);

        reset_and_run(15);

        if (read_word(32'h1000) == 32'h00007FFF) begin
            $display("PASSED LH positive");
            passed_tests++;
        end else
            $display("FAILED  [0x1000]=%h  (expect 00007FFF)", read_word(32'h1000));
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 12 — LH sign-extend negative (half = 0x8000 → 0xFFFF8000)
    //==========================================================================
    task run_test_12;
    begin
        test_num++;
        $display("\n[TEST %0d] LH sign-extend negative", test_num);
        init_memory();

        store_half(32'h1000, 16'h8000);

        write_instr(  0, 32'h00001FB7);
        write_instr(  4, 32'h000F9083); // LH x1, 0(x31)
        write_instr(  8, 32'h001FA023); // SW x1, 0(x31)
        write_instr( 12, 32'h0000006F);

        reset_and_run(15);

        if (read_word(32'h1000) == 32'hFFFF8000) begin
            $display("PASSED LH negative");
            passed_tests++;
        end else
            $display("FAILED  [0x1000]=%h  (expect FFFF8000)", read_word(32'h1000));
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 13 — LHU zero-extend (half = 0x8000 → 0x00008000)
    //==========================================================================
    task run_test_13;
    begin
        test_num++;
        $display("\n[TEST %0d] LHU zero-extend", test_num);
        init_memory();

        store_half(32'h1000, 16'h8000);

        write_instr(  0, 32'h00001FB7);
        write_instr(  4, 32'h000FD083); // LHU x1, 0(x31)
        write_instr(  8, 32'h001FA023); // SW x1, 0(x31)
        write_instr( 12, 32'h0000006F);

        reset_and_run(15);

        if (read_word(32'h1000) == 32'h00008000) begin
            $display("PASSED LHU");
            passed_tests++;
        end else
            $display("FAILED  [0x1000]=%h  (expect 00008000)", read_word(32'h1000));
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 14 — LB from byte offset 2 (sign-extend negative)
    //==========================================================================
    task run_test_14;
    begin
        test_num++;
        $display("\n[TEST %0d] LB byte offset 2 (0x90 -> 0xFFFFFF90)", test_num);
        init_memory();

        store_byte(32'h1002, 8'h90); // byte at 0x1002

        write_instr(  0, 32'h00001FB7);
        write_instr(  4, 32'h002F8083); // LB x1, 2(x31)
        write_instr(  8, 32'h001FA023); // SW x1, 0(x31)
        write_instr( 12, 32'h0000006F);

        reset_and_run(15);

        if (read_word(32'h1000) == 32'hFFFFFF90) begin
            $display("PASSED LB offset2");
            passed_tests++;
        end else
            $display("FAILED  [0x1000]=%h  (expect FFFFFF90)", read_word(32'h1000));
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 15 — LBU from byte offset 3 (zero-extend)
    //==========================================================================
    task run_test_15;
    begin
        test_num++;
        $display("\n[TEST %0d] LBU byte offset 3 (0xAB -> 0x000000AB)", test_num);
        init_memory();

        store_byte(32'h1003, 8'hAB);

        write_instr(  0, 32'h00001FB7);
        write_instr(  4, 32'h003FC083); // LBU x1, 3(x31)
        write_instr(  8, 32'h001FA023); // SW x1, 0(x31)
        write_instr( 12, 32'h0000006F);

        reset_and_run(15);

        if (read_word(32'h1000) == 32'h000000AB) begin
            $display("PASSED LBU offset3");
            passed_tests++;
        end else
            $display("FAILED  [0x1000]=%h  (expect 000000AB)", read_word(32'h1000));
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 16 — LH upper halfword offset 2 (sign-extend negative)
    //==========================================================================
    task run_test_16;
    begin
        test_num++;
        $display("\n[TEST %0d] LH upper halfword offset 2 (0xBEEF -> 0xFFFFBEEF)", test_num);
        init_memory();

        store_half(32'h1002, 16'hBEEF);

        write_instr(  0, 32'h00001FB7);
        write_instr(  4, 32'h002F9083); // LH x1, 2(x31)
        write_instr(  8, 32'h001FA023); // SW x1, 0(x31)
        write_instr( 12, 32'h0000006F);

        reset_and_run(15);

        if (read_word(32'h1000) == 32'hFFFFBEEF) begin
            $display("PASSED LH upper half");
            passed_tests++;
        end else
            $display("FAILED  [0x1000]=%h  (expect FFFFBEEF)", read_word(32'h1000));
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 17 — LHU upper halfword offset 2 (zero-extend)
    //==========================================================================
    task run_test_17;
    begin
        test_num++;
        $display("\n[TEST %0d] LHU upper halfword offset 2 (0xBEEF -> 0x0000BEEF)", test_num);
        init_memory();

        store_half(32'h1002, 16'hBEEF);

        write_instr(  0, 32'h00001FB7);
        write_instr(  4, 32'h002FD083); // LHU x1, 2(x31)
        write_instr(  8, 32'h001FA023); // SW x1, 0(x31)
        write_instr( 12, 32'h0000006F);

        reset_and_run(15);

        if (read_word(32'h1000) == 32'h0000BEEF) begin
            $display("PASSED LHU upper half");
            passed_tests++;
        end else
            $display("FAILED  [0x1000]=%h  (expect 0000BEEF)", read_word(32'h1000));
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 18 — SB then LBU round-trip
    //==========================================================================
    task run_test_18;
    begin
        test_num++;
        $display("\n[TEST %0d] SB -> LBU round-trip", test_num);
        init_memory();

        write_instr(  0, 32'h00001FB7); // LUI x31, 1
        write_instr(  4, 32'h0AB00093); // ADDI x1, x0, 0xAB (lower 8 = 0xAB)
        write_instr(  8, 32'h001F80A3); // SB x1, 1(x31)     → mem[0x1001] = 0xAB
        write_instr( 12, 32'h001FC103); // LBU x2, 1(x31)    → x2 = 0x000000AB
        write_instr( 16, 32'h002FA023); // SW x2, 0(x31)
        write_instr( 20, 32'h0000006F);

        reset_and_run(20);

        if (read_word(32'h1000) == 32'h000000AB) begin
            $display("PASSED SB->LBU");
            passed_tests++;
        end else
            $display("FAILED  [0x1000]=%h  (expect 000000AB)", read_word(32'h1000));
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 19 — SH then LH round-trip
    //==========================================================================
    task run_test_19;
    begin
        test_num++;
        $display("\n[TEST %0d] SH -> LH round-trip", test_num);
        init_memory();

        write_instr(  0, 32'h00001FB7); // LUI x31, 1
        write_instr(  4, 32'h12300093); // ADDI x1, x0, 0x123
        write_instr(  8, 32'h001F9123); // SH x1, 2(x31)    → mem[0x1002:0x1003] = 0x0123
        write_instr( 12, 32'h002F9103); // LH x2, 2(x31)    → x2 = 0x00000123
        write_instr( 16, 32'h002FA023); // SW x2, 0(x31)
        write_instr( 20, 32'h0000006F);

        reset_and_run(20);

        if (read_word(32'h1000) == 32'h00000123) begin
            $display("PASSED SH->LH");
            passed_tests++;
        end else
            $display("FAILED  [0x1000]=%h  (expect 00000123)", read_word(32'h1000));
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 20 — SB isolation: neighbours must NOT be corrupted
    //==========================================================================
    task run_test_20;
    begin
        test_num++;
        $display("\n[TEST %0d] SB isolation — neighbouring bytes untouched", test_num);
        init_memory();

        store_word(32'h1000, 32'h11223344);

        // Write 0xFF to byte 1 only → expect 0x1122FF44
        write_instr(  0, 32'h00001FB7);
        write_instr(  4, 32'h0FF00093); // ADDI x1, x0, 0xFF
        write_instr(  8, 32'h001F80A3); // SB x1, 1(x31)
        write_instr( 12, 32'h0000006F);

        reset_and_run(15);

        if (read_word(32'h1000) == 32'h1122FF44) begin
            $display("PASSED SB isolation");
            passed_tests++;
        end else
            $display("FAILED  [0x1000]=%h  (expect 1122FF44)", read_word(32'h1000));
        total_tests++;
    end
    endtask

    //==========================================================================
    // Main
    //==========================================================================
    initial begin
        $display("========================================");
        $display("Load/Store Testbench — test6.v style");
        $display("SB SH SW LB LH LW LBU LHU");
        $display("========================================");

        test_num     = 0;
        passed_tests = 0;
        total_tests  = 0;

        run_test_1();   // SW + LW baseline
        run_test_2();   // SB byte offset 0
        run_test_3();   // SB byte offset 1
        run_test_4();   // SB byte offset 2
        run_test_5();   // SB byte offset 3
        run_test_6();   // SH halfword offset 0
        run_test_7();   // SH halfword offset 2
        run_test_8();   // LB positive sign-extend
        run_test_9();   // LB negative sign-extend
        run_test_10();  // LBU zero-extend
        run_test_11();  // LH positive sign-extend
        run_test_12();  // LH negative sign-extend
        run_test_13();  // LHU zero-extend
        run_test_14();  // LB from byte offset 2
        run_test_15();  // LBU from byte offset 3
        run_test_16();  // LH from upper halfword (offset 2)
        run_test_17();  // LHU from upper halfword (offset 2)
        run_test_18();  // SB -> LBU round-trip
        run_test_19();  // SH -> LH round-trip
        run_test_20();  // SB isolation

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
        #100000;
        $display("[ERROR] Simulation timeout");
        $finish;
    end

endmodule
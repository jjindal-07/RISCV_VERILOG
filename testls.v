//==============================================================================
// Load / Store Testbench — SB, SH, SW, LB, LH, LW, LBU, LHU
//
// Memory model: matches test3.v style (word-addressed reg array)
// dmem_wdata is written as a full 32-bit word — the CPU must pre-merge.
//
// test6.v style (memory_chip) is also compatible because memory_chip
// handles SB/SH/SW width internally via funct3_b.
//==============================================================================

`timescale 1ns/1ps

module riscv_testbench;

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
    // Memory — word-addressed (test3.v style)
    // CPU must pre-merge bytes for SB/SH before driving dmem_wdata
    // -----------------------------------------------------------------------
    reg [31:0] imem [0:1023];
    reg [31:0] dmem [0:1023];

    assign imem_data  = imem[imem_addr[31:2]];
    assign dmem_rdata = dmem[dmem_addr[31:2]];

    always @(posedge clk)
        if (dmem_we)
            dmem[dmem_addr[31:2]] <= dmem_wdata;

    // -----------------------------------------------------------------------
    // Clock
    // -----------------------------------------------------------------------
    initial begin clk = 0; forever #5 clk = ~clk; end

    // -----------------------------------------------------------------------
    // Helpers
    // -----------------------------------------------------------------------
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
            for (j = 0; j < cycles; j = j + 1)
                @(posedge clk);
        end
    endtask

    //==========================================================================
    // TEST 1 — SW then LW (baseline)
    //==========================================================================
    task run_test_1;
    begin
        test_num++;
        $display("\n[TEST %0d] SW + LW (baseline word store/load)", test_num);
        init_memory();

        // x1 = 0xDEADBEEF
        // SW x1, 0(x0)     → dmem[0] = 0xDEADBEEF
        // LW x2, 0(x0)     → x2 = 0xDEADBEEF
        // SW x2, 4(x0)     → dmem[1] = 0xDEADBEEF
        imem[0] = 32'hDEA00093; // ADDI x1, x0, 0xDEA  (sign-extends to 0xFFFFFFEA — just a number)
        // Use a simple known value instead: x1 = 0x12345678 via LUI+ADDI
        // LUI x1, 0x12345  → x1 = 0x12345000
        imem[0] = 32'h123450B7; // LUI x1, 0x12345
        imem[1] = 32'h67808093; // ADDI x1, x1, 0x678  → x1 = 0x12345678
        imem[2] = 32'h00102023; // SW x1, 0(x0)
        imem[3] = 32'h00002103; // LW x2, 0(x0)
        imem[4] = 32'h00202223; // SW x2, 4(x0)
        imem[5] = 32'h0000006F; // halt

        reset_and_run(20);

        if (dmem[0] == 32'h12345678 && dmem[1] == 32'h12345678) begin
            $display("PASSED SW+LW");
            passed_tests++;
        end else
            $display("FAILED  dmem[0]=%h  dmem[1]=%h  (expect 12345678 12345678)",
                     dmem[0], dmem[1]);
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 2 — SB: store single byte, check only that byte changed
    //==========================================================================
    task run_test_2;
    begin
        test_num++;
        $display("\n[TEST %0d] SB byte 0 — only lowest byte written", test_num);
        init_memory();

        // Pre-fill dmem[0] with a known pattern so we can see neighbours
        dmem[0] = 32'hAABBCCDD;

        // x1 = 0x42
        // SB x1, 0(x0)  → byte 0 of dmem[0] becomes 0x42, rest stays
        imem[0] = 32'h04200093; // ADDI x1, x0, 0x42
        imem[1] = 32'h00100023; // SB x1, 0(x0)
        imem[2] = 32'h0000006F;

        reset_and_run(15);

        // Expected: 0xAABBCC42
        if (dmem[0] == 32'hAABBCC42) begin
            $display("PASSED SB byte0");
            passed_tests++;
        end else
            $display("FAILED  dmem[0]=%h  (expect AABBCC42)", dmem[0]);
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 3 — SB: store to byte offset 1
    //==========================================================================
    task run_test_3;
    begin
        test_num++;
        $display("\n[TEST %0d] SB byte 1 — second byte written", test_num);
        init_memory();

        dmem[0] = 32'hAABBCCDD;

        // SB x1, 1(x0) → byte 1 becomes 0x42
        imem[0] = 32'h04200093; // ADDI x1, x0, 0x42
        imem[1] = 32'h001000A3; // SB x1, 1(x0)
        imem[2] = 32'h0000006F;

        reset_and_run(15);

        // Expected: 0xAABB42DD
        if (dmem[0] == 32'hAABB42DD) begin
            $display("PASSED SB byte1");
            passed_tests++;
        end else
            $display("FAILED  dmem[0]=%h  (expect AABB42DD)", dmem[0]);
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 4 — SB: store to byte offset 2
    //==========================================================================
    task run_test_4;
    begin
        test_num++;
        $display("\n[TEST %0d] SB byte 2 — third byte written", test_num);
        init_memory();

        dmem[0] = 32'hAABBCCDD;

        // SB x1, 2(x0) → byte 2 becomes 0x42
        imem[0] = 32'h04200093; // ADDI x1, x0, 0x42
        imem[1] = 32'h00100123; // SB x1, 2(x0)
        imem[2] = 32'h0000006F;

        reset_and_run(15);

        // Expected: 0xAA42CCDD
        if (dmem[0] == 32'hAA42CCDD) begin
            $display("PASSED SB byte2");
            passed_tests++;
        end else
            $display("FAILED  dmem[0]=%h  (expect AA42CCDD)", dmem[0]);
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 5 — SB: store to byte offset 3
    //==========================================================================
    task run_test_5;
    begin
        test_num++;
        $display("\n[TEST %0d] SB byte 3 — highest byte written", test_num);
        init_memory();

        dmem[0] = 32'hAABBCCDD;

        // SB x1, 3(x0) → byte 3 becomes 0x42
        imem[0] = 32'h04200093; // ADDI x1, x0, 0x42
        imem[1] = 32'h001001A3; // SB x1, 3(x0)
        imem[2] = 32'h0000006F;

        reset_and_run(15);

        // Expected: 0x42BBCCDD
        if (dmem[0] == 32'h42BBCCDD) begin
            $display("PASSED SB byte3");
            passed_tests++;
        end else
            $display("FAILED  dmem[0]=%h  (expect 42BBCCDD)", dmem[0]);
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 6 — SH: store halfword at offset 0
    //==========================================================================
    task run_test_6;
    begin
        test_num++;
        $display("\n[TEST %0d] SH halfword 0 — lower 16 bits written", test_num);
        init_memory();

        dmem[0] = 32'hAABBCCDD;

        // x1 = 0x1234
        // SH x1, 0(x0) → lower halfword becomes 0x1234
        imem[0] = 32'h12300093; // ADDI x1, x0, 0x123  (12-bit imm = 0x123)
        imem[1] = 32'h00101023; // SH x1, 0(x0)
        imem[2] = 32'h0000006F;

        reset_and_run(15);

        // Expected: 0xAABB0123
        if (dmem[0] == 32'hAABB0123) begin
            $display("PASSED SH half0");
            passed_tests++;
        end else
            $display("FAILED  dmem[0]=%h  (expect AABB0123)", dmem[0]);
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 7 — SH: store halfword at offset 2
    //==========================================================================
    task run_test_7;
    begin
        test_num++;
        $display("\n[TEST %0d] SH halfword 1 — upper 16 bits written", test_num);
        init_memory();

        dmem[0] = 32'hAABBCCDD;

        // SH x1, 2(x0) → upper halfword becomes 0x0123
        imem[0] = 32'h12300093; // ADDI x1, x0, 0x123
        imem[1] = 32'h00101123; // SH x1, 2(x0)
        imem[2] = 32'h0000006F;

        reset_and_run(15);

        // Expected: 0x0123CCDD
        if (dmem[0] == 32'h0123CCDD) begin
            $display("PASSED SH half1");
            passed_tests++;
        end else
            $display("FAILED  dmem[0]=%h  (expect 0123CCDD)", dmem[0]);
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 8 — LB: sign-extend positive byte
    //==========================================================================
    task run_test_8;
    begin
        test_num++;
        $display("\n[TEST %0d] LB sign-extend positive (0x7F -> 0x0000007F)", test_num);
        init_memory();

        dmem[0] = 32'hFF_FF_FF_7F; // byte 0 = 0x7F (positive)

        imem[0] = 32'h00000083; // LB x1, 0(x0)
        imem[1] = 32'h00102023; // SW x1, 0(x0)
        imem[2] = 32'h0000006F;

        reset_and_run(15);

        if (dmem[0] == 32'h0000007F) begin
            $display("PASSED LB positive");
            passed_tests++;
        end else
            $display("FAILED  dmem[0]=%h  (expect 0000007F)", dmem[0]);
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 9 — LB: sign-extend negative byte
    //==========================================================================
    task run_test_9;
    begin
        test_num++;
        $display("\n[TEST %0d] LB sign-extend negative (0x80 -> 0xFFFFFF80)", test_num);
        init_memory();

        dmem[0] = 32'hFF_FF_FF_80; // byte 0 = 0x80 (negative when sign-extended)

        imem[0] = 32'h00000083; // LB x1, 0(x0)
        imem[1] = 32'h00102023; // SW x1, 0(x0)
        imem[2] = 32'h0000006F;

        reset_and_run(15);

        if (dmem[0] == 32'hFFFFFF80) begin
            $display("PASSED LB negative");
            passed_tests++;
        end else
            $display("FAILED  dmem[0]=%h  (expect FFFFFF80)", dmem[0]);
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 10 — LBU: zero-extend byte (0x80 -> 0x00000080)
    //==========================================================================
    task run_test_10;
    begin
        test_num++;
        $display("\n[TEST %0d] LBU zero-extend (0x80 -> 0x00000080)", test_num);
        init_memory();

        dmem[0] = 32'hFF_FF_FF_80; // byte 0 = 0x80

        imem[0] = 32'h00004083; // LBU x1, 0(x0)
        imem[1] = 32'h00102023; // SW x1, 0(x0)
        imem[2] = 32'h0000006F;

        reset_and_run(15);

        if (dmem[0] == 32'h00000080) begin
            $display("PASSED LBU");
            passed_tests++;
        end else
            $display("FAILED  dmem[0]=%h  (expect 00000080)", dmem[0]);
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 11 — LH: sign-extend positive halfword
    //==========================================================================
    task run_test_11;
    begin
        test_num++;
        $display("\n[TEST %0d] LH sign-extend positive (0x7FFF -> 0x00007FFF)", test_num);
        init_memory();

        dmem[0] = 32'hFFFF7FFF; // lower halfword = 0x7FFF

        imem[0] = 32'h00001083; // LH x1, 0(x0)
        imem[1] = 32'h00102023; // SW x1, 0(x0)
        imem[2] = 32'h0000006F;

        reset_and_run(15);

        if (dmem[0] == 32'h00007FFF) begin
            $display("PASSED LH positive");
            passed_tests++;
        end else
            $display("FAILED  dmem[0]=%h  (expect 00007FFF)", dmem[0]);
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 12 — LH: sign-extend negative halfword
    //==========================================================================
    task run_test_12;
    begin
        test_num++;
        $display("\n[TEST %0d] LH sign-extend negative (0x8000 -> 0xFFFF8000)", test_num);
        init_memory();

        dmem[0] = 32'h00008000; // lower halfword = 0x8000 (negative)

        imem[0] = 32'h00001083; // LH x1, 0(x0)
        imem[1] = 32'h00102023; // SW x1, 0(x0)
        imem[2] = 32'h0000006F;

        reset_and_run(15);

        if (dmem[0] == 32'hFFFF8000) begin
            $display("PASSED LH negative");
            passed_tests++;
        end else
            $display("FAILED  dmem[0]=%h  (expect FFFF8000)", dmem[0]);
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 13 — LHU: zero-extend halfword (0x8000 -> 0x00008000)
    //==========================================================================
    task run_test_13;
    begin
        test_num++;
        $display("\n[TEST %0d] LHU zero-extend (0x8000 -> 0x00008000)", test_num);
        init_memory();

        dmem[0] = 32'hFFFF8000; // lower halfword = 0x8000

        imem[0] = 32'h00005083; // LHU x1, 0(x0)
        imem[1] = 32'h00102023; // SW x1, 0(x0)
        imem[2] = 32'h0000006F;

        reset_and_run(15);

        if (dmem[0] == 32'h00008000) begin
            $display("PASSED LHU");
            passed_tests++;
        end else
            $display("FAILED  dmem[0]=%h  (expect 00008000)", dmem[0]);
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 14 — LB from non-zero byte offset (byte 2 of word)
    //==========================================================================
    task run_test_14;
    begin
        test_num++;
        $display("\n[TEST %0d] LB byte offset 2 — sign-extend (0x90 -> 0xFFFFFF90)", test_num);
        init_memory();

        dmem[0] = 32'hFF_90_FF_FF; // byte 2 = 0x90

        imem[0] = 32'h00200083; // LB x1, 2(x0)
        imem[1] = 32'h00102023; // SW x1, 0(x0)
        imem[2] = 32'h0000006F;

        reset_and_run(15);

        if (dmem[0] == 32'hFFFFFF90) begin
            $display("PASSED LB offset2");
            passed_tests++;
        end else
            $display("FAILED  dmem[0]=%h  (expect FFFFFF90)", dmem[0]);
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 15 — LBU from non-zero byte offset (byte 3 of word)
    //==========================================================================
    task run_test_15;
    begin
        test_num++;
        $display("\n[TEST %0d] LBU byte offset 3 — zero-extend (0xAB -> 0x000000AB)", test_num);
        init_memory();

        dmem[0] = 32'hAB_FF_FF_FF; // byte 3 = 0xAB

        imem[0] = 32'h00304083; // LBU x1, 3(x0)
        imem[1] = 32'h00102023; // SW x1, 0(x0)
        imem[2] = 32'h0000006F;

        reset_and_run(15);

        if (dmem[0] == 32'h000000AB) begin
            $display("PASSED LBU offset3");
            passed_tests++;
        end else
            $display("FAILED  dmem[0]=%h  (expect 000000AB)", dmem[0]);
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 16 — LH from upper halfword (offset 2)
    //==========================================================================
    task run_test_16;
    begin
        test_num++;
        $display("\n[TEST %0d] LH upper halfword offset 2 (0xBEEF -> 0xFFFFBEEF)", test_num);
        init_memory();

        dmem[0] = 32'hBEEF_1234; // upper halfword = 0xBEEF

        imem[0] = 32'h00201083; // LH x1, 2(x0)
        imem[1] = 32'h00102023; // SW x1, 0(x0)
        imem[2] = 32'h0000006F;

        reset_and_run(15);

        if (dmem[0] == 32'hFFFFBEEF) begin
            $display("PASSED LH upper half");
            passed_tests++;
        end else
            $display("FAILED  dmem[0]=%h  (expect FFFFBEEF)", dmem[0]);
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 17 — LHU from upper halfword (offset 2)
    //==========================================================================
    task run_test_17;
    begin
        test_num++;
        $display("\n[TEST %0d] LHU upper halfword offset 2 (0xBEEF -> 0x0000BEEF)", test_num);
        init_memory();

        dmem[0] = 32'hBEEF_1234;

        imem[0] = 32'h00205083; // LHU x1, 2(x0)
        imem[1] = 32'h00102023; // SW x1, 0(x0)
        imem[2] = 32'h0000006F;

        reset_and_run(15);

        if (dmem[0] == 32'h0000BEEF) begin
            $display("PASSED LHU upper half");
            passed_tests++;
        end else
            $display("FAILED  dmem[0]=%h  (expect 0000BEEF)", dmem[0]);
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 18 — SB then LBU round-trip
    //==========================================================================
    task run_test_18;
    begin
        test_num++;
        $display("\n[TEST %0d] SB then LBU round-trip", test_num);
        init_memory();

        // Write 0xAB to byte 1, then LBU it back
        imem[0] = 32'h0AB00093; // ADDI x1, x0, 0xAB  (sign-extends, lower 8 = 0xAB)
        imem[1] = 32'h001000A3; // SB x1, 1(x0)
        imem[2] = 32'h00104103; // LBU x2, 1(x0)
        imem[3] = 32'h00202023; // SW x2, 0(x0)
        imem[4] = 32'h0000006F;

        reset_and_run(20);

        if (dmem[0] == 32'h000000AB) begin
            $display("PASSED SB→LBU round-trip");
            passed_tests++;
        end else
            $display("FAILED  dmem[0]=%h  (expect 000000AB)", dmem[0]);
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 19 — SH then LH round-trip
    //==========================================================================
    task run_test_19;
    begin
        test_num++;
        $display("\n[TEST %0d] SH then LH round-trip", test_num);
        init_memory();

        // Write 0x1234 to upper halfword, LH it back
        imem[0] = 32'h12300093; // ADDI x1, x0, 0x123
        imem[1] = 32'h00101123; // SH x1, 2(x0)
        imem[2] = 32'h00201103; // LH x2, 2(x0)
        imem[3] = 32'h00202023; // SW x2, 0(x0)
        imem[4] = 32'h0000006F;

        reset_and_run(20);

        if (dmem[0] == 32'h00000123) begin
            $display("PASSED SH→LH round-trip");
            passed_tests++;
        end else
            $display("FAILED  dmem[0]=%h  (expect 00000123)", dmem[0]);
        total_tests++;
    end
    endtask

    //==========================================================================
    // TEST 20 — SB does NOT corrupt neighbouring bytes in the same word
    //==========================================================================
    task run_test_20;
    begin
        test_num++;
        $display("\n[TEST %0d] SB isolation — neighbours untouched", test_num);
        init_memory();

        dmem[0] = 32'h11223344;

        // Write 0xFF to byte 1 only → expect 0x1122FF44
        imem[0] = 32'h0FF00093; // ADDI x1, x0, 0xFF
        imem[1] = 32'h001000A3; // SB x1, 1(x0)
        imem[2] = 32'h0000006F;

        reset_and_run(15);

        if (dmem[0] == 32'h1122FF44) begin
            $display("PASSED SB isolation");
            passed_tests++;
        end else
            $display("FAILED  dmem[0]=%h  (expect 1122FF44)", dmem[0]);
        total_tests++;
    end
    endtask

    //==========================================================================
    // Main
    //==========================================================================
    initial begin
        $display("========================================");
        $display("Load/Store Testbench (SB SH SW LB LH LW LBU LHU)");
        $display("========================================");

        test_num    = 0;
        passed_tests = 0;
        total_tests  = 0;

        run_test_1();   // SW + LW baseline
        run_test_2();   // SB byte 0
        run_test_3();   // SB byte 1
        run_test_4();   // SB byte 2
        run_test_5();   // SB byte 3
        run_test_6();   // SH half 0
        run_test_7();   // SH half 1
        run_test_8();   // LB positive sign-extend
        run_test_9();   // LB negative sign-extend
        run_test_10();  // LBU zero-extend
        run_test_11();  // LH positive sign-extend
        run_test_12();  // LH negative sign-extend
        run_test_13();  // LHU zero-extend
        run_test_14();  // LB from byte offset 2
        run_test_15();  // LBU from byte offset 3
        run_test_16();  // LH from upper halfword
        run_test_17();  // LHU from upper halfword
        run_test_18();  // SB → LBU round-trip
        run_test_19();  // SH → LH round-trip
        run_test_20();  // SB isolation (no neighbour corruption)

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
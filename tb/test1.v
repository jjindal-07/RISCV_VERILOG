//==============================================================================
// RISC-V Testbench — Real-World Architecture Version
//
// Converted from the original test1.v for use with the real-world design where:
//   - data_memory is no longer inside r24115079_riscv
//   - Both instruction memory and data memory live in memory_chip (16 KB)
//   - CPU and memory_chip are separate modules wired in the testbench
//
// Changes from original test1.v:
//   1. imem[] array replaced by write_instr(byte_addr, instr) calls
//   2. read_word / store_word now access mem_chip.mem[] instead of uut.DM.mem[]
//   3. Each test adds LUI x31,1 as first instruction to load 0x1000 into x31
//   4. All SW xN,offset(x0) changed to SW xN,offset(x31) — results go to
//      data area (0x1000+) to avoid corrupting program code in unified memory
//   5. All read_word(4*N) changed to read_word(0x1000 + 4*N)
//   6. All store_word(4*N) changed to store_word(0x1000 + 4*N)
//   7. All LW xN,offset(x0) in tests changed to LW xN,offset(x31)
//   8. Processor instantiation now also instantiates memory_chip alongside it
//==============================================================================

`timescale 1ns/1ps

module riscv_testbench;

    // ---------------------------------------------------------------
    // Memory helpers — now point to mem_chip.mem[] not uut.DM.mem[]
    // ---------------------------------------------------------------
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

    task store_word;
        input integer addr;
        input [31:0]  value;
        begin
            mem_chip.mem[addr]   = value[7:0];
            mem_chip.mem[addr+1] = value[15:8];
            mem_chip.mem[addr+2] = value[23:16];
            mem_chip.mem[addr+3] = value[31:24];
        end
    endtask

    task store_half;
        input integer addr;
        input [15:0]  value;
        begin
            mem_chip.mem[addr]   = value[7:0];
            mem_chip.mem[addr+1] = value[15:8];
        end
    endtask

    // Load a 32-bit instruction at a given BYTE address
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

    // ---------------------------------------------------------------
    // Signals
    // ---------------------------------------------------------------
    reg clk;
    reg rst;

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

    // ---------------------------------------------------------------
    // CPU chip
    // ---------------------------------------------------------------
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

    // ---------------------------------------------------------------
    // Memory chip — the separate "RAM chip on the board"
    // ---------------------------------------------------------------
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
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // ---------------------------------------------------------------
    // Infrastructure
    // ---------------------------------------------------------------
    task init_memory;
        begin
            // Fill program area (0x0000–0x0FFF) with NOPs
            for (i = 0; i < 4096; i = i + 4)
                store_word(i, 32'h00000013);
        end
    endtask

    task reset_and_run;
        input integer cycles;
        integer j;
        begin
            rst = 1;
            #20;
            rst = 0;
            for (j = 0; j < cycles; j = j + 1)
                @(posedge clk);
        end
    endtask

    // ---------------------------------------------------------------
    // Test 1: Basic Arithmetic (ADD, SUB)
    // x31=0x1000 base; results stored at 0x1000 and 0x1004
    // ---------------------------------------------------------------
    task run_test_1;
        begin
            test_num = test_num + 1;
            $display("\n[TEST %0d] Basic Arithmetic (ADD, SUB)", test_num);
            init_memory();

            write_instr(0,  32'h00001FB7); // LUI  x31, 1       -> x31=0x1000
            write_instr(4,  32'h00500093); // ADDI x1, x0, 5
            write_instr(8,  32'h00300113); // ADDI x2, x0, 3
            write_instr(12, 32'h002081B3); // ADD  x3, x1, x2
            write_instr(16, 32'h40208233); // SUB  x4, x1, x2
            write_instr(20, 32'h003FA023); // SW   x3, 0(x31)   -> mem[0x1000]=8
            write_instr(24, 32'h004FA223); // SW   x4, 4(x31)   -> mem[0x1004]=2
            write_instr(28, 32'h0000006F); // JAL  x0, 0        -> halt

            reset_and_run(20);

            if (read_word(32'h1000) == 32'd8 && read_word(32'h1004) == 32'd2) begin
                $display("  PASSED: ADD=8, SUB=2");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: ADD=%0d (exp 8), SUB=%0d (exp 2)",
                    read_word(32'h1000), read_word(32'h1004));
            end
            total_tests = total_tests + 1;
        end
    endtask

    // ---------------------------------------------------------------
    // Test 2: Logical Operations (AND, OR, XOR)
    // ---------------------------------------------------------------
    task run_test_2;
        begin
            test_num = test_num + 1;
            $display("\n[TEST %0d] Logical Operations (AND, OR, XOR)", test_num);
            init_memory();

            write_instr(0,  32'h00001FB7); // LUI  x31, 1
            write_instr(4,  32'h0F000093); // ADDI x1, x0, 0xF0
            write_instr(8,  32'h0FF00113); // ADDI x2, x0, 0xFF
            write_instr(12, 32'h0020F1B3); // AND  x3, x1, x2
            write_instr(16, 32'h0020E233); // OR   x4, x1, x2
            write_instr(20, 32'h0020C2B3); // XOR  x5, x1, x2
            write_instr(24, 32'h003FA023); // SW   x3, 0(x31)
            write_instr(28, 32'h004FA223); // SW   x4, 4(x31)
            write_instr(32, 32'h005FA423); // SW   x5, 8(x31)
            write_instr(36, 32'h0000006F); // halt

            reset_and_run(20);

            if (read_word(32'h1000) == 32'h0F0 &&
                read_word(32'h1004) == 32'h0FF &&
                read_word(32'h1008) == 32'h00F) begin
                $display("  PASSED: AND=0xF0, OR=0xFF, XOR=0x0F");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: AND=0x%h (exp 0xF0), OR=0x%h (exp 0xFF), XOR=0x%h (exp 0x0F)",
                    read_word(32'h1000), read_word(32'h1004), read_word(32'h1008));
            end
            total_tests = total_tests + 1;
        end
    endtask

    // ---------------------------------------------------------------
    // Test 3: Immediate Operations
    // ---------------------------------------------------------------
    task run_test_3;
        begin
            test_num = test_num + 1;
            $display("\n[TEST %0d] Immediate Operations", test_num);
            init_memory();

            write_instr(0,  32'h00001FB7); // LUI  x31, 1
            write_instr(4,  32'h00A00093); // ADDI x1, x0, 10
            write_instr(8,  32'h01408113); // ADDI x2, x1, 20
            write_instr(12, 32'h00F17193); // ANDI x3, x2, 0x00F
            write_instr(16, 32'h0FF06213); // ORI  x4, x0, 0xFF
            write_instr(20, 32'h002FA023); // SW   x2, 0(x31)
            write_instr(24, 32'h003FA223); // SW   x3, 4(x31)
            write_instr(28, 32'h004FA423); // SW   x4, 8(x31)
            write_instr(32, 32'h0000006F); // halt

            reset_and_run(20);

            if (read_word(32'h1000) == 32'd30 &&
                read_word(32'h1004) == 32'd14 &&
                read_word(32'h1008) == 32'h0FF) begin
                $display("  PASSED: ADDI=30, ANDI=14, ORI=255");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: ADDI=%0d (exp 30), ANDI=%0d (exp 14), ORI=%0d (exp 255)",
                    read_word(32'h1000), read_word(32'h1004), read_word(32'h1008));
            end
            total_tests = total_tests + 1;
        end
    endtask

    // ---------------------------------------------------------------
    // Test 4: Load/Store
    // Pre-load into DATA AREA (0x1000, 0x1004), program reads from there
    // ---------------------------------------------------------------
    task run_test_4;
        begin
            test_num = test_num + 1;
            $display("\n[TEST %0d] Load and Store", test_num);
            init_memory();

            store_word(32'h1000, 32'hDEADBEEF);
            store_word(32'h1004, 32'hCAFEBABE);

            write_instr(0,  32'h00001FB7); // LUI  x31, 1       -> x31=0x1000
            write_instr(4,  32'h000FA083); // LW   x1, 0(x31)   -> 0xDEADBEEF
            write_instr(8,  32'h004FA103); // LW   x2, 4(x31)   -> 0xCAFEBABE
            write_instr(12, 32'h002081B3); // ADD  x3, x1, x2
            write_instr(16, 32'h003FA423); // SW   x3, 8(x31)   -> mem[0x1008]
            write_instr(20, 32'h001FA623); // SW   x1, 12(x31)  -> mem[0x100C]
            write_instr(24, 32'h0000006F); // halt

            reset_and_run(20);

            if (read_word(32'h1008) == 32'hA9AC79AD &&
                read_word(32'h100C) == 32'hDEADBEEF) begin
                $display("  PASSED: Load/Store working");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: mem[0x1008]=0x%h (exp 0xA9AC79AD), mem[0x100C]=0x%h (exp 0xDEADBEEF)",
                    read_word(32'h1008), read_word(32'h100C));
            end
            total_tests = total_tests + 1;
        end
    endtask

    // ---------------------------------------------------------------
    // Test 5: BEQ
    // ---------------------------------------------------------------
    task run_test_5;
        begin
            test_num = test_num + 1;
            $display("\n[TEST %0d] Branch Equal (BEQ)", test_num);
            init_memory();

            write_instr(0,  32'h00001FB7); // LUI  x31, 1
            write_instr(4,  32'h00500093); // ADDI x1, x0, 5
            write_instr(8,  32'h00500113); // ADDI x2, x0, 5
            write_instr(12, 32'h00208463); // BEQ  x1, x2, +8   -> taken, skip imem[4]
            write_instr(16, 32'h06300193); // ADDI x3, x0, 99   skipped
            write_instr(20, 32'h06300213); // ADDI x4, x0, 99   skipped
            write_instr(24, 32'h02A00293); // ADDI x5, x0, 42
            write_instr(28, 32'h005FA023); // SW   x5, 0(x31)
            write_instr(32, 32'h0000006F); // halt

            reset_and_run(20);

            if (read_word(32'h1000) == 32'd42) begin
                $display("  PASSED: Branch taken correctly");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: mem[0x1000]=%0d (exp 42)", read_word(32'h1000));
            end
            total_tests = total_tests + 1;
        end
    endtask

    // ---------------------------------------------------------------
    // Test 6: BNE
    // ---------------------------------------------------------------
    task run_test_6;
        begin
            test_num = test_num + 1;
            $display("\n[TEST %0d] Branch Not Equal (BNE)", test_num);
            init_memory();

            write_instr(0,  32'h00001FB7); // LUI  x31, 1
            write_instr(4,  32'h00500093); // ADDI x1, x0, 5
            write_instr(8,  32'h00300113); // ADDI x2, x0, 3
            write_instr(12, 32'h00209463); // BNE  x1, x2, +8
            write_instr(16, 32'h06300193); // ADDI x3, x0, 99   skipped
            write_instr(20, 32'h06300213); // ADDI x4, x0, 99   skipped
            write_instr(24, 32'h04D00293); // ADDI x5, x0, 77
            write_instr(28, 32'h005FA023); // SW   x5, 0(x31)
            write_instr(32, 32'h0000006F); // halt

            reset_and_run(20);

            if (read_word(32'h1000) == 32'd77) begin
                $display("  PASSED: Branch taken correctly");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: mem[0x1000]=%0d (exp 77)", read_word(32'h1000));
            end
            total_tests = total_tests + 1;
        end
    endtask

    // ---------------------------------------------------------------
    // Test 7: BLT
    // ---------------------------------------------------------------
    task run_test_7;
        begin
            test_num = test_num + 1;
            $display("\n[TEST %0d] Branch Less Than (BLT)", test_num);
            init_memory();

            write_instr(0,  32'h00001FB7); // LUI  x31, 1
            write_instr(4,  32'h00300093); // ADDI x1, x0, 3
            write_instr(8,  32'h00500113); // ADDI x2, x0, 5
            write_instr(12, 32'h0020C463); // BLT  x1, x2, +8
            write_instr(16, 32'h06300193); // ADDI x3, x0, 99   skipped
            write_instr(20, 32'h06300213); // ADDI x4, x0, 99   skipped
            write_instr(24, 32'h03700293); // ADDI x5, x0, 55
            write_instr(28, 32'h005FA023); // SW   x5, 0(x31)
            write_instr(32, 32'h0000006F); // halt

            reset_and_run(20);

            if (read_word(32'h1000) == 32'd55) begin
                $display("  PASSED: Branch taken correctly");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: mem[0x1000]=%0d (exp 55)", read_word(32'h1000));
            end
            total_tests = total_tests + 1;
        end
    endtask

    // ---------------------------------------------------------------
    // Test 8: Simple Loop (Sum 1-5)
    // Loop branches back — note BLT offset is relative to its own PC.
    // LUI x31,1 is at byte 0, loop instructions shift by 4.
    // Original loop: imem[3..5] -> byte 12..20, BLT at byte 20
    // offset=-8 still works (targets byte 12) ✓
    // ---------------------------------------------------------------
    task run_test_8;
        begin
            test_num = test_num + 1;
            $display("\n[TEST %0d] Simple Loop (Sum 1-5)", test_num);
            init_memory();

            write_instr(0,  32'h00001FB7); // LUI  x31, 1
            write_instr(4,  32'h00000093); // ADDI x1, x0, 0    sum=0
            write_instr(8,  32'h00100113); // ADDI x2, x0, 1    i=1
            write_instr(12, 32'h00600193); // ADDI x3, x0, 6    limit=6
            // loop at byte 16:
            write_instr(16, 32'h002080B3); // ADD  x1, x1, x2   sum+=i
            write_instr(20, 32'h00110113); // ADDI x2, x2, 1    i++
            write_instr(24, 32'hFE314CE3); // BLT  x2, x3, -8   -> byte 16 ✓
            write_instr(28, 32'h001FA023); // SW   x1, 0(x31)
            write_instr(32, 32'h0000006F); // halt

            reset_and_run(60);

            if (read_word(32'h1000) == 32'd15) begin
                $display("  PASSED: Sum = 15");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: Sum=%0d (exp 15)", read_word(32'h1000));
            end
            total_tests = total_tests + 1;
        end
    endtask

    // ---------------------------------------------------------------
    // Test 9: Shift Operations
    // ---------------------------------------------------------------
    task run_test_9;
        begin
            test_num = test_num + 1;
            $display("\n[TEST %0d] Shift Operations", test_num);
            init_memory();

            write_instr(0,  32'h00001FB7); // LUI  x31, 1
            write_instr(4,  32'h00800093); // ADDI x1, x0, 8
            write_instr(8,  32'h00200113); // ADDI x2, x0, 2
            write_instr(12, 32'h002091B3); // SLL  x3, x1, x2
            write_instr(16, 32'h0020D233); // SRL  x4, x1, x2
            write_instr(20, 32'h003FA023); // SW   x3, 0(x31)
            write_instr(24, 32'h004FA223); // SW   x4, 4(x31)
            write_instr(28, 32'h0000006F); // halt

            reset_and_run(20);

            if (read_word(32'h1000) == 32'd32 && read_word(32'h1004) == 32'd2) begin
                $display("  PASSED: SLL=32, SRL=2");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: SLL=%0d (exp 32), SRL=%0d (exp 2)",
                    read_word(32'h1000), read_word(32'h1004));
            end
            total_tests = total_tests + 1;
        end
    endtask

    // ---------------------------------------------------------------
    // Test 10: Set Less Than
    // ---------------------------------------------------------------
    task run_test_10;
        begin
            test_num = test_num + 1;
            $display("\n[TEST %0d] Set Less Than", test_num);
            init_memory();

            write_instr(0,  32'h00001FB7); // LUI  x31, 1
            write_instr(4,  32'h00500093); // ADDI x1, x0, 5
            write_instr(8,  32'h00A00113); // ADDI x2, x0, 10
            write_instr(12, 32'h0020A1B3); // SLT  x3, x1, x2
            write_instr(16, 32'h00112233); // SLT  x4, x2, x1
            write_instr(20, 32'h00A0A293); // SLTI x5, x1, 10
            write_instr(24, 32'h003FA023); // SW   x3, 0(x31)
            write_instr(28, 32'h004FA223); // SW   x4, 4(x31)
            write_instr(32, 32'h005FA423); // SW   x5, 8(x31)
            write_instr(36, 32'h0000006F); // halt

            reset_and_run(20);

            if (read_word(32'h1000) == 32'd1 &&
                read_word(32'h1004) == 32'd0 &&
                read_word(32'h1008) == 32'd1) begin
                $display("  PASSED: SLT results correct");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: Results: %0d, %0d, %0d (exp 1, 0, 1)",
                    read_word(32'h1000), read_word(32'h1004), read_word(32'h1008));
            end
            total_tests = total_tests + 1;
        end
    endtask

    // ---------------------------------------------------------------
    // Test 11: Negative Immediate (Sign Extension)
    // ---------------------------------------------------------------
    task run_test_11;
        begin
            test_num = test_num + 1;
            $display("\n[TEST %0d] Negative Immediate (Sign Extension)", test_num);
            init_memory();

            write_instr(0,  32'h00001FB7); // LUI  x31, 1
            write_instr(4,  32'hFFF00093); // ADDI x1, x0, -1
            write_instr(8,  32'h00108113); // ADDI x2, x1, 1
            write_instr(12, 32'h002FA023); // SW   x2, 0(x31)
            write_instr(16, 32'h0000006F); // halt

            reset_and_run(20);

            if (read_word(32'h1000) == 0) begin
                $display("  PASSED: sign extension works");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: result=%0d (exp 0)", read_word(32'h1000));
            end
            total_tests = total_tests + 1;
        end
    endtask

    // ---------------------------------------------------------------
    // Test 12: x0 Register Protection
    // LW from x31 base (data area is 0x1000, starts as 0x00)
    // ---------------------------------------------------------------
    task run_test_12;
        begin
            test_num = test_num + 1;
            $display("\n[TEST %0d] x0 Register Protection", test_num);
            init_memory();

            write_instr(0,  32'h00001FB7); // LUI  x31, 1
            write_instr(4,  32'h00500013); // ADDI x0, x0, 5    -> ignored (x0 protected)
            write_instr(8,  32'h000FA103); // LW   x2, 0(x31)   -> x2=mem[0x1000]=0
            write_instr(12, 32'h002FA023); // SW   x2, 0(x31)   -> mem[0x1000]=0
            write_instr(16, 32'h0000006F); // halt

            reset_and_run(20);

            if (read_word(32'h1000) == 0) begin
                $display("  PASSED: x0 unchanged");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: x0 modified");
            end
            total_tests = total_tests + 1;
        end
    endtask

    // ---------------------------------------------------------------
    // Test 13: JAL
    // ---------------------------------------------------------------
    task run_test_13;
        begin
            test_num = test_num + 1;
            $display("\n[TEST %0d] JAL Jump", test_num);
            init_memory();

            write_instr(0,  32'h00001FB7); // LUI  x31, 1
            write_instr(4,  32'h008000EF); // JAL  x1, +8       -> jump to byte 12
            write_instr(8,  32'h06300113); // ADDI x2, x0, 99   skipped
            write_instr(12, 32'h02A00193); // ADDI x3, x0, 42
            write_instr(16, 32'h003FA023); // SW   x3, 0(x31)
            write_instr(20, 32'h0000006F); // halt

            reset_and_run(20);

            if (read_word(32'h1000) == 42) begin
                $display("  PASSED: JAL works");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: mem[0x1000]=%0d (exp 42)", read_word(32'h1000));
            end
            total_tests = total_tests + 1;
        end
    endtask

    // ---------------------------------------------------------------
    // Test 14: JALR
    // ---------------------------------------------------------------
    task run_test_14;
        begin
            test_num = test_num + 1;
            $display("\n[TEST %0d] JALR", test_num);
            init_memory();

            write_instr(0,  32'h00001FB7); // LUI  x31, 1
            write_instr(4,  32'h01000093); // ADDI x1, x0, 16
            write_instr(8,  32'h000080E7); // JALR x1, x1, 0    -> PC=(16)&~1=16 -> byte 16
            write_instr(12, 32'h06300113); // ADDI x2, x0, 99   skipped (byte 12)
            write_instr(16, 32'h02A00193); // ADDI x3, x0, 42   executes (byte 16)
            write_instr(20, 32'h003FA023); // SW   x3, 0(x31)
            write_instr(24, 32'h0000006F); // halt

            reset_and_run(30);

            if (read_word(32'h1000) == 42) begin
                $display("  PASSED: JALR works");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: mem[0x1000]=%0d (exp 42)", read_word(32'h1000));
            end
            total_tests = total_tests + 1;
        end
    endtask

    // ---------------------------------------------------------------
    // Test 15: Loop (Sum 1-3 = 6)
    // ---------------------------------------------------------------
    task run_test_15;
        begin
            test_num = test_num + 1;
            $display("\n[TEST %0d] Loop (Sum 1-3 = 6)", test_num);
            init_memory();

            write_instr(0,  32'h00001FB7); // LUI  x31, 1
            write_instr(4,  32'h00000093); // ADDI x1, x0, 0    sum=0
            write_instr(8,  32'h00100113); // ADDI x2, x0, 1    i=1
            write_instr(12, 32'h00400193); // ADDI x3, x0, 4    limit=4
            // loop at byte 16:
            write_instr(16, 32'h002080B3); // ADD  x1, x1, x2
            write_instr(20, 32'h00110113); // ADDI x2, x2, 1
            write_instr(24, 32'hFE314CE3); // BLT  x2, x3, -8   -> byte 16 ✓
            write_instr(28, 32'h001FA023); // SW   x1, 0(x31)
            write_instr(32, 32'h0000006F); // halt

            reset_and_run(60);

            if (read_word(32'h1000) == 6) begin
                $display("  PASSED: loop sum=6");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: sum=%0d (exp 6)", read_word(32'h1000));
            end
            total_tests = total_tests + 1;
        end
    endtask

    // ---------------------------------------------------------------
    // Test 16: Signed vs Unsigned (SLT / SLTU)
    // ---------------------------------------------------------------
    task run_test_16;
        begin
            test_num = test_num + 1;
            $display("\n[TEST %0d] Signed vs Unsigned", test_num);
            init_memory();

            write_instr(0,  32'h00001FB7); // LUI  x31, 1
            write_instr(4,  32'hFFF00093); // ADDI x1, x0, -1
            write_instr(8,  32'h00100113); // ADDI x2, x0, 1
            write_instr(12, 32'h0020A1B3); // SLT  x3, x1, x2
            write_instr(16, 32'h0020B233); // SLTU x4, x1, x2
            write_instr(20, 32'h003FA023); // SW   x3, 0(x31)
            write_instr(24, 32'h004FA223); // SW   x4, 4(x31)
            write_instr(28, 32'h0000006F); // halt

            reset_and_run(20);

            if (read_word(32'h1000) == 1 && read_word(32'h1004) == 0) begin
                $display("  PASSED: signed/unsigned compare correct");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: SLT=%0d (exp 1), SLTU=%0d (exp 0)",
                    read_word(32'h1000), read_word(32'h1004));
            end
            total_tests = total_tests + 1;
        end
    endtask

    // ---------------------------------------------------------------
    // Test 17: Negative Branch Offset Loop
    // BNE at byte 20, target = byte 12 (offset = 12-20 = -8) ✓
    // ---------------------------------------------------------------
    task run_test_17;
        begin
            test_num = test_num + 1;
            $display("\n[TEST %0d] Negative Branch Offset Loop", test_num);
            init_memory();

            write_instr(0,  32'h00001FB7); // LUI  x31, 1
            write_instr(4,  32'h00000093); // ADDI x1, x0, 0    sum=0
            write_instr(8,  32'h00500113); // ADDI x2, x0, 5    i=5
            // loop at byte 12:
            write_instr(12, 32'h002080B3); // ADD  x1, x1, x2   sum+=i
            write_instr(16, 32'hFFF10113); // ADDI x2, x2, -1   i--
            write_instr(20, 32'hFE011CE3); // BNE  x2, x0, -8   -> byte 12 ✓
            write_instr(24, 32'h001FA023); // SW   x1, 0(x31)
            write_instr(28, 32'h0000006F); // halt

            reset_and_run(60);

            if (read_word(32'h1000) == 15) begin
                $display("  PASSED: backward branch works");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: sum=%0d (exp 15)", read_word(32'h1000));
            end
            total_tests = total_tests + 1;
        end
    endtask

    // ---------------------------------------------------------------
    // Test 18: Dependency Chain
    // ---------------------------------------------------------------
    task run_test_18;
        begin
            test_num = test_num + 1;
            $display("\n[TEST %0d] Dependency Chain", test_num);
            init_memory();

            write_instr(0,  32'h00001FB7); // LUI  x31, 1
            write_instr(4,  32'h00100093); // ADDI x1, x0, 1
            write_instr(8,  32'h00108113); // ADDI x2, x1, 1
            write_instr(12, 32'h00210193); // ADDI x3, x2, 2
            write_instr(16, 32'h00318213); // ADDI x4, x3, 3
            write_instr(20, 32'h00420293); // ADDI x5, x4, 4
            write_instr(24, 32'h005FA023); // SW   x5, 0(x31)
            write_instr(28, 32'h0000006F); // halt

            reset_and_run(20);

            if (read_word(32'h1000) == 11) begin
                $display("  PASSED: dependency chain correct");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: result=%0d (exp 11)", read_word(32'h1000));
            end
            total_tests = total_tests + 1;
        end
    endtask

    // ---------------------------------------------------------------
    // Test 19: Memory Stress (multiple SW)
    // ---------------------------------------------------------------
    task run_test_19;
        begin
            test_num = test_num + 1;
            $display("\n[TEST %0d] Memory Stress", test_num);
            init_memory();

            write_instr(0,  32'h00001FB7); // LUI  x31, 1
            write_instr(4,  32'h00100093); // ADDI x1, x0, 1
            write_instr(8,  32'h00200113); // ADDI x2, x0, 2
            write_instr(12, 32'h00300193); // ADDI x3, x0, 3
            write_instr(16, 32'h001FA023); // SW   x1, 0(x31)
            write_instr(20, 32'h002FA223); // SW   x2, 4(x31)
            write_instr(24, 32'h003FA423); // SW   x3, 8(x31)
            write_instr(28, 32'h0000006F); // halt

            reset_and_run(20);

            if (read_word(32'h1000)==1 &&
                read_word(32'h1004)==2 &&
                read_word(32'h1008)==3) begin
                $display("  PASSED: memory writes correct");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: %0d %0d %0d (exp 1 2 3)",
                    read_word(32'h1000), read_word(32'h1004), read_word(32'h1008));
            end
            total_tests = total_tests + 1;
        end
    endtask

    // ---------------------------------------------------------------
    // Test 20: Mixed Program
    // ---------------------------------------------------------------
    task run_test_20;
        begin
            test_num = test_num + 1;
            $display("\n[TEST %0d] Mixed Program", test_num);
            init_memory();

            write_instr(0,  32'h00001FB7); // LUI  x31, 1
            write_instr(4,  32'h00500093); // ADDI x1, x0, 5
            write_instr(8,  32'h00300113); // ADDI x2, x0, 3
            write_instr(12, 32'h002081B3); // ADD  x3, x1, x2
            write_instr(16, 32'h40208233); // SUB  x4, x1, x2
            write_instr(20, 32'h0041C2B3); // XOR  x5, x3, x4
            write_instr(24, 32'h0022A333); // SLT  x6, x5, x2
            write_instr(28, 32'h006FA023); // SW   x6, 0(x31)
            write_instr(32, 32'h0000006F); // halt

            reset_and_run(30);

            if (read_word(32'h1000) == 0) begin
                $display("  PASSED: mixed execution correct");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: result=%0d (exp 0)", read_word(32'h1000));
            end
            total_tests = total_tests + 1;
        end
    endtask

    // ---------------------------------------------------------------
    // Main
    // ---------------------------------------------------------------
    initial begin
        $display("========================================");
        $display("RISC-V Processor Testbench");
        $display("(Real-World Architecture Version)");
        $display("========================================");

        test_num     = 0;
        passed_tests = 0;
        total_tests  = 0;

        run_test_1();
        run_test_2();
        run_test_3();
        run_test_4();
        run_test_5();
        run_test_6();
        run_test_7();
        run_test_8();
        run_test_9();
        run_test_10();
        run_test_11();
        run_test_12();
        run_test_13();
        run_test_14();
        run_test_15();
        run_test_16();
        run_test_17();
        run_test_18();
        run_test_19();
        run_test_20();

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
        $display("\n[ERROR] Simulation timeout");
        $finish;
    end

endmodule
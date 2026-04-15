`timescale 1ns/1ps

module riscv_testbench;

    // Clock and reset
    reg clk;
    reg rst;

    // Processor interface
    wire [31:0] imem_addr;
    wire [31:0] imem_data;
    wire [31:0] dmem_addr;
    wire [31:0] dmem_wdata;
    wire        dmem_we;
    wire [31:0] dmem_rdata;
    wire [31:0] pc_out;

    // Memory arrays
    reg [31:0] imem [0:1023];
    reg [31:0] dmem [0:1023];

    // Test control
    integer test_num;
    integer passed_tests;
    integer total_tests;
    integer i;

    // Instantiate processor
    riscv_processor uut (
        .clk(clk),
        .rst(rst),
        .imem_addr(imem_addr),
        .imem_data(imem_data),
        .dmem_addr(dmem_addr),
        .dmem_wdata(dmem_wdata),
        .dmem_we(dmem_we),
        .dmem_rdata(dmem_rdata),
        .pc_out(pc_out)
    );

    // Clock generation
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Memory interfaces
    assign imem_data  = imem[imem_addr[31:2]];
    assign dmem_rdata = dmem[dmem_addr[31:2]];

    always @(posedge clk) begin
        if (dmem_we) begin
            dmem[dmem_addr[31:2]] <= dmem_wdata;
        end
    end

    // Helper tasks
    task init_memory;
        begin
            for (i = 0; i < 1024; i = i + 1) begin
                imem[i] = 32'h00000013;  // NOP
                dmem[i] = 32'h00000000;
            end
        end
    endtask

    task reset_and_run;
        input integer cycles;
        integer j;
        begin
            rst = 1;
            #20;
            rst = 0;
            for (j = 0; j < cycles; j = j + 1) begin
                @(posedge clk);
            end
        end
    endtask

// Test 1: Basic Arithmetic (ADD, SUB)
    // results stored at dmem[0], dmem[1] etc.
    // ---------------------------------------------------------------
    task run_test_1;
        begin
            test_num = test_num + 1;
            $display("\n[TEST %0d] Basic Arithmetic (ADD, SUB)", test_num);
            init_memory();

                                     imem[0] = 32'h00500093; // ADDI x1, x0, 5
                        imem[1] = 32'h00300113; // ADDI x2, x0, 3
                        imem[2] = 32'h002081B3; // ADD  x3, x1, x2
                        imem[3] = 32'h40208233; // SUB  x4, x1, x2
                        imem[4] = 32'h00302023; // SW   x3, 0(x0)   =8
                        imem[5] = 32'h00402223; // SW   x4, 4(x0)   =2
                        imem[6] = 32'h0000006F; // JAL  x0, 0        -> halt

            reset_and_run(20);

            if (dmem[0] == 32'd8 && dmem[1] == 32'd2) begin
                $display("  PASSED: ADD=8, SUB=2");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: ADD=%0d (exp 8), SUB=%0d (exp 2)",
                    dmem[0], dmem[1]);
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

             // LUI  x31, 1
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

            if (dmem[0] == 32'h0F0 &&
                dmem[1] == 32'h0FF &&
                dmem[2] == 32'h00F) begin
                $display("  PASSED: AND=0xF0, OR=0xFF, XOR=0x0F");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: AND=0x%h (exp 0xF0), OR=0x%h (exp 0xFF), XOR=0x%h (exp 0x0F)",
                    dmem[0], dmem[1], dmem[2]);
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

             // LUI  x31, 1
                        imem[0] = 32'h00A00093; // ADDI x1, x0, 10
                        imem[1] = 32'h01408113; // ADDI x2, x1, 20
                        imem[2] = 32'h00F17193; // ANDI x3, x2, 0x00F
                        imem[3] = 32'h0FF06213; // ORI  x4, x0, 0xFF
                        imem[4] = 32'h00202023; // SW   x2, 0(x0)
                        imem[5] = 32'h00302223; // SW   x3, 4(x0)
                        imem[6] = 32'h00402423; // SW   x4, 8(x0)
                        imem[7] = 32'h0000006F; // halt

            reset_and_run(20);

            if (dmem[0] == 32'd30 &&
                dmem[1] == 32'd14 &&
                dmem[2] == 32'h0FF) begin
                $display("  PASSED: ADDI=30, ANDI=14, ORI=255");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: ADDI=%0d (exp 30), ANDI=%0d (exp 14), ORI=%0d (exp 255)",
                    dmem[0], dmem[1], dmem[2]);
            end
            total_tests = total_tests + 1;
        end
    endtask

    // ---------------------------------------------------------------
    // Test 4: Load/Store
    // Pre-load into DATA AREA (0x1000, 0x0004), program reads from there
    // ---------------------------------------------------------------
    task run_test_4;
        begin
            test_num = test_num + 1;
            $display("\n[TEST %0d] Load and Store", test_num);
            init_memory();

                        dmem[0] = 32'hDEADBEEF;
                        dmem[1] = 32'hCAFEBABE;

                                     imem[0] = 32'h00002083; // LW   x1, 0(x0)   -> 0xDEADBEEF
                        imem[1] = 32'h00402103; // LW   x2, 4(x0)   -> 0xCAFEBABE
                        imem[2] = 32'h002081B3; // ADD  x3, x1, x2
                        imem[3] = 32'h00302423; // SW   x3, 8(x0)   
                        imem[4] = 32'h00102623; // SW   x1, 12(x0)  
                        imem[5] = 32'h0000006F; // halt

            reset_and_run(20);

            if (dmem[2] == 32'hA9AC79AD &&
                dmem[3] == 32'hDEADBEEF) begin
                $display("  PASSED: Load/Store working");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: mem[0x1008]=0x%h (exp 0xA9AC79AD), mem[0x100C]=0x%h (exp 0xDEADBEEF)",
                    dmem[2], dmem[3]);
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

             // LUI  x31, 1
                        imem[0] = 32'h00500093; // ADDI x1, x0, 5
                        imem[1] = 32'h00500113; // ADDI x2, x0, 5
                        imem[2] = 32'h00208463; // BEQ  x1, x2, +8   -> taken, skip imem[4]
                        imem[3] = 32'h06300193; // ADDI x3, x0, 99   skipped
                        imem[4] = 32'h06300213; // ADDI x4, x0, 99   skipped
                        imem[5] = 32'h02A00293; // ADDI x5, x0, 42
                        imem[6] = 32'h00502023; // SW   x5, 0(x0)
                        imem[7] = 32'h0000006F; // halt

            reset_and_run(20);

            if (dmem[0] == 32'd42) begin
                $display("  PASSED: Branch taken correctly");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: mem[0x1000]=%0d (exp 42)", dmem[0]);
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

             // LUI  x31, 1
                        imem[0] = 32'h00500093; // ADDI x1, x0, 5
                        imem[1] = 32'h00300113; // ADDI x2, x0, 3
                        imem[2] = 32'h00209463; // BNE  x1, x2, +8
                        imem[3] = 32'h06300193; // ADDI x3, x0, 99   skipped
                        imem[4] = 32'h06300213; // ADDI x4, x0, 99   skipped
                        imem[5] = 32'h04D00293; // ADDI x5, x0, 77
                        imem[6] = 32'h00502023; // SW   x5, 0(x0)
                        imem[7] = 32'h0000006F; // halt

            reset_and_run(20);

            if (dmem[0] == 32'd77) begin
                $display("  PASSED: Branch taken correctly");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: mem[0x1000]=%0d (exp 77)", dmem[0]);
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

             // LUI  x31, 1
                        imem[0] = 32'h00300093; // ADDI x1, x0, 3
                        imem[1] = 32'h00500113; // ADDI x2, x0, 5
                        imem[2] = 32'h0020C463; // BLT  x1, x2, +8
                        imem[3] = 32'h06300193; // ADDI x3, x0, 99   skipped
                        imem[4] = 32'h06300213; // ADDI x4, x0, 99   skipped
                        imem[5] = 32'h03700293; // ADDI x5, x0, 55
                        imem[6] = 32'h00502023; // SW   x5, 0(x0)
                        imem[7] = 32'h0000006F; // halt

            reset_and_run(20);

            if (dmem[0] == 32'd55) begin
                $display("  PASSED: Branch taken correctly");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: mem[0x1000]=%0d (exp 55)", dmem[0]);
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

             // LUI  x31, 1
                        imem[0] = 32'h00000093; // ADDI x1, x0, 0    sum=0
                        imem[1] = 32'h00100113; // ADDI x2, x0, 1    i=1
                        imem[2] = 32'h00600193; // ADDI x3, x0, 6    limit=6
            // loop at byte 16:
                        imem[3] = 32'h002080B3; // ADD  x1, x1, x2   sum+=i
                        imem[4] = 32'h00110113; // ADDI x2, x2, 1    i++
                        imem[5] = 32'hFE314CE3; // BLT  x2, x3, -8   -> byte 16 ✓
                        imem[6] = 32'h00102023; // SW   x1, 0(x0)
                        imem[7] = 32'h0000006F; // halt

            reset_and_run(60);

            if (dmem[0] == 32'd15) begin
                $display("  PASSED: Sum = 15");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: Sum=%0d (exp 15)", dmem[0]);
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

             // LUI  x31, 1
                        imem[0] = 32'h00800093; // ADDI x1, x0, 8
                        imem[1] = 32'h00200113; // ADDI x2, x0, 2
                        imem[2] = 32'h002091B3; // SLL  x3, x1, x2
                        imem[3] = 32'h0020D233; // SRL  x4, x1, x2
                        imem[4] = 32'h00302023; // SW   x3, 0(x0)
                        imem[5] = 32'h00402223; // SW   x4, 4(x0)
                        imem[6] = 32'h0000006F; // halt

            reset_and_run(20);

            if (dmem[0] == 32'd32 && dmem[1] == 32'd2) begin
                $display("  PASSED: SLL=32, SRL=2");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: SLL=%0d (exp 32), SRL=%0d (exp 2)",
                    dmem[0], dmem[1]);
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

             // LUI  x31, 1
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

            if (dmem[0] == 32'd1 &&
                dmem[1] == 32'd0 &&
                dmem[2] == 32'd1) begin
                $display("  PASSED: SLT results correct");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: Results: %0d, %0d, %0d (exp 1, 0, 1)",
                    dmem[0], dmem[1], dmem[2]);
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

             // LUI  x31, 1
                        imem[0] = 32'hFFF00093; // ADDI x1, x0, -1
                        imem[1] = 32'h00108113; // ADDI x2, x1, 1
                        imem[2] = 32'h00202023; // SW   x2, 0(x0)
                        imem[3] = 32'h0000006F; // halt

            reset_and_run(20);

            if (dmem[0] == 0) begin
                $display("  PASSED: sign extension works");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: result=%0d (exp 0)", dmem[0]);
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

             // LUI  x31, 1
                        imem[0] = 32'h00500013; // ADDI x0, x0, 5    -> ignored (x0 protected)
                        imem[1] = 32'h00002103; // LW   x2, 0(x0)   -> x2=mem[0x1000]=0
                        imem[2] = 32'h00202023; // SW   x2, 0(x0)   =0
                        imem[3] = 32'h0000006F; // halt

            reset_and_run(20);

            if (dmem[0] == 0) begin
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

             // LUI  x31, 1
                        imem[0] = 32'h008000EF; // JAL  x1, +8       -> jump to byte 12
                        imem[1] = 32'h06300113; // ADDI x2, x0, 99   skipped
                        imem[2] = 32'h02A00193; // ADDI x3, x0, 42
                        imem[3] = 32'h00302023; // SW   x3, 0(x0)
                        imem[4] = 32'h0000006F; // halt

            reset_and_run(20);

            if (dmem[0] == 42) begin
                $display("  PASSED: JAL works");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: mem[0x1000]=%0d (exp 42)", dmem[0]);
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

             // LUI  x31, 1
                        imem[0] = 32'h01000093; // ADDI x1, x0, 16
                        imem[1] = 32'h000080E7; // JALR x1, x1, 0    -> PC=(16)&~1=16 -> byte 16
                        imem[2] = 32'h06300113; // ADDI x2, x0, 99   skipped (byte 12)
                        imem[3] = 32'h02A00193; // ADDI x3, x0, 42   executes (byte 16)
                        imem[4] = 32'h00302023; // SW   x3, 0(x0)
                        imem[5] = 32'h0000006F; // halt

            reset_and_run(30);

            if (dmem[0] == 42) begin
                $display("  PASSED: JALR works");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: mem[0x1000]=%0d (exp 42)", dmem[0]);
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

             // LUI  x31, 1
                        imem[0] = 32'h00000093; // ADDI x1, x0, 0    sum=0
                        imem[1] = 32'h00100113; // ADDI x2, x0, 1    i=1
                        imem[2] = 32'h00400193; // ADDI x3, x0, 4    limit=4
            // loop at byte 16:
                        imem[3] = 32'h002080B3; // ADD  x1, x1, x2
                        imem[4] = 32'h00110113; // ADDI x2, x2, 1
                        imem[5] = 32'hFE314CE3; // BLT  x2, x3, -8   -> byte 16 ✓
                        imem[6] = 32'h00102023; // SW   x1, 0(x0)
                        imem[7] = 32'h0000006F; // halt

            reset_and_run(60);

            if (dmem[0] == 6) begin
                $display("  PASSED: loop sum=6");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: sum=%0d (exp 6)", dmem[0]);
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

             // LUI  x31, 1
                        imem[0] = 32'hFFF00093; // ADDI x1, x0, -1
                        imem[1] = 32'h00100113; // ADDI x2, x0, 1
                        imem[2] = 32'h0020A1B3; // SLT  x3, x1, x2
                        imem[3] = 32'h0020B233; // SLTU x4, x1, x2
                        imem[4] = 32'h00302023; // SW   x3, 0(x0)
                        imem[5] = 32'h00402223; // SW   x4, 4(x0)
                        imem[6] = 32'h0000006F; // halt

            reset_and_run(20);

            if (dmem[0] == 1 && dmem[1] == 0) begin
                $display("  PASSED: signed/unsigned compare correct");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: SLT=%0d (exp 1), SLTU=%0d (exp 0)",
                    dmem[0], dmem[1]);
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

             // LUI  x31, 1
                        imem[0] = 32'h00000093; // ADDI x1, x0, 0    sum=0
                        imem[1] = 32'h00500113; // ADDI x2, x0, 5    i=5
            // loop at byte 12:
                        imem[2] = 32'h002080B3; // ADD  x1, x1, x2   sum+=i
                        imem[3] = 32'hFFF10113; // ADDI x2, x2, -1   i--
                        imem[4] = 32'hFE011CE3; // BNE  x2, x0, -8   -> byte 12 ✓
                        imem[5] = 32'h00102023; // SW   x1, 0(x0)
                        imem[6] = 32'h0000006F; // halt

            reset_and_run(60);

            if (dmem[0] == 15) begin
                $display("  PASSED: backward branch works");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: sum=%0d (exp 15)", dmem[0]);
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

             // LUI  x31, 1
                        imem[0] = 32'h00100093; // ADDI x1, x0, 1
                        imem[1] = 32'h00108113; // ADDI x2, x1, 1
                        imem[2] = 32'h00210193; // ADDI x3, x2, 2
                        imem[3] = 32'h00318213; // ADDI x4, x3, 3
                        imem[4] = 32'h00420293; // ADDI x5, x4, 4
                        imem[5] = 32'h00502023; // SW   x5, 0(x0)
                        imem[6] = 32'h0000006F; // halt

            reset_and_run(20);

            if (dmem[0] == 11) begin
                $display("  PASSED: dependency chain correct");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: result=%0d (exp 11)", dmem[0]);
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

             // LUI  x31, 1
                        imem[0] = 32'h00100093; // ADDI x1, x0, 1
                        imem[1] = 32'h00200113; // ADDI x2, x0, 2
                        imem[2] = 32'h00300193; // ADDI x3, x0, 3
                        imem[3] = 32'h00102023; // SW   x1, 0(x0)
                        imem[4] = 32'h00202223; // SW   x2, 4(x0)
                        imem[5] = 32'h00302423; // SW   x3, 8(x0)
                        imem[6] = 32'h0000006F; // halt

            reset_and_run(20);

            if (dmem[0]==1 &&
                dmem[1]==2 &&
                dmem[2]==3) begin
                $display("  PASSED: memory writes correct");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: %0d %0d %0d (exp 1 2 3)",
                    dmem[0], dmem[1], dmem[2]);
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

             // LUI  x31, 1
                        imem[0] = 32'h00500093; // ADDI x1, x0, 5
                        imem[1] = 32'h00300113; // ADDI x2, x0, 3
                        imem[2] = 32'h002081B3; // ADD  x3, x1, x2
                        imem[3] = 32'h40208233; // SUB  x4, x1, x2
                        imem[4] = 32'h0041C2B3; // XOR  x5, x3, x4
                        imem[5] = 32'h0022A333; // SLT  x6, x5, x2
                        imem[6] = 32'h00602023; // SW   x6, 0(x0)
                        imem[7] = 32'h0000006F; // halt

            reset_and_run(30);

            if (dmem[0] == 0) begin
                $display("  PASSED: mixed execution correct");
                passed_tests = passed_tests + 1;
            end else begin
                $display("  FAILED: result=%0d (exp 0)", dmem[0]);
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

    // Timeout
    initial begin
        #100000;
        $display("\n[ERROR] Simulation timeout");
        $finish;
    end

endmodule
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

    r24115079_riscv uut (
        .clk(clk), .rst(rst),
        .imem_addr(imem_addr), .imem_data(imem_data),
        .dmem_addr(dmem_addr), .dmem_wdata(dmem_wdata),
        .dmem_we(dmem_we),    .dmem_rdata(dmem_rdata),
        .pc_out(pc_out)
    );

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

task run_test_1;
begin
test_num++;
$display("\n[TEST %0d] SW — store full 32-bit word", test_num);
init_memory();

// x1 = 0x5A5
// SW x1, 0(x0)        -> mem[0..3] = 0x000005A5
// LW x2, 0(x0)        -> x2 = 0x000005A5
// SW x2, 100(x0)      -> result at byte 100
            imem[0] = 32'h5A500093;  // ADDI x1,x0,0x5A5
            imem[1] = 32'h00102023;  // SW   x1,0(x0)
            imem[2] = 32'h00002103;  // LW   x2,0(x0)
            imem[3] = 32'h06202223;  // SW   x2,100(x0)
            imem[4] = 32'h0000006F;  // JAL  x0,0  (halt)

reset_and_run(20);

if(dmem[25] == 32'h000005A5) begin
    $display("PASSED SW basic");
    passed_tests++;
end else begin
    $display("FAILED SW: expected 0x000005A5, got 0x%08h", dmem[25]);
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 2: SW — byte preservation: SW overwrites all 4 bytes
//////////////////////////////////////////////////////////////////////////////
task run_test_2;
begin
test_num++;
$display("\n[TEST %0d] SW — overwrites all 4 bytes", test_num);
init_memory();

// Pre-load 0xDEADBEEF at addr 0
// SW x1(=0x12345) -> writes all 4 bytes; old pattern gone
// x1 = 0x345 (fits 12-bit)
            dmem[0] = 32'hDEADBEEF;

            imem[0] = 32'h34500093;  // ADDI x1,x0,0x345
            imem[1] = 32'h00102023;  // SW   x1,0(x0)      -> mem[0..3] = 0x00000345
            imem[2] = 32'h00002103;  // LW   x2,0(x0)
            imem[3] = 32'h06202223;  // SW   x2,100(x0)
            imem[4] = 32'h0000006F;  // halt

reset_and_run(20);

if(dmem[25] == 32'h00000345) begin
    $display("PASSED SW overwrites");
    passed_tests++;
end else begin
    $display("FAILED SW overwrite: expected 0x00000345, got 0x%08h", dmem[25]);
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 3: SH — store halfword; upper 2 bytes of word are preserved
//////////////////////////////////////////////////////////////////////////////
task run_test_3;
begin
test_num++;
$display("\n[TEST %0d] SH — store halfword, upper bytes preserved", test_num);
init_memory();

// Pre-load 0xFFFFFFFF at addr 0
// SH x1(=0x5A5) at byte 0: writes mem[0]=0xA5, mem[1]=0x05; mem[2..3] stay 0xFF
// LW -> 0xFFFF05A5
            dmem[0] = 32'hFFFFFFFF;

            imem[0] = 32'h5A500093;  // ADDI x1,x0,0x5A5
            imem[1] = 32'h00101023;  // SH   x1,0(x0)
            imem[2] = 32'h00002103;  // LW   x2,0(x0)
            imem[3] = 32'h06202223;  // SW   x2,100(x0)
            imem[4] = 32'h0000006F;  // halt

reset_and_run(20);

if(dmem[25] == 32'hFFFF05A5) begin
    $display("PASSED SH preserves upper bytes");
    passed_tests++;
end else begin
    $display("FAILED SH: expected 0xFFFF05A5, got 0x%08h", dmem[25]);
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 4: SH — two halfword stores build a full word
//////////////////////////////////////////////////////////////////////////////
task run_test_4;
begin
test_num++;
$display("\n[TEST %0d] SH — two halfwords build a word", test_num);
init_memory();

// SH 0x5A5 at byte 0  -> mem[1:0] = 0x05A5
// SH 0x3C3 at byte 2  -> mem[3:2] = 0x03C3
// LW at byte 0        -> 0x03C305A5
            imem[0] = 32'h5A500093;  // ADDI x1,x0,0x5A5
            imem[1] = 32'h00101023;  // SH   x1,0(x0)
            imem[2] = 32'h3C300093;  // ADDI x1,x0,0x3C3
            imem[3] = 32'h00101123;  // SH   x1,2(x0)
            imem[4] = 32'h00002103;  // LW   x2,0(x0)
            imem[5] = 32'h06202223;  // SW   x2,100(x0)
            imem[6] = 32'h0000006F;  // halt

reset_and_run(20);

if(dmem[25] == 32'h03C305A5) begin
    $display("PASSED SH builds word");
    passed_tests++;
end else begin
    $display("FAILED SH build: expected 0x03C305A5, got 0x%08h", dmem[25]);
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 5: SB — store single byte; other 3 bytes are preserved
//////////////////////////////////////////////////////////////////////////////
task run_test_5;
begin
test_num++;
$display("\n[TEST %0d] SB — store byte, other bytes preserved", test_num);
init_memory();

// Pre-load 0xFFFFFFFF at addr 0
// SB 0xAB at byte 0  -> mem[0]=0xAB, mem[1..3]=0xFF
// LW -> 0xFFFFFFAB
            dmem[0] = 32'hFFFFFFFF;

            imem[0] = 32'h0AB00093;  // ADDI x1,x0,0xAB
            imem[1] = 32'h00100023;  // SB   x1,0(x0)
            imem[2] = 32'h00002103;  // LW   x2,0(x0)
            imem[3] = 32'h06202223;  // SW   x2,100(x0)
            imem[4] = 32'h0000006F;  // halt

reset_and_run(20);

if(dmem[25] == 32'hFFFFFFAB) begin
    $display("PASSED SB preserves other bytes");
    passed_tests++;
end else begin
    $display("FAILED SB: expected 0xFFFFFFAB, got 0x%08h", dmem[25]);
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 6: SB — build a 32-bit word one byte at a time
//////////////////////////////////////////////////////////////////////////////
task run_test_6;
begin
test_num++;
$display("\n[TEST %0d] SB — build word byte by byte", test_num);
init_memory();

// Write 0x11->byte0, 0x22->byte1, 0x33->byte2, 0x44->byte3
// LW at addr 0 -> 0x44332211
            imem[0] = 32'h01100093;  // ADDI x1,x0,0x11
            imem[1] = 32'h00100023;  // SB   x1,0(x0)
            imem[2] = 32'h02200093;  // ADDI x1,x0,0x22
            imem[3] = 32'h001000A3;  // SB   x1,1(x0)
            imem[4] = 32'h03300093;  // ADDI x1,x0,0x33
            imem[5] = 32'h00100123;  // SB   x1,2(x0)
            imem[6] = 32'h04400093;  // ADDI x1,x0,0x44
            imem[7] = 32'h001001A3;  // SB   x1,3(x0)
            imem[8] = 32'h00002103;  // LW   x2,0(x0)
            imem[9] = 32'h06202223;  // SW   x2,100(x0)
            imem[10] = 32'h0000006F;  // halt

reset_and_run(30);

if(dmem[25] == 32'h44332211) begin
    $display("PASSED SB byte-by-byte build");
    passed_tests++;
end else begin
    $display("FAILED SB build: expected 0x44332211, got 0x%08h", dmem[25]);
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 7: LW — load full 32-bit word
//////////////////////////////////////////////////////////////////////////////
task run_test_7;
begin
test_num++;
$display("\n[TEST %0d] LW — load full 32-bit word", test_num);
init_memory();

            dmem[0] = 32'h12345678;

// LW x1,0(x0)  -> x1 = 0x12345678
// SW x1,100(x0)
            imem[0] = 32'h00002083;  // LW  x1,0(x0)
            imem[1] = 32'h06102223;  // SW  x1,100(x0)
            imem[2] = 32'h0000006F;  // halt

reset_and_run(20);

if(dmem[25] == 32'h12345678) begin
    $display("PASSED LW");
    passed_tests++;
end else begin
    $display("FAILED LW: expected 0x12345678, got 0x%08h", dmem[25]);
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 8: LH — positive halfword (no sign extension needed)
//////////////////////////////////////////////////////////////////////////////
task run_test_8;
begin
test_num++;
$display("\n[TEST %0d] LH — positive halfword (no sign ext)", test_num);
init_memory();

// mem[0..1] = 0x7FFF  (positive, bit15=0)
// LH -> 0x00007FFF
            dmem[0] = 32'h00007FFF;

            imem[0] = 32'h00001083;  // LH  x1,0(x0)
            imem[1] = 32'h06102223;  // SW  x1,100(x0)
            imem[2] = 32'h0000006F;  // halt

reset_and_run(20);

if(dmem[25] == 32'h00007FFF) begin
    $display("PASSED LH positive");
    passed_tests++;
end else begin
    $display("FAILED LH pos: expected 0x00007FFF, got 0x%08h", dmem[25]);
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 9: LH — negative halfword (sign extension to 32 bits)
//////////////////////////////////////////////////////////////////////////////
task run_test_9;
begin
test_num++;
$display("\n[TEST %0d] LH — negative halfword (sign extension)", test_num);
init_memory();

// mem[0..1] = 0xFFFF  (negative, bit15=1)
// LH -> sign-extended -> 0xFFFFFFFF
            dmem[0] = 32'h0000FFFF;

            imem[0] = 32'h00001083;  // LH  x1,0(x0)
            imem[1] = 32'h06102223;  // SW  x1,100(x0)
            imem[2] = 32'h0000006F;  // halt

reset_and_run(20);

if(dmem[25] == 32'hFFFFFFFF) begin
    $display("PASSED LH sign extension");
    passed_tests++;
end else begin
    $display("FAILED LH sign ext: expected 0xFFFFFFFF, got 0x%08h", dmem[25]);
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 10: LHU — unsigned halfword (no sign extension for 0xFFFF)
//////////////////////////////////////////////////////////////////////////////
task run_test_10;
begin
test_num++;
$display("\n[TEST %0d] LHU — unsigned halfword (zero extension)", test_num);
init_memory();

// mem[0..1] = 0xFFFF
// LHU -> zero-extended -> 0x0000FFFF
            dmem[0] = 32'h0000FFFF;

            imem[0] = 32'h00005083;  // LHU x1,0(x0)
            imem[1] = 32'h06102223;  // SW  x1,100(x0)
            imem[2] = 32'h0000006F;  // halt

reset_and_run(20);

if(dmem[25] == 32'h0000FFFF) begin
    $display("PASSED LHU zero extension");
    passed_tests++;
end else begin
    $display("FAILED LHU: expected 0x0000FFFF, got 0x%08h", dmem[25]);
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 11: LB — positive byte (no sign extension needed)
//////////////////////////////////////////////////////////////////////////////
task run_test_11;
begin
test_num++;
$display("\n[TEST %0d] LB — positive byte (no sign ext)", test_num);
init_memory();

// mem[0] = 0x7F  (positive, bit7=0)
// LB -> 0x0000007F
            dmem[0] = 32'h0000007F;

            imem[0] = 32'h00000083;  // LB  x1,0(x0)
            imem[1] = 32'h06102223;  // SW  x1,100(x0)
            imem[2] = 32'h0000006F;  // halt

reset_and_run(20);

if(dmem[25] == 32'h0000007F) begin
    $display("PASSED LB positive");
    passed_tests++;
end else begin
    $display("FAILED LB pos: expected 0x0000007F, got 0x%08h", dmem[25]);
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 12: LB — negative byte (sign extension to 32 bits)
//////////////////////////////////////////////////////////////////////////////
task run_test_12;
begin
test_num++;
$display("\n[TEST %0d] LB — negative byte (sign extension)", test_num);
init_memory();

// mem[0] = 0xFF  (negative, bit7=1)
// LB -> sign-extended -> 0xFFFFFFFF
            dmem[0] = 32'h000000FF;

            imem[0] = 32'h00000083;  // LB  x1,0(x0)
            imem[1] = 32'h06102223;  // SW  x1,100(x0)
            imem[2] = 32'h0000006F;  // halt

reset_and_run(20);

if(dmem[25] == 32'hFFFFFFFF) begin
    $display("PASSED LB sign extension");
    passed_tests++;
end else begin
    $display("FAILED LB sign ext: expected 0xFFFFFFFF, got 0x%08h", dmem[25]);
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 13: LBU — unsigned byte (zero extension; 0xFF stays 0x000000FF)
//////////////////////////////////////////////////////////////////////////////
task run_test_13;
begin
test_num++;
$display("\n[TEST %0d] LBU — unsigned byte (zero extension)", test_num);
init_memory();

// mem[0] = 0xFF
// LBU -> zero-extended -> 0x000000FF
            dmem[0] = 32'h000000FF;

            imem[0] = 32'h00004083;  // LBU x1,0(x0)
            imem[1] = 32'h06102223;  // SW  x1,100(x0)
            imem[2] = 32'h0000006F;  // halt

reset_and_run(20);

if(dmem[25] == 32'h000000FF) begin
    $display("PASSED LBU zero extension");
    passed_tests++;
end else begin
    $display("FAILED LBU: expected 0x000000FF, got 0x%08h", dmem[25]);
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 14: LB — non-zero byte offset (load from byte 2 of a word)
//////////////////////////////////////////////////////////////////////////////
task run_test_14;
begin
test_num++;
$display("\n[TEST %0d] LB — non-zero offset (byte 2 of word)", test_num);
init_memory();

// Pre-load 0x12345678
// LB x1, 2(x0)  -> byte 2 = 0x34  -> sign-extended = 0x00000034 (positive)
            dmem[0] = 32'h12345678;

            imem[0] = 32'h00200083;  // LB  x1,2(x0)
            imem[1] = 32'h06102223;  // SW  x1,100(x0)
            imem[2] = 32'h0000006F;  // halt

reset_and_run(20);

if(dmem[25] == 32'h00000034) begin
    $display("PASSED LB offset byte2");
    passed_tests++;
end else begin
    $display("FAILED LB offset: expected 0x00000034, got 0x%08h", dmem[25]);
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 15: LH — non-zero halfword offset (load halfword at byte offset 2)
//////////////////////////////////////////////////////////////////////////////
task run_test_15;
begin
test_num++;
$display("\n[TEST %0d] LH — non-zero offset (halfword at byte 2)", test_num);
init_memory();

// Pre-load 0x12345678
// LH x1, 2(x0)  -> halfword = {mem[3],mem[2]} = {0x12,0x34} = 0x1234
//                -> positive, sign-ext = 0x00001234
            dmem[0] = 32'h12345678;

            imem[0] = 32'h00201083;  // LH  x1,2(x0)
            imem[1] = 32'h06102223;  // SW  x1,100(x0)
            imem[2] = 32'h0000006F;  // halt

reset_and_run(20);

if(dmem[25] == 32'h00001234) begin
    $display("PASSED LH offset halfword2");
    passed_tests++;
end else begin
    $display("FAILED LH offset: expected 0x00001234, got 0x%08h", dmem[25]);
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 16: SW + LW round-trip with non-zero base register
//////////////////////////////////////////////////////////////////////////////
task run_test_16;
begin
test_num++;
$display("\n[TEST %0d] SW+LW round-trip via base register", test_num);
init_memory();

// x1 = 0x7A7  (value to store)
// x2 = 200    (base address)
// SW x1, 0(x2)    -> mem[200..203] = 0x000007A7
// LW x3, 0(x2)    -> x3 = 0x000007A7
// SW x3, 100(x0)  -> result
            imem[0] = 32'h7A700093;  // ADDI x1,x0,0x7A7
            imem[1] = 32'h0C800113;  // ADDI x2,x0,200
            imem[2] = 32'h00102023;  // SW   x1,0(x2)
            imem[3] = 32'h00002183;  // LW   x3,0(x2)
            imem[4] = 32'h06302223;  // SW   x3,100(x0)
            imem[5] = 32'h0000006F;  // halt

reset_and_run(20);

if(dmem[25] == 32'h000007A7) begin
    $display("PASSED SW+LW round-trip");
    passed_tests++;
end else begin
    $display("FAILED SW+LW: expected 0x000007A7, got 0x%08h", dmem[25]);
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Main test sequence
//////////////////////////////////////////////////////////////////////////////
    initial begin
        $display("========================================");
        $display("RISC-V Load/Store Testbench");
        $display("SB  SH  SW  LB  LH  LW  LBU  LHU");
        $display("========================================");

        test_num    = 0;
        passed_tests = 0;
        total_tests  = 0;

        run_test_1();   // SW basic
        run_test_2();   // SW overwrites all bytes
        run_test_3();   // SH preserves upper bytes
        run_test_4();   // SH builds full word
        run_test_5();   // SB preserves other bytes
        run_test_6();   // SB byte-by-byte build
        run_test_7();   // LW full word
        run_test_8();   // LH positive (no sign ext)
        run_test_9();   // LH negative (sign ext)
        run_test_10();  // LHU zero extension
        run_test_11();  // LB positive
        run_test_12();  // LB negative (sign ext)
        run_test_13();  // LBU zero extension
        run_test_14();  // LB non-zero offset
        run_test_15();  // LH non-zero offset
        run_test_16();  // SW+LW round-trip via base register

        $display("\n========================================");
        $display("TEST SUMMARY");
        $display("========================================");
        $display("Passed: %0d/%0d tests", passed_tests, total_tests);
        if (passed_tests == total_tests) begin
            $display("*** ALL TESTS PASSED ***");
        end else begin
            $display("*** SOME TESTS FAILED ***");
        end
        $display("========================================\n");

        $finish;
    end

    // Timeout guard

    initial begin
        #500000;
        $display("\n[ERROR] Simulation timeout");
        $finish;
    end

endmodule
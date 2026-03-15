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
$display("\n[TEST %0d] ADD Overflow Edge",test_num);
init_memory();

            imem[0] = 32'h7FF00093;  // ADDI x1,x0,2047 (max 12-bit positive)
            imem[1] = 32'h00100113;  // ADDI x2,x0,1
            imem[2] = 32'h002081B3;  // ADD x3,x1,x2
            imem[3] = 32'h00302023;  // SW x3,0(x0)
            imem[4] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==32'h00000800) begin
    $display("PASSED 2047+1=2048");
    passed_tests++;
end else begin
    $display("FAILED", dmem[0 + 0]," ", uut.RF.regs[0]," ", uut.RF.regs[1]," ", uut.RF.regs[2]," ", uut.RF.regs[3]);
end

total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 2: SUB Negative
//////////////////////////////////////////////////////////////////////////////
task run_test_2;
begin
test_num++;
$display("\n[TEST %0d] SUB Negative",test_num);
init_memory();

            imem[0] = 32'h00200093;  // x1=2
            imem[1] = 32'h00500113;  // x2=5
            imem[2] = 32'h402081B3;  // x3=x1-x2
            imem[3] = 32'h00302023;
            imem[4] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==32'hFFFFFFFD) begin
    $display("PASSED negative result");
    passed_tests++;
end else begin
    $display("FAILED");
end

total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 3: XOR Self
//////////////////////////////////////////////////////////////////////////////
task run_test_3;
begin
test_num++;
$display("\n[TEST %0d] XOR Self",test_num);
init_memory();

            imem[0] = 32'h05500093;
            imem[1] = 32'h0010C133;  // xor x2,x1,x1
            imem[2] = 32'h00202023;
            imem[3] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==0) begin
    $display("PASSED xor self");
    passed_tests++;
end else begin
    $display("FAILED");
end

total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 4: AND with zero
//////////////////////////////////////////////////////////////////////////////
task run_test_4;
begin
test_num++;
$display("\n[TEST %0d] AND with zero",test_num);
init_memory();

            imem[0] = 32'h0FF00093;
            imem[1] = 32'h00000113;
            imem[2] = 32'h0020F1B3;
            imem[3] = 32'h00302023;
            imem[4] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==0) begin
    $display("PASSED and zero");
    passed_tests++;
end else begin
    $display("FAILED");
end

total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 5: OR with zero
//////////////////////////////////////////////////////////////////////////////
task run_test_5;
begin
test_num++;
$display("\n[TEST %0d] OR with zero",test_num);
init_memory();

            imem[0] = 32'h0AA00093;
            imem[1] = 32'h00000113;
            imem[2] = 32'h0020E1B3;
            imem[3] = 32'h00302023;
            imem[4] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==32'hAA) begin
    $display("PASSED or zero");
    passed_tests++;
end else begin
    $display("FAILED");
end

total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 6: Shift Max 31
//////////////////////////////////////////////////////////////////////////////
task run_test_6;
begin
test_num++;
$display("\n[TEST %0d] Shift Max 31",test_num);
init_memory();

            imem[0] = 32'h00100093;
            imem[1] = 32'h01F00113;
            imem[2] = 32'h002091B3;
            imem[3] = 32'h00302023;
            imem[4] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==32'h80000000) begin
    $display("PASSED shift");
    passed_tests++;
end else begin
    $display("FAILED");
end

total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 7: SRL Large Value
//////////////////////////////////////////////////////////////////////////////
task run_test_7;
begin
test_num++;
$display("\n[TEST %0d] SRL Large Value",test_num);
init_memory();

            imem[0] = 32'h80000093;  // ADDI x1,x0,0x80000000
            imem[1] = 32'h00100113;  // ADDI x2,x0,1
            imem[2] = 32'h0020D1B3;  // SRL x3,x1,x2
            imem[3] = 32'h00302023;
            imem[4] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==32'h7FFFFC00) begin
    $display("PASSED SRL");
    passed_tests++;
end else begin
    $display("FAILED", dmem[0 + 0]);
end

total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 8: SRA Sign Extension
//////////////////////////////////////////////////////////////////////////////
task run_test_8;
begin
test_num++;
$display("\n[TEST %0d] SRA Sign Extension",test_num);
init_memory();

            imem[0] = 32'hFFF00093;  // ADDI x1,x0,-1
            imem[1] = 32'h00100113;
            imem[2] = 32'h4020D1B3;  // SRA
            imem[3] = 32'h00302023;
            imem[4] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==32'hFFFFFFFF) begin
    $display("PASSED SRA sign extend");
    passed_tests++;
end else begin
    $display("FAILED");
end

total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 9: SLT Signed Edge
//////////////////////////////////////////////////////////////////////////////
task run_test_9;
begin
test_num++;
$display("\n[TEST %0d] SLT Signed Edge",test_num);
init_memory();

            imem[0] = 32'hFFF00093;  // -1
            imem[1] = 32'h00100113;  // 1
            imem[2] = 32'h0020A1B3;  // SLT
            imem[3] = 32'h00302023;
            imem[4] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==1) begin
    $display("PASSED SLT");
    passed_tests++;
end else begin
    $display("FAILED");
end

total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 10: SLTU Unsigned
//////////////////////////////////////////////////////////////////////////////
task run_test_10;
begin
test_num++;
$display("\n[TEST %0d] SLTU Unsigned",test_num);
init_memory();

            imem[0] = 32'hFFF00093;
            imem[1] = 32'h00100113;
            imem[2] = 32'h0020B1B3;
            imem[3] = 32'h00302023;
            imem[4] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==0) begin
    $display("PASSED SLTU");
    passed_tests++;
end else begin
    $display("FAILED");
end

total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 11: ADDI Negative
//////////////////////////////////////////////////////////////////////////////
task run_test_11;
begin
test_num++;
$display("\n[TEST %0d] ADDI Negative",test_num);
init_memory();

            imem[0] = 32'hFFF00093;
            imem[1] = 32'h00102023;
            imem[2] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==32'hFFFFFFFF) begin
    $display("PASSED ADDI negative");
    passed_tests++;
end else begin
    $display("FAILED");
end

total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 12: ANDI Mask
//////////////////////////////////////////////////////////////////////////////
task run_test_12;
begin
test_num++;
$display("\n[TEST %0d] ANDI Mask",test_num);
init_memory();

            imem[0] = 32'h0FF00093;
            imem[1] = 32'h0F00F113;
            imem[2] = 32'h00202023;
            imem[3] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==240) begin
    $display("PASSED ANDI");
    passed_tests++;
end else begin
    $display("FAILED");
end

total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 13: ORI Mask
//////////////////////////////////////////////////////////////////////////////
task run_test_13;
begin
test_num++;
$display("\n[TEST %0d] ORI Mask",test_num);
init_memory();

            imem[0] = 32'h00000093;  // ADDI x1,x0,0
            imem[1] = 32'hFFF0E113;  // ORI x2,x1,-1
            imem[2] = 32'h00202023;  // SW x2,0(x0)
            imem[3] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==32'hFFFFFFFF) begin
    $display("PASSED ORI");
    passed_tests++;
end else begin
    $display("FAILED");
end

total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 14: LW Edge
//////////////////////////////////////////////////////////////////////////////
task run_test_14;
begin
test_num++;
$display("\n[TEST %0d] LW Edge",test_num);
init_memory();

            // Preload dmem[0] = 0x12345678
            dmem[0] = 32'h12345678;

            imem[0] = 32'h00002083;  // LW x1,0(x0)
            imem[1] = 32'h00102023;  // SW x1,0(x0)
            imem[2] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==32'h12345678) begin
    $display("PASSED LW");
    passed_tests++;
end else begin
    $display("FAILED");
end

total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 15: SW Overwrite
//////////////////////////////////////////////////////////////////////////////
task run_test_15;
begin
test_num++;
$display("\n[TEST %0d] SW Overwrite",test_num);
init_memory();

            imem[0] = 32'h00500093;  // ADDI x1,x0,5
            imem[1] = 32'h00102023;  // SW x1,0(x0)
            imem[2] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==5) begin
    $display("PASSED SW");
    passed_tests++;
end else begin
    $display("FAILED");
end

total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 16: BEQ Not Taken
//////////////////////////////////////////////////////////////////////////////
task run_test_16;
begin
test_num++;
$display("\n[TEST %0d] BEQ Not Taken",test_num);
init_memory();

            imem[0] = 32'h00100093;  // x1=1
            imem[1] = 32'h00200113;  // x2=2
            imem[2] = 32'h00208463;  // BEQ x1,x2,8
            imem[3] = 32'h02A00193;  // ADDI x3,x0,42
            imem[4] = 32'h00302023;  // SW x3,0
            imem[5] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==42) begin
    $display("PASSED BEQ not taken");
    passed_tests++;
end else begin
    $display("FAILED");
end

total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 17: BLTU
//////////////////////////////////////////////////////////////////////////////
task run_test_17;
begin
test_num++;
$display("\n[TEST %0d] BLTU",test_num);
init_memory();

            imem[0] = 32'h00100093;  // x1=1
            imem[1] = 32'h00200113;  // x2=2
            imem[2] = 32'h0020E463;  // BLTU x1,x2,8
            imem[3] = 32'h02A00193;  // ADDI x3,x0,42
            imem[4] = 32'h00302023;  // SW x3
            imem[5] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==42) begin
    $display("PASSED BLTU");
    passed_tests++;
end else begin
    $display("FAILED");
end

total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 18: JAL Jump
//////////////////////////////////////////////////////////////////////////////
task run_test_18;
begin
test_num++;
$display("\n[TEST %0d] JAL Jump",test_num);
init_memory();

            imem[0] = 32'h008000EF;  // JAL x1,+8
            imem[1] = 32'h06300113;  // skipped
            imem[2] = 32'h02A00193;  // ADDI x3,42
            imem[3] = 32'h00302023;  // SW x3
            imem[4] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==42) begin
    $display("PASSED JAL");
    passed_tests++;
end else begin
    $display("FAILED");
end

total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 19: JALR Jump
//////////////////////////////////////////////////////////////////////////////
task run_test_19;
begin
test_num++;
$display("\n[TEST %0d] JALR Jump",test_num);
init_memory();

            imem[0] = 32'h00C00093;  // ADDI x1,12
            imem[1] = 32'h000080E7;  // JALR x1
            imem[2] = 32'h06300113;  // skipped
            imem[3] = 32'h02A00193;  // ADDI x3,42
            imem[4] = 32'h00302023;  // SW x3
            imem[5] = 32'h0000006F;

reset_and_run(30);

if(dmem[0 + 0]==42) begin
    $display("PASSED JALR");
    passed_tests++;
end else begin
    $display("FAILED");
end

total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 20: LUI + AUIPC
//////////////////////////////////////////////////////////////////////////////
task run_test_20;
begin
test_num++;
$display("\n[TEST %0d] LUI + AUIPC",test_num);
init_memory();

            imem[0] = 32'h123450B7;  // LUI x1,0x12345
            imem[1] = 32'h00000013;  // NOP (pad so AUIPC is at PC=8)
            imem[2] = 32'h00001117;  // AUIPC x2,1   PC=8 -> x2=8+0x1000=0x1008
            imem[3] = 32'h00202023;  // SW x2,0(x0)  -> dmem[0]=0x1008
            imem[4] = 32'h0000006F;  // halt

reset_and_run(20);

if(dmem[0 + 0]==32'h00001008) begin
    $display("PASSED LUI/AUIPC");
    passed_tests++;
end else begin
    $display("FAILED",dmem[0 + 0]," ",uut.RF.regs[1]," ", uut.RF.regs[2]);
end

total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 21: LUI Instruction Test
//////////////////////////////////////////////////////////////////////////////
task run_test_21;
begin
test_num++;
$display("\n[TEST %0d] LUI Instruction Test", test_num);

init_memory();

            imem[0] = 32'h123450B7;  // LUI x1,0x12345  -> x1 = 0x12345000
            imem[1] = 32'h00102023;  // SW x1,0(x0)     -> MEM[0] = x1
            imem[2] = 32'h0000006F;  // JAL x0,0 (halt)

reset_and_run(20);

if(dmem[0 + 0] == 32'h12345000) begin
    $display("PASSED LUI");
    passed_tests++;
end else begin
    $display("FAILED LUI: Expected 0x12345000 Got %h", dmem[0 + 0], " ", uut.RF.regs[1]);
end

total_tests++;

end
endtask

    // Main test sequence
    initial begin
        $display("========================================");
        $display("RISC-V Processor Testbench");
        $display("========================================");
        
        test_num = 0;
        passed_tests = 0;
        total_tests = 0;
        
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
        run_test_21();
                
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
    
    // Timeout

    initial begin
        #500000;
        $display("\n[ERROR] Simulation timeout");
        $finish;
    end

endmodule
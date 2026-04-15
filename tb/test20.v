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
    wire [31:0] reg_write_data;

    reg [31:0] imem [0:1023];
    reg [31:0] dmem [0:1023];

    integer test_num;
    integer passed_tests;
    integer total_tests;
    integer passed;
    integer total;
    integer i;

    riscv_processor uut (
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
$display("\n[TEST %0d] ADD Overflow Edge", test_num);
init_memory();

            imem[0] = 32'hFFF00093;  // ADDI x1,x0,-1
            imem[1] = 32'h00100113;  // ADDI x2,x0,1
            imem[2] = 32'h002081B3;  // ADD x3,x1,x2
            imem[3] = 32'h00302023;  // SW x3,0(x0)
            imem[4] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==0) begin
    $display("PASSED overflow wrap");
    passed_tests++;
end else begin
    $display("FAILED result=%h",dmem[0 + 0]);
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

            imem[0] = 32'h00300093;
            imem[1] = 32'h00500113;
            imem[2] = 32'h402081B3;
            imem[3] = 32'h00302023;
            imem[4] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==32'hFFFFFFFE) begin
    $display("PASSED negative result");
    passed_tests++;
end else begin
    $display("FAILED %h",dmem[0 + 0]);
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

            imem[0] = 32'h00A00093;
            imem[1] = 32'h0010C1B3;
            imem[2] = 32'h00302023;
            imem[3] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==0) begin
    $display("PASSED xor self");
    passed_tests++;
end else begin
    $display("FAILED %d",dmem[0 + 0]);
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
// Test 5: LUI
//////////////////////////////////////////////////////////////////////////////
task run_test_5;
begin
test_num++;
$display("\n[TEST %0d] LUI upper immediate",test_num);
init_memory();

            imem[0] = 32'h123450B7;
            imem[1] = 32'h00102023;
            imem[2] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==32'h12345000) begin
    $display("PASSED LUI");
    passed_tests++;
end else begin
    $display("FAILED %h",dmem[0 + 0]);
end

total_tests++;

end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 6: AUIPC
//////////////////////////////////////////////////////////////////////////////
task run_test_6;
begin
test_num++;
$display("\n[TEST %0d] AUIPC PC relative",test_num);
init_memory();

            imem[0] = 32'h00000013;  // NOP (pad so AUIPC lands at PC=4)
            imem[1] = 32'h00001117;  // AUIPC x2,1  PC=4 -> x2=4+0x1000=0x1004
            imem[2] = 32'h00202023;  // SW x2,0(x0)
            imem[3] = 32'h0000006F;  // halt

reset_and_run(20);

if(dmem[0 + 0]==32'h00001004) begin
    $display("PASSED AUIPC");
    passed_tests++;
end else begin
    $display("FAILED %h",dmem[0 + 0]);
end

total_tests++;

end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 7: BEQ
//////////////////////////////////////////////////////////////////////////////
task run_test_7;
begin
test_num++;
$display("\n[TEST %0d] BEQ taken",test_num);
init_memory();

            imem[0] = 32'h00500093;
            imem[1] = 32'h00500113;
            imem[2] = 32'h00208463;
            imem[3] = 32'h06300213;
            imem[4] = 32'h02A00293;
            imem[5] = 32'h00502023;
            imem[6] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==42) begin
    $display("PASSED BEQ");
    passed_tests++;
end else begin
    $display("FAILED");
end

total_tests++;

end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 8: BNE
//////////////////////////////////////////////////////////////////////////////
task run_test_8;
begin
test_num++;
$display("\n[TEST %0d] BNE taken",test_num);
init_memory();

            imem[0] = 32'h00500093;
            imem[1] = 32'h00300113;
            imem[2] = 32'h00209463;
            imem[3] = 32'h04D00293;
            imem[4] = 32'h00502023;
            imem[5] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]!=77) begin
    $display("PASSED BNE");
    passed_tests++;
end else begin
    $display("FAILED");
end

total_tests++;

end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 9: Shift Edge
//////////////////////////////////////////////////////////////////////////////
task run_test_9;
begin
test_num++;
$display("\n[TEST %0d] Shift edge",test_num);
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
// Test 10: x0 Register Protection
//////////////////////////////////////////////////////////////////////////////
task run_test_10;
begin
test_num++;
$display("\n[TEST %0d] x0 register protection",test_num);
init_memory();

            imem[0] = 32'h00500013;
            imem[1] = 32'h00002023;
            imem[2] = 32'h0000006F;

reset_and_run(20);

if(dmem[0 + 0]==0) begin
    $display("PASSED x0 immutable");
    passed_tests++;
end else begin
    $display("FAILED x0 changed");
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
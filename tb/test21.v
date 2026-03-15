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
$display("\n[TEST %0d] Array Sum",test_num);
init_memory();

            // Array {1,2,3,4,5} at dmem[0..4]
            dmem[0]=32'd1; dmem[1]=32'd2; dmem[2]=32'd3;
            dmem[3]=32'd4; dmem[4]=32'd5;

            imem[0] = 32'h00000F93;  // ADDI x31,x0,0
            imem[1] = 32'h00000093;  // ADDI x1,x0,0      sum=0
            imem[2] = 32'h000F8113;  // ADDI x2,x31,0     x2=0x1000 (array base)
            imem[3] = 32'h014F8193;  // ADDI x3,x31,20    x3=0x1014 (array end)
// loop at byte 16:
            imem[4] = 32'h00012203;  // LW   x4,0(x2)
            imem[5] = 32'h004080B3;  // ADD  x1,x1,x4
            imem[6] = 32'h00410113;  // ADDI x2,x2,4
            imem[7] = 32'hFE314AE3;  // BLT  x2,x3,-12    -> byte 16
            imem[8] = 32'h02102023;  // SW   x1,32(x31)   result at 0x1020
            imem[9] = 32'h0000006F;  // halt

reset_and_run(80);

if(dmem[8]==15) begin
    $display("PASSED sum");
    passed_tests++;
end else begin
    $display("FAILED sum=%d",dmem[8]);
end
total_tests++;

end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 2: Fibonacci (6th number)
//////////////////////////////////////////////////////////////////////////////
task run_test_2;
begin
test_num++;
$display("\n[TEST %0d] Fibonacci",test_num);
init_memory();

            imem[0] = 32'h00100093;  // addi x1,x0,1
            imem[1] = 32'h00100113;  // addi x2,x0,1
            imem[2] = 32'h00400193;  // addi x3,x0,4

            imem[3] = 32'h00208233;  // add x4,x1,x2
            imem[4] = 32'h00010093;  // addi x1,x2,0
            imem[5] = 32'h00020113;  // addi x2,x4,0
            imem[6] = 32'hFFF18193;  // addi x3,x3,-1
            imem[7] = 32'hFE0198E3;  // bne x3,x0,-16

            imem[8] = 32'h00202023;  // sw x2,0(x0)
            imem[9] = 32'h0000006F;  // jal x0,0            // halt

reset_and_run(100);

if(dmem[0 + 0]==8) begin
    $display("PASSED fibonacci");
    passed_tests++;
end else begin
    $display("FAILED fib=%d",dmem[0 + 0]);
end
total_tests++;

end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 3: Find Maximum in array
//////////////////////////////////////////////////////////////////////////////
task run_test_3;
begin
test_num++;
$display("\n[TEST %0d] Max of array",test_num);
init_memory();


            // Array {3,7,2,9,5} at dmem[0..4]
            dmem[0]=32'd3; dmem[1]=32'd7; dmem[2]=32'd2;
            dmem[3]=32'd9; dmem[4]=32'd5;

            imem[0] = 32'h00000F93;  // ADDI x31,x0,0
            imem[1] = 32'h00000093;  // ADDI x1,x0,0      max=0
            imem[2] = 32'h00000113;  // ADDI x2,x0,0      index=0
            imem[3] = 32'h00500193;  // ADDI x3,x0,5      count=5
// loop at byte 16:
            imem[4] = 32'h00211213;  // SLLI x4,x2,2      x4=index*4
            imem[5] = 32'h01F20233;  // ADD  x4,x4,x31    x4=0x1000+index*4
            imem[6] = 32'h00022283;  // LW   x5,0(x4)     x5=arr[index]
            imem[7] = 32'h00110113;  // ADDI x2,x2,1      index++
            imem[8] = 32'h0050C863;  // BLT  x1,x5,+16    if max<x5 goto newmin
            imem[9] = 32'hFE3146E3;  // BLT  x2,x3,-20    if idx<5 goto loop
            imem[10] = 32'h00102023;  // SW   x1,0(x31)    result at 0x1000
            imem[11] = 32'h00C0006F;  // JAL  x0,+12       -> halt at 56
// newmin at byte 48:
            imem[12] = 32'h000280B3;  // ADD  x1,x5,x0     max=x5
            imem[13] = 32'hFDDFF06F;  // JAL  x0,-36       -> loop at 16
            imem[14] = 32'h0000006F;  // halt
reset_and_run(100);

if(dmem[0 + 0]==9) begin
    $display("PASSED max");
    passed_tests++;
end else begin
    $display("PC=%0d  INST=%h  x1=%0d x2=%0d x5=%0d",
          uut.pc,
          32'hXXXXXXXX /* use write_instr addresses to debug */,
          uut.RF.regs[1],
          uut.RF.regs[2],
          uut.RF.regs[5]);
end
total_tests++;

end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 4: Reverse array (3 elements)
//////////////////////////////////////////////////////////////////////////////
task run_test_4;
begin
test_num++;
$display("\n[TEST %0d] Reverse array",test_num);
init_memory();

            // Array {1,2,3} at dmem[0..2]
            dmem[0]=32'd1; dmem[1]=32'd2; dmem[2]=32'd3;

            imem[0] = 32'h00002083;  // lw x1,0(x0)
            imem[1] = 32'h00802103;  // lw x2,8(x0)
            imem[2] = 32'h00202023;  // sw x2,0(x0)
            imem[3] = 32'h00102423;  // sw x1,8(x0)
            imem[4] = 32'h0000006F;  // jal x0,0            // halt

reset_and_run(50);

if(dmem[0 + 0]==3 && dmem[0 + 2]==1) begin
    $display("PASSED reverse");
    passed_tests++;
end else begin
    $display("FAILED reverse");
end
total_tests++;

end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 5: Multiply by repeated addition
//////////////////////////////////////////////////////////////////////////////
task run_test_5;
begin
test_num++;
$display("\n[TEST %0d] Multiply using loop",test_num);
init_memory();

            imem[0] = 32'h00400093;  // addi x1,x0,4
            imem[1] = 32'h00300113;  // addi x2,x0,3
            imem[2] = 32'h00000193;  // addi x3,x0,0

            imem[3] = 32'h001181B3;  // add x3,x3,x1
            imem[4] = 32'hFFF10113;  // addi x2,x2,-1
            imem[5] = 32'hFE011CE3;  // bne x2,x0,-8

            imem[6] = 32'h00302023;  // sw x3,0(x0)
            imem[7] = 32'h0000006F;  // jal x0,0            // halt

reset_and_run(80);

if(dmem[0 + 0]==12) begin
    $display("PASSED multiply");
    passed_tests++;
end else begin
    $display("FAILED result=%d",dmem[0 + 0]);
end
total_tests++;

end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 6: Factorial (5!)
//////////////////////////////////////////////////////////////////////////////
task run_test_6;
begin
test_num++;
$display("\n[TEST %0d] Factorial",test_num);
init_memory();

            imem[0] = 32'h00500093;  // addi x1,x0,5
            imem[1] = 32'h00100113;  // addi x2,x0,1
// multiply x2 by x1 using inner loop (x3=temp, x4=inner counter)
            imem[2] = 32'h00000193;  // addi x3,x0,0
            imem[3] = 32'h00008213;  // addi x4,x1,0
            imem[4] = 32'h002181B3;  // add x3,x3,x2
            imem[5] = 32'hFFF20213;  // addi x4,x4,-1
            imem[6] = 32'hFE021CE3;  // bne x4,x0,-8
            imem[7] = 32'h00018113;  // addi x2,x3,0
            imem[8] = 32'hFFF08093;  // addi x1,x1,-1
            imem[9] = 32'hFE0092E3;  // bne x1,x0,-28
            imem[10] = 32'h00202023;  // sw x2,0(x0)
            imem[11] = 32'h0000006F;  // jal x0,0            // halt

reset_and_run(200);

if(dmem[0 + 0]==120) begin
    $display("PASSED factorial");
    passed_tests++;
end else begin
    $display("FAILED fact=%d",dmem[0 + 0]);
end
total_tests++;

end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 7: 2D Matrix Sum
//////////////////////////////////////////////////////////////////////////////
task run_test_7;
begin
test_num++;
$display("\n[TEST %0d] 2D Matrix Sum",test_num);
init_memory();

            // 2x2 matrix {1,2,3,4} at dmem[0..3]
            dmem[0]=32'd1; dmem[1]=32'd2; dmem[2]=32'd3; dmem[3]=32'd4;

            imem[0] = 32'h00000F93;  // ADDI x31,x0,0
            imem[1] = 32'h00000093;  // ADDI x1,x0,0      sum=0
            imem[2] = 32'h000F8113;  // ADDI x2,x31,0     x2=0x1000
            imem[3] = 32'h010F8193;  // ADDI x3,x31,16    x3=0x1010
// loop:
            imem[4] = 32'h00012203;  // lw x4,0(x2)
            imem[5] = 32'h004080B3;  // add x1,x1,x4
            imem[6] = 32'h00410113;  // addi x2,x2,4
            imem[7] = 32'hFE314AE3;  // blt x2,x3,-12
            imem[8] = 32'h02102023;  // SW x1,32(x31)  result at 0x1020
            imem[9] = 32'h0000006F;  // jal x0,0            // halt

reset_and_run(80);

if(dmem[8]==10) begin
    $display("PASSED matrix sum");
    passed_tests++;
end else begin
    $display("FAILED sum=%d",dmem[8]);
end
total_tests++;

end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 8: Prefix sum
//////////////////////////////////////////////////////////////////////////////
task run_test_8;
begin
test_num++;
$display("\n[TEST %0d] Prefix sum",test_num);
init_memory();

            // Set dmem[0]=1, dmem[1]=2
            dmem[0]=32'd1; dmem[1]=32'd2;

            imem[0] = 32'h00000093;  // addi x1,x0,0
            imem[1] = 32'h00002083;  // lw x1,0(x0)
            imem[2] = 32'h00402103;  // lw x2,4(x0)

            imem[3] = 32'h002080B3;  // add x1,x1,x2
            imem[4] = 32'h00102023;  // sw x1,0(x0)
            imem[5] = 32'h0000006F;  // jal x0,0            // halt

reset_and_run(60);

if(dmem[0 + 0]==3) begin
    $display("PASSED prefix sum");
    passed_tests++;
end else begin
    $display("FAILED prefix");
end
total_tests++;

end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 9: Array copy
//////////////////////////////////////////////////////////////////////////////
task run_test_9;
begin
test_num++;
$display("\n[TEST %0d] Array copy",test_num);
init_memory();

            // Set dmem[0]=11, dmem[1]=22
            dmem[0]=32'd11; dmem[1]=32'd22;

// Load both source values first, THEN store, so SW doesn't corrupt values for LW
            imem[0] = 32'h00002083;  // lw x1,0(x0)
            imem[1] = 32'h00402103;  // lw x2,4(x0)
            imem[2] = 32'h00102223;  // sw x1,4(x0)
            imem[3] = 32'h00202423;  // sw x2,8(x0)
            imem[4] = 32'h0000006F;  // jal x0,0            // halt

reset_and_run(50);

if(dmem[0 + 1]==11 && dmem[0 + 2]==22) begin
    $display("PASSED copy");
    passed_tests++;
end else begin
    $display("FAILED copy");
end
total_tests++;

end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 10: Bubble sort (3 numbers)
//////////////////////////////////////////////////////////////////////////////
task run_test_10;
begin
test_num++;
$display("\n[TEST %0d] Bubble Sort",test_num);
init_memory();

            // Set dmem[0]=3, dmem[1]=1, dmem[2]=2 -> sort to {1,2,3}
            dmem[0]=32'd3; dmem[1]=32'd1; dmem[2]=32'd2;

            imem[0] = 32'h00002083;  // lw x1,0(x0)
            imem[1] = 32'h00402103;  // lw x2,4(x0)
            imem[2] = 32'h0020C463;  // blt x1,x2,8

            imem[3] = 32'h00202023;  // sw x2,0(x0)
            imem[4] = 32'h00102223;  // sw x1,4(x0)

            imem[5] = 32'h00402103;  // lw x2,4(x0)
            imem[6] = 32'h00802183;  // lw x3,8(x0)
            imem[7] = 32'h00314663;  // blt x2,x3,12

            imem[8] = 32'h00202423;  // sw x2,8(x0)
            imem[9] = 32'h00302223;  // sw x3,4(x0)

            imem[10] = 32'h0000006F;  // jal x0,0            // halt

reset_and_run(100);

if(dmem[0 + 0]==1 && dmem[0 + 1]==2 && dmem[0 + 2]==3) begin
    $display("PASSED sort");
    passed_tests++;
end else begin
    $display("FAILED sort");
end
total_tests++;

end
endtask

    // Main test sequence
    initial begin
        $display("========================================");
        $display("RISC-V Processor Testbench [FIXED v3]");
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
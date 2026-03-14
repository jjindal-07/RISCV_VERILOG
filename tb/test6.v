//==============================================================================
// Complete RISC-V Single-Cycle Processor Testbench
// Tests: 10 different instruction types and scenarios
//==============================================================================
`timescale 1ns/1ps

module riscv_testbench;

    // -----------------------------------------------------------------------
    // Memory helpers — access mem_chip.mem[] (unified memory_chip instance)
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

    task store_byte;
        input integer addr;
        input [7:0]   value;
        begin
            mem_chip.mem[addr] = value;
        end
    endtask

    // Write a 32-bit instruction at a byte address into the memory chip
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

    // -----------------------------------------------------------------------
    // CPU — exact 10-port assignment interface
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
    // Memory chip — unified RAM (imem Port A, dmem Port B)
    // funct3 tapped from processor internals for SB/SH/SW width selection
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
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // -----------------------------------------------------------------------
    // Infrastructure
    // -----------------------------------------------------------------------
    task init_memory;
        begin
            // Fill program area (0x0000-0x0FFF) with NOPs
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

//////////////////////////////////////////////////////////////////////////////
// Test 1: Sum of array (5 elements)
//////////////////////////////////////////////////////////////////////////////
task run_test_1;
begin
test_num++;
$display("\n[TEST %0d] Array Sum",test_num);
init_memory();


store_word(32'h1000 + 4*0, 1); store_word(32'h1000 + 4*1, 2); store_word(32'h1000 + 4*2, 3); store_word(32'h1000 + 4*3, 4); store_word(32'h1000 + 4*4, 5);

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h00000093); // ADDI x1,x0,0      sum=0
write_instr(  8, 32'h000F8113); // ADDI x2,x31,0     x2=0x1000 (array base)
write_instr( 12, 32'h014F8193); // ADDI x3,x31,20    x3=0x1014 (array end)
// loop at byte 16:
write_instr( 16, 32'h00012203); // LW   x4,0(x2)
write_instr( 20, 32'h004080B3); // ADD  x1,x1,x4
write_instr( 24, 32'h00410113); // ADDI x2,x2,4
write_instr( 28, 32'hFE314AE3); // BLT  x2,x3,-12    -> byte 16
write_instr( 32, 32'h021FA023); // SW   x1,32(x31)   result at 0x1020
write_instr( 36, 32'h0000006F); // halt

reset_and_run(80);

if(read_word(32'h1020)==15) begin
    $display("PASSED sum");
    passed_tests++;
end else begin
    $display("FAILED sum=%d",read_word(32'h1020));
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


            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h00100093); // addi x1,x0,1
write_instr(  8, 32'h00100113); // addi x2,x0,1
write_instr( 12, 32'h00400193); // addi x3,x0,4

write_instr( 16, 32'h00208233); // add x4,x1,x2
write_instr( 20, 32'h00010093); // addi x1,x2,0
write_instr( 24, 32'h00020113); // addi x2,x4,0
write_instr( 28, 32'hFFF18193); // addi x3,x3,-1
write_instr( 32, 32'hFE0198E3); // bne x3,x0,-16

write_instr( 36, 32'h002FA023); // sw x2,0(x0)
write_instr( 40, 32'h0000006F); // jal x0,0            // halt

reset_and_run(100);

if(read_word(32'h1000 + 4*0)==8) begin
    $display("PASSED fibonacci");
    passed_tests++;
end else begin
    $display("FAILED fib=%d",read_word(32'h1000 + 4*0));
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

store_word(32'h1000 + 4*0, 3);
store_word(32'h1000 + 4*1, 7); 
store_word(32'h1000 + 4*2, 2); 
store_word(32'h1000 + 4*3, 9); 
store_word(32'h1000 + 4*4, 5);

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h00000093); // ADDI x1,x0,0      max=0
write_instr(  8, 32'h00000113); // ADDI x2,x0,0      index=0
write_instr( 12, 32'h00500193); // ADDI x3,x0,5      count=5
// loop at byte 16:
write_instr( 16, 32'h00211213); // SLLI x4,x2,2      x4=index*4
write_instr( 20, 32'h01F20233); // ADD  x4,x4,x31    x4=0x1000+index*4
write_instr( 24, 32'h00022283); // LW   x5,0(x4)     x5=arr[index]
write_instr( 28, 32'h00110113); // ADDI x2,x2,1      index++
write_instr( 32, 32'h0050C863); // BLT  x1,x5,+16    if max<x5 goto newmin
write_instr( 36, 32'hFE3146E3); // BLT  x2,x3,-20    if idx<5 goto loop
write_instr( 40, 32'h001FA023); // SW   x1,0(x31)    result at 0x1000
write_instr( 44, 32'h00C0006F); // JAL  x0,+12       -> halt at 56
// newmin at byte 48:
write_instr( 48, 32'h000280B3); // ADD  x1,x5,x0     max=x5
write_instr( 52, 32'hFDDFF06F); // JAL  x0,-36       -> loop at 16
write_instr( 56, 32'h0000006F); // halt
reset_and_run(100);

if(read_word(32'h1000 + 4*0)==9) begin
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


store_word(32'h1000 + 4*0, 1); store_word(32'h1000 + 4*1, 2); store_word(32'h1000 + 4*2, 3);

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h000FA083); // lw x1,0(x0)
write_instr(  8, 32'h008FA103); // lw x2,8(x0)
write_instr( 12, 32'h002FA023); // sw x2,0(x0)
write_instr( 16, 32'h001FA423); // sw x1,8(x0)
write_instr( 20, 32'h0000006F); // jal x0,0            // halt

reset_and_run(50);

if(read_word(32'h1000 + 4*0)==3 && read_word(32'h1000 + 4*2)==1) begin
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


            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h00400093); // addi x1,x0,4
write_instr(  8, 32'h00300113); // addi x2,x0,3
write_instr( 12, 32'h00000193); // addi x3,x0,0

write_instr( 16, 32'h001181B3); // add x3,x3,x1
write_instr( 20, 32'hFFF10113); // addi x2,x2,-1
write_instr( 24, 32'hFE011CE3); // bne x2,x0,-8

write_instr( 28, 32'h003FA023); // sw x3,0(x0)
write_instr( 32, 32'h0000006F); // jal x0,0            // halt

reset_and_run(80);

if(read_word(32'h1000 + 4*0)==12) begin
    $display("PASSED multiply");
    passed_tests++;
end else begin
    $display("FAILED result=%d",read_word(32'h1000 + 4*0));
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


            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h00500093); // addi x1,x0,5
write_instr(  8, 32'h00100113); // addi x2,x0,1
// multiply x2 by x1 using inner loop (x3=temp, x4=inner counter)
write_instr( 12, 32'h00000193); // addi x3,x0,0
write_instr( 16, 32'h00008213); // addi x4,x1,0
write_instr( 20, 32'h002181B3); // add x3,x3,x2
write_instr( 24, 32'hFFF20213); // addi x4,x4,-1
write_instr( 28, 32'hFE021CE3); // bne x4,x0,-8
write_instr( 32, 32'h00018113); // addi x2,x3,0
write_instr( 36, 32'hFFF08093); // addi x1,x1,-1
write_instr( 40, 32'hFE0092E3); // bne x1,x0,-28
write_instr( 44, 32'h002FA023); // sw x2,0(x0)
write_instr( 48, 32'h0000006F); // jal x0,0            // halt

reset_and_run(200);

if(read_word(32'h1000 + 4*0)==120) begin
    $display("PASSED factorial");
    passed_tests++;
end else begin
    $display("FAILED fact=%d",read_word(32'h1000 + 4*0));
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


store_word(32'h1000 + 4*0, 1); store_word(32'h1000 + 4*1, 2); store_word(32'h1000 + 4*2, 3); store_word(32'h1000 + 4*3, 4);

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h00000093); // ADDI x1,x0,0      sum=0
write_instr(  8, 32'h000F8113); // ADDI x2,x31,0     x2=0x1000
write_instr( 12, 32'h010F8193); // ADDI x3,x31,16    x3=0x1010
// loop:
write_instr( 16, 32'h00012203); // lw x4,0(x2)
write_instr( 20, 32'h004080B3); // add x1,x1,x4
write_instr( 24, 32'h00410113); // addi x2,x2,4
write_instr( 28, 32'hFE314AE3); // blt x2,x3,-12
write_instr( 32, 32'h021FA023); // SW x1,32(x31)  result at 0x1020
write_instr( 36, 32'h0000006F); // jal x0,0            // halt

reset_and_run(80);

if(read_word(32'h1020)==10) begin
    $display("PASSED matrix sum");
    passed_tests++;
end else begin
    $display("FAILED sum=%d",read_word(32'h1020));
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


store_word(32'h1000 + 4*0, 1); store_word(32'h1000 + 4*1, 2); store_word(32'h1000 + 4*2, 3);

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h00000093); // addi x1,x0,0
write_instr(  8, 32'h000FA083); // lw x1,0(x0)
write_instr( 12, 32'h004FA103); // lw x2,4(x0)

write_instr( 16, 32'h002080B3); // add x1,x1,x2
write_instr( 20, 32'h001FA023); // sw x1,0(x0)
write_instr( 24, 32'h0000006F); // jal x0,0            // halt

reset_and_run(60);

if(read_word(32'h1000 + 4*0)==3) begin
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


store_word(32'h1000 + 4*0, 11); store_word(32'h1000 + 4*1, 22); store_word(32'h1000 + 4*2, 33);

// Load both source values first, THEN store, so SW doesn't corrupt values for LW
            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h000FA083); // lw x1,0(x0)
write_instr(  8, 32'h004FA103); // lw x2,4(x0)
write_instr( 12, 32'h001FA223); // sw x1,4(x0)
write_instr( 16, 32'h002FA423); // sw x2,8(x0)
write_instr( 20, 32'h0000006F); // jal x0,0            // halt

reset_and_run(50);

if(read_word(32'h1000 + 4*1)==11 && read_word(32'h1000 + 4*2)==22) begin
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


store_word(32'h1000 + 4*0, 3); store_word(32'h1000 + 4*1, 1); store_word(32'h1000 + 4*2, 2);

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h000FA083); // lw x1,0(x0)
write_instr(  8, 32'h004FA103); // lw x2,4(x0)
write_instr( 12, 32'h0020C463); // blt x1,x2,8

write_instr( 16, 32'h002FA023); // sw x2,0(x0)
write_instr( 20, 32'h001FA223); // sw x1,4(x0)

write_instr( 24, 32'h004FA103); // lw x2,4(x0)
write_instr( 28, 32'h008FA183); // lw x3,8(x0)
write_instr( 32, 32'h00314663); // blt x2,x3,12

write_instr( 36, 32'h002FA423); // sw x2,8(x0)
write_instr( 40, 32'h003FA223); // sw x3,4(x0)

write_instr( 44, 32'h0000006F); // jal x0,0            // halt

reset_and_run(100);

if(read_word(32'h1000 + 4*0)==1 && read_word(32'h1000 + 4*1)==2 && read_word(32'h1000 + 4*2)==3) begin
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
        #100000;
        $display("\n[ERROR] Simulation timeout");
        $finish;
    end

endmodule
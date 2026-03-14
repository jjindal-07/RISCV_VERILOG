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

//============================================================
// TEST 1 Arithmetic chain
//============================================================
task run_test_1;
begin
test_num=test_num+1;
$display("\n[TEST %0d] Arithmetic Chain",test_num);
init_memory();

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h00A00093); // addi x1,x0,10
write_instr(  8, 32'h01400113); // addi x2,x0,20
write_instr( 12, 32'h002081B3); // add x3,x1,x2
write_instr( 16, 32'h40118233); // sub x4,x3,x1
write_instr( 20, 32'h004FA023); // sw x4,0(x0)
write_instr( 24, 32'h0000006F);

reset_and_run(20);

if(read_word(32'h1000 + 0*4)==20)
begin
$display(" PASSED");
passed_tests=passed_tests+1;
end
else
$display(" FAILED value=%0d exp=20",read_word(32'h1000 + 0*4));

total_tests=total_tests+1;
end
endtask

//============================================================
// TEST 2 Logical patterns
//============================================================
task run_test_2;
begin
test_num=test_num+1;
$display("\n[TEST %0d] Logical Patterns",test_num);
init_memory();

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h0AA00093); // addi x1,x0,170
write_instr(  8, 32'h05500113); // addi x2,x0,85
write_instr( 12, 32'h0020F1B3); // and x3,x1,x2
write_instr( 16, 32'h0020E233); // or x4,x1,x2
write_instr( 20, 32'h0020C2B3); // xor x5,x1,x2
write_instr( 24, 32'h003FA023); // sw x3,0(x0)
write_instr( 28, 32'h004FA223); // sw x4,4(x0)
write_instr( 32, 32'h005FA423); // sw x5,8(x0)
write_instr( 36, 32'h0000006F);

reset_and_run(20);

if(read_word(32'h1000 + 0*4)==0 && read_word(32'h1000 + 1*4)==255 && read_word(32'h1000 + 2*4)==255)
begin
$display(" PASSED");
passed_tests=passed_tests+1;
end
else
$display(" FAILED");

total_tests=total_tests+1;
end
endtask

//============================================================
// TEST 3 Immediate ALU
//============================================================
task run_test_3;
begin
test_num=test_num+1;
$display("\n[TEST %0d] Immediate Operations",test_num);
init_memory();

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h03200093); // addi x1,x0,50
write_instr(  8, 32'h00A08113); // addi x2,x1,10
write_instr( 12, 32'h00F17193); // andi x3,x2,15
write_instr( 16, 32'h00516213); // ori  x4,x2,5
write_instr( 20, 32'h004FA023); // sw x4,0(x0)
write_instr( 24, 32'h003FA223); // sw x3,4(x0)
write_instr( 28, 32'h0000006F);

reset_and_run(20);

if(read_word(32'h1000 + 1*4)==12)
begin
$display(" PASSED");
passed_tests=passed_tests+1;
end
else
$display(" FAILED");

total_tests=total_tests+1;
end
endtask

//============================================================
// TEST 4 Load Store dependency
//============================================================
task run_test_4;
begin
test_num=test_num+1;
$display("\n[TEST %0d] Load Store Dependency",test_num);
init_memory();

store_word(32'h1000 + 0*4, 50);
store_word(32'h1000 + 1*4, 10);

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h000FA083); // lw x1,0(x0)
write_instr(  8, 32'h004FA103); // lw x2,4(x0)
write_instr( 12, 32'h402081B3); // sub x3,x1,x2
write_instr( 16, 32'h003FA423); // sw x3,8(x0)
write_instr( 20, 32'h0000006F);

reset_and_run(20);

if(read_word(32'h1000 + 2*4)==40)
begin
$display(" PASSED");
passed_tests=passed_tests+1;
end
else
$display(" FAILED");

total_tests=total_tests+1;
end
endtask

//============================================================
// TEST 5 Branch Equal
//============================================================
task run_test_5;
begin
test_num=test_num+1;
$display("\n[TEST %0d] BEQ Program",test_num);
init_memory();

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h00500093); // addi x1,x0,5
write_instr(  8, 32'h00500113); // addi x2,x0,5
write_instr( 12, 32'h00208463); // beq x1,x2,8
write_instr( 16, 32'h06300193); // addi x3,x0,99  (skipped if equal)
write_instr( 20, 32'h02A00213); // addi x4,x0,42
write_instr( 24, 32'h004FA023); // sw x4,0(x0)
write_instr( 28, 32'h0000006F);

reset_and_run(20);

if(read_word(32'h1000 + 0*4)==42)
begin
$display(" PASSED");
passed_tests=passed_tests+1;
end
else
$display(" FAILED");

total_tests=total_tests+1;
end
endtask

//============================================================
// TEST 6 BNE
//============================================================
task run_test_6;
begin
test_num=test_num+1;
$display("\n[TEST %0d] BNE",test_num);
init_memory();

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h00500093); // addi x1,x0,5
write_instr(  8, 32'h00300113); // addi x2,x0,3
write_instr( 12, 32'h00209463); // bne x1,x2,8
write_instr( 16, 32'h06300193); // addi x3,x0,99  (skipped if not equal)
write_instr( 20, 32'h04D00213); // addi x4,x0,77
write_instr( 24, 32'h004FA023); // sw x4,0(x0)
write_instr( 28, 32'h0000006F);

reset_and_run(20);

if(read_word(32'h1000 + 0*4)==77)
begin
$display(" PASSED");
passed_tests=passed_tests+1;
end
else
$display(" FAILED");

total_tests=total_tests+1;
end
endtask

//============================================================
// TEST 7 SLT comparison
//============================================================
task run_test_7;
begin
test_num=test_num+1;
$display("\n[TEST %0d] SLT Compare",test_num);
init_memory();

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h00300093); // addi x1,x0,3
write_instr(  8, 32'h00500113); // addi x2,x0,5
write_instr( 12, 32'h0020A1B3); // slt x3,x1,x2
write_instr( 16, 32'h003FA023); // sw x3,0(x0)
write_instr( 20, 32'h0000006F);

reset_and_run(20);

if(read_word(32'h1000 + 0*4)==1)
begin
$display(" PASSED");
passed_tests=passed_tests+1;
end
else
$display(" FAILED");

total_tests=total_tests+1;
end
endtask

//============================================================
// TEST 8 Loop sum 1..4
//============================================================
task run_test_8;
begin
test_num=test_num+1;
$display("\n[TEST %0d] Loop Sum",test_num);
init_memory();

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h00000093); // addi x1,x0,0  (sum)
write_instr(  8, 32'h00100113); // addi x2,x0,1  (i=1)
write_instr( 12, 32'h00500193); // addi x3,x0,5  (limit)
write_instr( 16, 32'h002080B3); // add x1,x1,x2
write_instr( 20, 32'h00110113); // addi x2,x2,1
write_instr( 24, 32'hFE314CE3); // blt x2,x3,-8
write_instr( 28, 32'h001FA023); // sw x1,0(x0)
write_instr( 32, 32'h0000006F);

reset_and_run(60);

if(read_word(32'h1000 + 0*4)==10)
begin
$display(" PASSED");
passed_tests=passed_tests+1;
end
else
$display(" FAILED");

total_tests=total_tests+1;
end
endtask

//============================================================
// TEST 9 Shift chain
//============================================================
task run_test_9;
begin
test_num=test_num+1;
$display("\n[TEST %0d] Shift Operations",test_num);
init_memory();

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h01000093); // addi x1,x0,16
write_instr(  8, 32'h00200113); // addi x2,x0,2
write_instr( 12, 32'h002091B3); // sll x3,x1,x2
write_instr( 16, 32'h0020D233); // srl x4,x1,x2
write_instr( 20, 32'h003FA023); // sw x3,0(x0)
write_instr( 24, 32'h004FA223); // sw x4,4(x0)
write_instr( 28, 32'h0000006F);

reset_and_run(20);

if(read_word(32'h1000 + 0*4)==64 && read_word(32'h1000 + 1*4)==4)
begin
$display(" PASSED");
passed_tests=passed_tests+1;
end
else
$display(" FAILED");

total_tests=total_tests+1;
end
endtask

//============================================================
// TEST 10 Mixed ALU + Memory
//============================================================
task run_test_10;
begin
test_num=test_num+1;
$display("\n[TEST %0d] Mixed Program",test_num);
init_memory();

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h00700093); // addi x1,x0,7
write_instr(  8, 32'h00300113); // addi x2,x0,3
write_instr( 12, 32'h002081B3); // add x3,x1,x2
write_instr( 16, 32'h0020C233); // xor x4,x1,x2
write_instr( 20, 32'h003FA023); // sw x3,0(x0)
write_instr( 24, 32'h0000006F);

reset_and_run(20);

if(read_word(32'h1000 + 0*4)==(10))
begin
$display(" PASSED");
passed_tests=passed_tests+1;
end
else
$display(" FAILED");

total_tests=total_tests+1;
end
endtask

//============================================================
// MAIN
//============================================================
initial begin

$display("========================================");
$display("RISC-V Processor Testbench");
$display("========================================");

test_num=0;
passed_tests=0;
total_tests=0;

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
$display("Passed: %0d/%0d",passed_tests,total_tests);

$finish;
end

initial begin
#100000;
$display("TIMEOUT");
$finish;
end

endmodule
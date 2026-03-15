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
test_num=test_num+1;
$display("\n[TEST %0d] Arithmetic Chain",test_num);
init_memory();

            imem[0] = 32'h00A00093;  // addi x1,x0,10
            imem[1] = 32'h01400113;  // addi x2,x0,20
            imem[2] = 32'h002081B3;  // add x3,x1,x2
            imem[3] = 32'h40118233;  // sub x4,x3,x1
            imem[4] = 32'h00402023;  // sw x4,0(x0)
            imem[5] = 32'h0000006F;

reset_and_run(20);

if(dmem[0]==20)
begin
$display(" PASSED");
passed_tests=passed_tests+1;
end
else
$display(" FAILED value=%0d exp=20",dmem[0]);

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

            imem[0] = 32'h0AA00093;  // addi x1,x0,170
            imem[1] = 32'h05500113;  // addi x2,x0,85
            imem[2] = 32'h0020F1B3;  // and x3,x1,x2
            imem[3] = 32'h0020E233;  // or x4,x1,x2
            imem[4] = 32'h0020C2B3;  // xor x5,x1,x2
            imem[5] = 32'h00302023;  // sw x3,0(x0)
            imem[6] = 32'h00402223;  // sw x4,4(x0)
            imem[7] = 32'h00502423;  // sw x5,8(x0)
            imem[8] = 32'h0000006F;

reset_and_run(20);

if(dmem[0]==0 && dmem[1]==255 && dmem[2]==255)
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

            imem[0] = 32'h03200093;  // addi x1,x0,50
            imem[1] = 32'h00A08113;  // addi x2,x1,10
            imem[2] = 32'h00F17193;  // andi x3,x2,15
            imem[3] = 32'h00516213;  // ori  x4,x2,5
            imem[4] = 32'h00402023;  // sw x4,0(x0)
            imem[5] = 32'h00302223;  // sw x3,4(x0)
            imem[6] = 32'h0000006F;

reset_and_run(20);

if(dmem[1]==12)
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

            // Preload data memory: dmem[0]=50, dmem[1]=10
            dmem[0] = 32'd50;
            dmem[1] = 32'd10;

            imem[0] = 32'h00002083;  // lw x1,0(x0)
            imem[1] = 32'h00402103;  // lw x2,4(x0)
            imem[2] = 32'h402081B3;  // sub x3,x1,x2
            imem[3] = 32'h00302423;  // sw x3,8(x0)
            imem[4] = 32'h0000006F;

reset_and_run(20);

if(dmem[2]==40)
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

            imem[0] = 32'h00500093;  // addi x1,x0,5
            imem[1] = 32'h00500113;  // addi x2,x0,5
            imem[2] = 32'h00208463;  // beq x1,x2,8
            imem[3] = 32'h06300193;  // addi x3,x0,99  (skipped if equal)
            imem[4] = 32'h02A00213;  // addi x4,x0,42
            imem[5] = 32'h00402023;  // sw x4,0(x0)
            imem[6] = 32'h0000006F;

reset_and_run(20);

if(dmem[0]==42)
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

            imem[0] = 32'h00500093;  // addi x1,x0,5
            imem[1] = 32'h00300113;  // addi x2,x0,3
            imem[2] = 32'h00209463;  // bne x1,x2,8
            imem[3] = 32'h06300193;  // addi x3,x0,99  (skipped if not equal)
            imem[4] = 32'h04D00213;  // addi x4,x0,77
            imem[5] = 32'h00402023;  // sw x4,0(x0)
            imem[6] = 32'h0000006F;

reset_and_run(20);

if(dmem[0]==77)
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

            imem[0] = 32'h00300093;  // addi x1,x0,3
            imem[1] = 32'h00500113;  // addi x2,x0,5
            imem[2] = 32'h0020A1B3;  // slt x3,x1,x2
            imem[3] = 32'h00302023;  // sw x3,0(x0)
            imem[4] = 32'h0000006F;

reset_and_run(20);

if(dmem[0]==1)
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

            imem[0] = 32'h00000093;  // addi x1,x0,0  (sum)
            imem[1] = 32'h00100113;  // addi x2,x0,1  (i=1)
            imem[2] = 32'h00500193;  // addi x3,x0,5  (limit)
            imem[3] = 32'h002080B3;  // add x1,x1,x2
            imem[4] = 32'h00110113;  // addi x2,x2,1
            imem[5] = 32'hFE314CE3;  // blt x2,x3,-8
            imem[6] = 32'h00102023;  // sw x1,0(x0)
            imem[7] = 32'h0000006F;

reset_and_run(60);

if(dmem[0]==10)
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

            imem[0] = 32'h01000093;  // addi x1,x0,16
            imem[1] = 32'h00200113;  // addi x2,x0,2
            imem[2] = 32'h002091B3;  // sll x3,x1,x2
            imem[3] = 32'h0020D233;  // srl x4,x1,x2
            imem[4] = 32'h00302023;  // sw x3,0(x0)
            imem[5] = 32'h00402223;  // sw x4,4(x0)
            imem[6] = 32'h0000006F;

reset_and_run(20);

if(dmem[0]==64 && dmem[1]==4)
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

            imem[0] = 32'h00700093;  // addi x1,x0,7
            imem[1] = 32'h00300113;  // addi x2,x0,3
            imem[2] = 32'h002081B3;  // add x3,x1,x2
            imem[3] = 32'h0020C233;  // xor x4,x1,x2
            imem[4] = 32'h00302023;  // sw x3,0(x0)
            imem[5] = 32'h0000006F;

reset_and_run(20);

if(dmem[0]==(10))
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
        #500000;
        $display("\n[ERROR] Simulation timeout");
        $finish;
    end

endmodule
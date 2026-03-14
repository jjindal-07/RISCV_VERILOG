//==============================================================================
// RISC-V Processor Testbench
// Tests: SB, SH, SW, LB, LH, LW (+ LBU, LHU)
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

    // Result convention:
    //   Every test stores its final answer at byte address 100 (0x64),
    //   word-aligned. The check reads read_word(32'h1064).
    //   This keeps byte address 0 free for data setup.

//////////////////////////////////////////////////////////////////////////////
// Test 1: SW — store full 32-bit word and read it back
//////////////////////////////////////////////////////////////////////////////
task run_test_1;
begin
test_num++;
$display("\n[TEST %0d] SW — store full 32-bit word", test_num);
init_memory();

// x1 = 0x5A5
// SW x1, 0(x0)        -> mem[0..3] = 0x000005A5
// LW x2, 0(x0)        -> x2 = 0x000005A5
// SW x2, 100(x0)      -> result at byte 100
            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h5A500093); // ADDI x1,x0,0x5A5
write_instr(  8, 32'h001FA023); // SW   x1,0(x0)
write_instr( 12, 32'h000FA103); // LW   x2,0(x0)
write_instr( 16, 32'h062FA223); // SW   x2,100(x0)
write_instr( 20, 32'h0000006F); // JAL  x0,0  (halt)

reset_and_run(20);

if(read_word(32'h1064) == 32'h000005A5) begin
    $display("PASSED SW basic");
    passed_tests++;
end else begin
    $display("FAILED SW: expected 0x000005A5, got 0x%08h", read_word(32'h1064));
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
store_word(32'h1000, 32'hDEADBEEF);

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h34500093); // ADDI x1,x0,0x345
write_instr(  8, 32'h001FA023); // SW   x1,0(x0)      -> mem[0..3] = 0x00000345
write_instr( 12, 32'h000FA103); // LW   x2,0(x0)
write_instr( 16, 32'h062FA223); // SW   x2,100(x0)
write_instr( 20, 32'h0000006F); // halt

reset_and_run(20);

if(read_word(32'h1064) == 32'h00000345) begin
    $display("PASSED SW overwrites");
    passed_tests++;
end else begin
    $display("FAILED SW overwrite: expected 0x00000345, got 0x%08h", read_word(32'h1064));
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
store_word(32'h1000, 32'hFFFFFFFF);

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h5A500093); // ADDI x1,x0,0x5A5
write_instr(  8, 32'h001F9023); // SH   x1,0(x0)
write_instr( 12, 32'h000FA103); // LW   x2,0(x0)
write_instr( 16, 32'h062FA223); // SW   x2,100(x0)
write_instr( 20, 32'h0000006F); // halt

reset_and_run(20);

if(read_word(32'h1064) == 32'hFFFF05A5) begin
    $display("PASSED SH preserves upper bytes");
    passed_tests++;
end else begin
    $display("FAILED SH: expected 0xFFFF05A5, got 0x%08h", read_word(32'h1064));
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
            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h5A500093); // ADDI x1,x0,0x5A5
write_instr(  8, 32'h001F9023); // SH   x1,0(x0)
write_instr( 12, 32'h3C300093); // ADDI x1,x0,0x3C3
write_instr( 16, 32'h001F9123); // SH   x1,2(x0)
write_instr( 20, 32'h000FA103); // LW   x2,0(x0)
write_instr( 24, 32'h062FA223); // SW   x2,100(x0)
write_instr( 28, 32'h0000006F); // halt

reset_and_run(20);

if(read_word(32'h1064) == 32'h03C305A5) begin
    $display("PASSED SH builds word");
    passed_tests++;
end else begin
    $display("FAILED SH build: expected 0x03C305A5, got 0x%08h", read_word(32'h1064));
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
store_word(32'h1000, 32'hFFFFFFFF);

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h0AB00093); // ADDI x1,x0,0xAB
write_instr(  8, 32'h001F8023); // SB   x1,0(x0)
write_instr( 12, 32'h000FA103); // LW   x2,0(x0)
write_instr( 16, 32'h062FA223); // SW   x2,100(x0)
write_instr( 20, 32'h0000006F); // halt

reset_and_run(20);

if(read_word(32'h1064) == 32'hFFFFFFAB) begin
    $display("PASSED SB preserves other bytes");
    passed_tests++;
end else begin
    $display("FAILED SB: expected 0xFFFFFFAB, got 0x%08h", read_word(32'h1064));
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
            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h01100093); // ADDI x1,x0,0x11
write_instr(  8, 32'h001F8023); // SB   x1,0(x0)
write_instr( 12, 32'h02200093); // ADDI x1,x0,0x22
write_instr( 16, 32'h001F80A3); // SB   x1,1(x0)
write_instr( 20, 32'h03300093); // ADDI x1,x0,0x33
write_instr( 24, 32'h001F8123); // SB   x1,2(x0)
write_instr( 28, 32'h04400093); // ADDI x1,x0,0x44
write_instr( 32, 32'h001F81A3); // SB   x1,3(x0)
write_instr( 36, 32'h000FA103); // LW   x2,0(x0)
write_instr( 40, 32'h062FA223); // SW   x2,100(x0)
write_instr( 44, 32'h0000006F); // halt

reset_and_run(30);

if(read_word(32'h1064) == 32'h44332211) begin
    $display("PASSED SB byte-by-byte build");
    passed_tests++;
end else begin
    $display("FAILED SB build: expected 0x44332211, got 0x%08h", read_word(32'h1064));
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

store_word(32'h1000, 32'h12345678);

// LW x1,0(x0)  -> x1 = 0x12345678
// SW x1,100(x0)
            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h000FA083); // LW  x1,0(x0)
write_instr(  8, 32'h061FA223); // SW  x1,100(x0)
write_instr( 12, 32'h0000006F); // halt

reset_and_run(20);

if(read_word(32'h1064) == 32'h12345678) begin
    $display("PASSED LW");
    passed_tests++;
end else begin
    $display("FAILED LW: expected 0x12345678, got 0x%08h", read_word(32'h1064));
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
store_word(32'h1000, 32'h00007FFF);

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h000F9083); // LH  x1,0(x0)
write_instr(  8, 32'h061FA223); // SW  x1,100(x0)
write_instr( 12, 32'h0000006F); // halt

reset_and_run(20);

if(read_word(32'h1064) == 32'h00007FFF) begin
    $display("PASSED LH positive");
    passed_tests++;
end else begin
    $display("FAILED LH pos: expected 0x00007FFF, got 0x%08h", read_word(32'h1064));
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
store_word(32'h1000, 32'h0000FFFF);

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h000F9083); // LH  x1,0(x0)
write_instr(  8, 32'h061FA223); // SW  x1,100(x0)
write_instr( 12, 32'h0000006F); // halt

reset_and_run(20);

if(read_word(32'h1064) == 32'hFFFFFFFF) begin
    $display("PASSED LH sign extension");
    passed_tests++;
end else begin
    $display("FAILED LH sign ext: expected 0xFFFFFFFF, got 0x%08h", read_word(32'h1064));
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
store_word(32'h1000, 32'h0000FFFF);

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h000FD083); // LHU x1,0(x0)
write_instr(  8, 32'h061FA223); // SW  x1,100(x0)
write_instr( 12, 32'h0000006F); // halt

reset_and_run(20);

if(read_word(32'h1064) == 32'h0000FFFF) begin
    $display("PASSED LHU zero extension");
    passed_tests++;
end else begin
    $display("FAILED LHU: expected 0x0000FFFF, got 0x%08h", read_word(32'h1064));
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
store_word(32'h1000, 32'h0000007F);

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h000F8083); // LB  x1,0(x0)
write_instr(  8, 32'h061FA223); // SW  x1,100(x0)
write_instr( 12, 32'h0000006F); // halt

reset_and_run(20);

if(read_word(32'h1064) == 32'h0000007F) begin
    $display("PASSED LB positive");
    passed_tests++;
end else begin
    $display("FAILED LB pos: expected 0x0000007F, got 0x%08h", read_word(32'h1064));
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
store_word(32'h1000, 32'h000000FF);

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h000F8083); // LB  x1,0(x0)
write_instr(  8, 32'h061FA223); // SW  x1,100(x0)
write_instr( 12, 32'h0000006F); // halt

reset_and_run(20);

if(read_word(32'h1064) == 32'hFFFFFFFF) begin
    $display("PASSED LB sign extension");
    passed_tests++;
end else begin
    $display("FAILED LB sign ext: expected 0xFFFFFFFF, got 0x%08h", read_word(32'h1064));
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
store_word(32'h1000, 32'h000000FF);

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h000FC083); // LBU x1,0(x0)
write_instr(  8, 32'h061FA223); // SW  x1,100(x0)
write_instr( 12, 32'h0000006F); // halt

reset_and_run(20);

if(read_word(32'h1064) == 32'h000000FF) begin
    $display("PASSED LBU zero extension");
    passed_tests++;
end else begin
    $display("FAILED LBU: expected 0x000000FF, got 0x%08h", read_word(32'h1064));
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
store_word(32'h1000, 32'h12345678);

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h002F8083); // LB  x1,2(x0)
write_instr(  8, 32'h061FA223); // SW  x1,100(x0)
write_instr( 12, 32'h0000006F); // halt

reset_and_run(20);

if(read_word(32'h1064) == 32'h00000034) begin
    $display("PASSED LB offset byte2");
    passed_tests++;
end else begin
    $display("FAILED LB offset: expected 0x00000034, got 0x%08h", read_word(32'h1064));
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
store_word(32'h1000, 32'h12345678);

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h002F9083); // LH  x1,2(x0)
write_instr(  8, 32'h061FA223); // SW  x1,100(x0)
write_instr( 12, 32'h0000006F); // halt

reset_and_run(20);

if(read_word(32'h1064) == 32'h00001234) begin
    $display("PASSED LH offset halfword2");
    passed_tests++;
end else begin
    $display("FAILED LH offset: expected 0x00001234, got 0x%08h", read_word(32'h1064));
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
            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h7A700093); // ADDI x1,x0,0x7A7
write_instr(  8, 32'h0C800113); // ADDI x2,x0,200
write_instr( 12, 32'h00112023); // SW   x1,0(x2)
write_instr( 16, 32'h00012183); // LW   x3,0(x2)
write_instr( 20, 32'h063FA223); // SW   x3,100(x0)
write_instr( 24, 32'h0000006F); // halt

reset_and_run(20);

if(read_word(32'h1064) == 32'h000007A7) begin
    $display("PASSED SW+LW round-trip");
    passed_tests++;
end else begin
    $display("FAILED SW+LW: expected 0x000007A7, got 0x%08h", read_word(32'h1064));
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
        #100000;
        $display("\n[ERROR] Simulation timeout");
        $finish;
    end

endmodule
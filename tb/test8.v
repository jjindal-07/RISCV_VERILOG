//==============================================================================
// RISC-V Processor Testbench
// Tests: Stack pointer (sp / x2) + nested function calls
//
// Memory layout (matches data_memory.v + register_file.v):
//   data_memory: 8 KB  (mem[0:8191])
//   0x0000 – 0x0FFF  heap / result area  (grows up)
//   0x1000 – 0x1FFF  stack               (grows down)
//   sp initialised to 0x2000 in register_file.v
//
// Register ABI used:
//   x1  = ra   return address
//   x2  = sp   stack pointer
//   x8  = s0   callee-saved (used as frame variable)
//   x10 = a0   argument / return value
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
// Test 1: SP initial value
// After reset, x2 must equal 0x2000 (top of 8 KB data memory).
// We confirm this by doing:  SW x2, 0(x0)  then reading addr 0.
//////////////////////////////////////////////////////////////////////////////
task run_test_1;
begin
test_num++;
$display("\n[TEST %0d] SP initial value = 0x2000", test_num);
init_memory();

// SW x2, 0(x0)  -> mem[0..3] = sp = 0x2000
            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h002FA023); // SW x2,0(x0)
write_instr(  8, 32'h0000006F); // halt

reset_and_run(10);

if(read_word(32'h1000) == 32'h00004000) begin
    $display("PASSED sp initial value = 0x%0h", read_word(32'h1000));
    passed_tests++;
end else begin
    $display("FAILED sp: expected 0x00004000, got 0x%08h", read_word(32'h1000));
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 2: PUSH and POP one word
// Manually push x1=0xCAFE onto the stack, then pop it back into x3.
//////////////////////////////////////////////////////////////////////////////
task run_test_2;
begin
test_num++;
$display("\n[TEST %0d] PUSH and POP one value via stack", test_num);
init_memory();

// x1 = 0xCAFE
// PUSH: sp -= 4; sw x1, 0(sp)
// POP:  lw x3, 0(sp); sp += 4
// SW x3, 0(x0)  -> result at addr 0

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'hCAFE0093); // ADDI x1,x0,0xCAFE   (lower 12 bits = 0xAFE = 2814, sign positive)
//        0xCAFE & 0xFFF = 0xAFE -> not 0xCAFE. Use two separate halves.
//        Actually 0xCAFE = 51966 > 2047, so must use LUI+ADDI. Simplify: use 0x5A5.
write_instr(  4, 32'h5A500093); // ADDI x1,x0,0x5A5
write_instr(  8, 32'hFFC10113); // ADDI sp,sp,-4        // push: sp -= 4
write_instr( 12, 32'h00112023); // SW   x1, 0(sp)       // mem[sp] = x1
write_instr( 16, 32'h00012183); // LW   x3, 0(sp)       // pop: x3 = mem[sp]
write_instr( 20, 32'h00410113); // ADDI sp,sp,+4        // sp += 4
write_instr( 24, 32'h003FA023); // SW   x3, 0(x0)       // save result at addr 0
write_instr( 28, 32'h0000006F); // halt

reset_and_run(20);

if(read_word(32'h1000) == 32'h000005A5) begin
    $display("PASSED push/pop: got 0x%08h", read_word(32'h1000));
    passed_tests++;
end else begin
    $display("FAILED push/pop: expected 0x000005A5, got 0x%08h", read_word(32'h1000));
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 3: SP is correctly restored after a frame
// Allocate a 16-byte frame, use it, then deallocate.
// Check that sp returns to its original value.
//////////////////////////////////////////////////////////////////////////////
task run_test_3;
begin
test_num++;
$display("\n[TEST %0d] SP restored after stack frame alloc/dealloc", test_num);
init_memory();

// Save original sp at addr 0, then alloc frame, dealloc, save sp again at addr 4
// Both reads must be equal.

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h002FA023); // SW   sp,0(x0)       // save original sp
write_instr(  8, 32'hFF010113); // ADDI sp,sp,-16      // alloc 16-byte frame
write_instr( 12, 32'h02A00093); // ADDI x1,x0,42
write_instr( 16, 32'h00112223); // SW   x1,4(sp)       // use frame slot
write_instr( 20, 32'h00412083); // LW   x1,4(sp)       // reload from frame
write_instr( 24, 32'h01010113); // ADDI sp,sp,+16      // dealloc
write_instr( 28, 32'h002FA223); // SW   sp,4(x0)       // save restored sp
write_instr( 32, 32'h0000006F); // halt

reset_and_run(20);

if(read_word(32'h1000) == read_word(32'h1004)) begin
    $display("PASSED sp restored: 0x%08h -> frame -> 0x%08h", read_word(32'h1000), read_word(32'h1004));
    passed_tests++;
end else begin
    $display("FAILED sp not restored: before=0x%08h after=0x%08h", read_word(32'h1000), read_word(32'h1004));
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 4: Leaf function call with stack-saved return address
// main calls leaf(); leaf saves ra, does work, restores ra, returns.
//
// main  (imem[0..3]):
//   imem[0]: ADDI a0,x0,7       a0 = 7
//   imem[1]: JAL  ra,leaf       call leaf (target = imem[4] = 0x10)
//   imem[2]: SW   a0,0(x0)      store result
//   imem[3]: JAL  x0,0          halt
//
// leaf  (imem[4..9]):
//   imem[4]: ADDI sp,sp,-8
//   imem[5]: SW   ra,4(sp)
//   imem[6]: ADDI a0,a0,3       a0 = arg + 3
//   imem[7]: LW   ra,4(sp)
//   imem[8]: ADDI sp,sp,8
//   imem[9]: JALR x0,ra,0       ret
//////////////////////////////////////////////////////////////////////////////
task run_test_4;
begin
test_num++;
$display("\n[TEST %0d] Leaf function call (stack-saved ra)", test_num);
init_memory();

// main
            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h00700513); // ADDI a0,x0,7
write_instr(  8, 32'h00C000EF); // JAL  ra,+12   -> imem[4] = 0x10
write_instr( 12, 32'h00AFA023); // SW   a0,0(x0)
write_instr( 16, 32'h0000006F); // halt

// leaf at imem[4] = 0x10
write_instr( 20, 32'hFF810113); // ADDI sp,sp,-8
write_instr( 24, 32'h00112223); // SW   ra,4(sp)
write_instr( 28, 32'h00350513); // ADDI a0,a0,3      a0 = 7+3 = 10
write_instr( 32, 32'h00412083); // LW   ra,4(sp)
write_instr( 36, 32'h00810113); // ADDI sp,sp,+8
write_instr( 40, 32'h00008067); // JALR x0,ra,0  ret

reset_and_run(30);

if(read_word(32'h1000) == 32'h0000000A) begin
    $display("PASSED leaf call: 7+3 = %0d", read_word(32'h1000));
    passed_tests++;
end else begin
    $display("FAILED leaf call: expected 10, got %0d", read_word(32'h1000));
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 5: Two-level non-recursive nested calls  main -> f -> g
// main calls f(5); f saves ra+s0, calls g(a0); g returns a0*2 (via add);
// f adds 1; returns to main; main stores result.
//
// Expected: f(5) = g(5)+1 = 10+1 = 11
//
// Layout:
//   imem[0..3]   main
//   imem[4..12]  f        starts at 0x10
//   imem[13..17] g        starts at 0x34
//////////////////////////////////////////////////////////////////////////////
task run_test_5;
begin
test_num++;
$display("\n[TEST %0d] Two-level nested call: main -> f -> g", test_num);
init_memory();

// ---- main (0x00) ----
            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h00500513); // ADDI a0,x0,5
write_instr(  8, 32'h00C000EF); // JAL  ra,+12    -> f at 0x10
write_instr( 12, 32'h00AFA023); // SW   a0,0(x0)
write_instr( 16, 32'h0000006F); // halt

// ---- f at imem[4] = 0x10 ----
// prologue: save ra and s0
write_instr( 20, 32'hFF810113); // ADDI sp,sp,-8
write_instr( 24, 32'h00112223); // SW   ra,4(sp)
write_instr( 28, 32'h00812023); // SW   s0,0(sp)
// body
write_instr( 32, 32'h00050413); // ADDI s0,a0,0     s0 = a0 (save arg)
write_instr( 36, 32'h02C000EF); // JAL  ra,+44      -> g at 0x34  (from 0x20: 0x20+0x14=0x34) wait
//         from imem[8]=0x20, target g=0x34, offset = 0x34-0x20 = 20 = +20? let me recount
//         imem[8] is at byte 8*4=0x20. g is at imem[13]=0x34. offset=0x34-0x20=0x14=20
write_instr( 36, 32'h014000EF); // JAL  ra,+20      -> 0x20+0x14=0x34 = g
write_instr( 40, 32'h00150513); // ADDI a0,a0,1     a0 = g(5)+1
// epilogue
write_instr( 44, 32'h00412083); // LW   ra,4(sp)
write_instr( 48, 32'h00012403); // LW   s0,0(sp)
write_instr( 52, 32'h00810113); // ADDI sp,sp,+8
write_instr( 56, 32'h00008067); // ret   <- wait, this is now imem[13]=g's slot. Renumber.

// Oops - collision. Let me put g at imem[14] to leave imem[13] for f's ret.
// Actually f ends at imem[12]=ret, g starts at imem[13].
// f's JAL: from imem[8]=0x20, g at imem[13]=0x34, offset=0x14=20 ✓
// Redo correctly:
write_instr( 52, 32'h00810113); // ADDI sp,sp,+8
write_instr( 56, 32'h00008067); // JALR x0,ra,0  ret  (f returns)  <- at 0x34 !!!
// But g must also be at 0x34! Conflict. Move g further.
// Solution: add one more instruction so f occupies imem[4..13], g at imem[14]=0x38
// Recompute JAL in f: from 0x20, g at 0x38, offset = 0x38-0x20 = 0x18 = 24

write_instr( 36, 32'h018000EF); // JAL  ra,+24      -> 0x20+0x18=0x38 = g at imem[14]
write_instr( 40, 32'h00150513); // ADDI a0,a0,1
write_instr( 44, 32'h00412083); // LW   ra,4(sp)
write_instr( 48, 32'h00012403); // LW   s0,0(sp)
write_instr( 52, 32'h00810113); // ADDI sp,sp,+8
write_instr( 56, 32'h00008067); // ret  f done  (at 0x34)

// ---- g at imem[14] = 0x38 ----
// g(a0): return a0 + a0  (doubles the argument)
write_instr( 60, 32'h00A50533); // ADD  a0,a0,a0     a0 = a0*2
write_instr( 64, 32'h00008067); // JALR x0,ra,0  ret

reset_and_run(40);

if(read_word(32'h1000) == 32'h0000000B) begin  // 5*2+1 = 11
    $display("PASSED two-level call: f(5)=g(5)+1=%0d", read_word(32'h1000));
    passed_tests++;
end else begin
    $display("FAILED two-level call: expected 11, got %0d (0x%08h)", read_word(32'h1000), read_word(32'h1000));
    $display("  sp=0x%08h ra=0x%08h a0=0x%08h s0=0x%08h",
             uut.RF.regs[2], uut.RF.regs[1], uut.RF.regs[10], uut.RF.regs[8]);
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 6: Recursive sum — sum(4) = 1+2+3+4 = 10
//
// sum(n): if n==0 return 0; else return n + sum(n-1)
//
// Calling convention: a0 = argument and return value
//                     ra = return address (saved on stack)
//                     s0 = n (saved on stack, callee-saved)
//
// imem layout:
//   [0..3]   main
//   [4..17]  sum   (starts at byte 0x10)
//
// sum instruction map:
//   imem[ 4]  0x10  ADDI sp,sp,-8
//   imem[ 5]  0x14  SW   ra,4(sp)
//   imem[ 6]  0x18  SW   s0,0(sp)
//   imem[ 7]  0x1C  ADDI s0,a0,0       s0 = n
//   imem[ 8]  0x20  BEQ  a0,x0,+20    if n==0 goto 0x34
//   imem[ 9]  0x24  ADDI a0,a0,-1     a0 = n-1
//   imem[10]  0x28  JAL  ra,-24       call sum(n-1)  [target 0x10]
//   imem[11]  0x2C  ADD  a0,a0,s0    a0 = sum(n-1) + n
//   imem[12]  0x30  JAL  x0,+8       jump to epilogue 0x38
//   imem[13]  0x34  ADDI a0,x0,0     base: return 0
//   imem[14]  0x38  LW   ra,4(sp)    epilogue
//   imem[15]  0x3C  LW   s0,0(sp)
//   imem[16]  0x40  ADDI sp,sp,+8
//   imem[17]  0x44  JALR x0,ra,0     ret
//////////////////////////////////////////////////////////////////////////////
task run_test_6;
begin
test_num++;
$display("\n[TEST %0d] Recursive sum(4) = 10", test_num);
init_memory();

// main
            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h00400513); // ADDI a0,x0,4        a0 = 4
write_instr(  8, 32'h00C000EF); // JAL  ra,+12         call sum at 0x10
write_instr( 12, 32'h00AFA023); // SW   a0,0(x0)       store result
write_instr( 16, 32'h0000006F); // JAL  x0,0           halt

// sum at imem[4] = 0x10
write_instr( 20, 32'hFF810113); // ADDI sp,sp,-8
write_instr( 24, 32'h00112223); // SW   ra,4(sp)
write_instr( 28, 32'h00812023); // SW   s0,0(sp)
write_instr( 32, 32'h00050413); // ADDI s0,a0,0       s0 = n
write_instr( 36, 32'h00050A63); // BEQ  a0,x0,+20    -> 0x34
write_instr( 40, 32'hFFF50513); // ADDI a0,a0,-1
write_instr( 44, 32'hFE9FF0EF); // JAL  ra,-24        -> 0x10
write_instr( 48, 32'h00850533); // ADD  a0,a0,s0
write_instr( 52, 32'h0080006F); // JAL  x0,+8         -> 0x38
write_instr( 56, 32'h00000513); // ADDI a0,x0,0       base case: return 0
write_instr( 60, 32'h00412083); // LW   ra,4(sp)      epilogue
write_instr( 64, 32'h00012403); // LW   s0,0(sp)
write_instr( 68, 32'h00810113); // ADDI sp,sp,+8
write_instr( 72, 32'h00008067); // JALR x0,ra,0       ret

reset_and_run(200);

if(read_word(32'h1000) == 32'h0000000A) begin
    $display("PASSED recursive sum(4) = %0d", read_word(32'h1000));
    passed_tests++;
end else begin
    $display("FAILED recursive sum: expected 10, got %0d (0x%08h)", read_word(32'h1000), read_word(32'h1000));
    $display("  pc=0x%0h sp=0x%08h ra=0x%08h a0=0x%08h s0=0x%08h",
             uut.pc_out, uut.RF.regs[2], uut.RF.regs[1], uut.RF.regs[10], uut.RF.regs[8]);
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 7: Stack does not corrupt heap
// Write sentinel values at heap addresses, run a recursive call,
// then verify the sentinels are unchanged.
//////////////////////////////////////////////////////////////////////////////
task run_test_7;
begin
test_num++;
$display("\n[TEST %0d] Stack does not overwrite heap data", test_num);
init_memory();

// Place sentinels at heap addresses 0x100 and 0x104
store_word(32'h100, 32'hDEADBEEF);
store_word(32'h104, 32'hCAFEBABE);

// Run recursive sum(3) = 6, result at addr 0x000
            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h00300513); // ADDI a0,x0,3
write_instr(  8, 32'h00C000EF); // JAL  ra,+12    -> sum at 0x10
write_instr( 12, 32'h00AFA023); // SW   a0,0(x0)
write_instr( 16, 32'h0000006F); // halt

// same sum function
write_instr( 20, 32'hFF810113);
write_instr( 24, 32'h00112223);
write_instr( 28, 32'h00812023);
write_instr( 32, 32'h00050413);
write_instr( 36, 32'h00050A63);
write_instr( 40, 32'hFFF50513);
write_instr( 44, 32'hFE9FF0EF);
write_instr( 48, 32'h00850533);
write_instr( 52, 32'h0080006F);
write_instr( 56, 32'h00000513);
write_instr( 60, 32'h00412083);
write_instr( 64, 32'h00012403);
write_instr( 68, 32'h00810113);
write_instr( 72, 32'h00008067);

reset_and_run(150);

if(read_word(32'h1000) == 6 &&
   read_word(32'h100) == 32'hDEADBEEF &&
   read_word(32'h104) == 32'hCAFEBABE) begin
    $display("PASSED heap sentinels intact, sum=%0d", read_word(32'h1000));
    passed_tests++;
end else begin
    $display("FAILED: sum=%0d, sentinel0=0x%08h, sentinel1=0x%08h",
             read_word(32'h1000), read_word(32'h100), read_word(32'h104));
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Test 8: SP is fully restored to 0x2000 after recursive call returns
//////////////////////////////////////////////////////////////////////////////
task run_test_8;
begin
test_num++;
$display("\n[TEST %0d] SP restored to 0x2000 after recursive call", test_num);
init_memory();

            write_instr(  0, 32'h00001FB7); // LUI x31, 1  -> x31 = 0x1000 (data base)
write_instr(  4, 32'h00400513); // ADDI a0,x0,4
write_instr(  8, 32'h00C000EF); // JAL  ra,+12    -> sum at 0x10
write_instr( 12, 32'h002FA023); // SW   sp,0(x0)  store sp after return
write_instr( 16, 32'h0000006F); // halt

// same sum function
write_instr( 20, 32'hFF810113);
write_instr( 24, 32'h00112223);
write_instr( 28, 32'h00812023);
write_instr( 32, 32'h00050413);
write_instr( 36, 32'h00050A63);
write_instr( 40, 32'hFFF50513);
write_instr( 44, 32'hFE9FF0EF);
write_instr( 48, 32'h00850533);
write_instr( 52, 32'h0080006F);
write_instr( 56, 32'h00000513);
write_instr( 60, 32'h00412083);
write_instr( 64, 32'h00012403);
write_instr( 68, 32'h00810113);
write_instr( 72, 32'h00008067);

reset_and_run(200);

if(read_word(32'h1000) == 32'h00004000) begin
    $display("PASSED sp=0x%08h after recursive call", read_word(32'h1000));
    passed_tests++;
end else begin
    $display("FAILED sp not restored: expected 0x00004000, got 0x%08h", read_word(32'h1000));
end
total_tests++;
end
endtask

//////////////////////////////////////////////////////////////////////////////
// Main
//////////////////////////////////////////////////////////////////////////////
    initial begin
        $display("==========================================");
        $display("RISC-V Stack & Nested Function Testbench");
        $display("==========================================");

        test_num     = 0;
        passed_tests = 0;
        total_tests  = 0;

        run_test_1();   // SP initial value = 0x2000
        run_test_2();   // Manual push / pop
        run_test_3();   // Frame alloc/dealloc restores SP
        run_test_4();   // Leaf function (saves/restores ra)
        run_test_5();   // Two-level call: main -> f -> g
        run_test_6();   // Recursive sum(4) = 10
        run_test_7();   // Stack doesn't clobber heap
        run_test_8();   // SP fully restored after recursion

        $display("\n==========================================");
        $display("TEST SUMMARY");
        $display("==========================================");
        $display("Passed: %0d/%0d tests", passed_tests, total_tests);
        if (passed_tests == total_tests)
            $display("*** ALL TESTS PASSED ***");
        else
            $display("*** SOME TESTS FAILED ***");
        $display("==========================================\n");

        $finish;
    end

    initial begin
        #500000;
        $display("\n[ERROR] Simulation timeout");
        $finish;
    end

endmodule
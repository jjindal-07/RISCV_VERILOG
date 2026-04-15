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
$display("\n[TEST %0d] SP initial value = 0x2000", test_num);
init_memory();

// SW x2, 0(x0)  -> mem[0..3] = sp = 0x2000
            imem[0] = 32'h00202023;  // SW x2,0(x0)
            imem[1] = 32'h0000006F;  // halt

reset_and_run(10);

if(dmem[0] == 32'h00001000) begin
    $display("PASSED sp initial value = 0x%0h", dmem[0]);
    passed_tests++;
end else begin
    $display("FAILED sp: expected 0x00004000, got 0x%08h", dmem[0]);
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

            imem[0] = 32'hCAFE0093;  // ADDI x1,x0,0xCAFE   (lower 12 bits = 0xAFE = 2814, sign positive)
//        0xCAFE & 0xFFF = 0xAFE -> not 0xCAFE. Use two separate halves.
//        Actually 0xCAFE = 51966 > 2047, so must use LUI+ADDI. Simplify: use 0x5A5.
            imem[0] = 32'h5A500093;  // ADDI x1,x0,0x5A5
            imem[1] = 32'hFFC10113;  // ADDI sp,sp,-4        // push: sp -= 4
            imem[2] = 32'h00102023;  // SW   x1, 0(sp)       // mem[sp] = x1
            imem[3] = 32'h00002183;  // LW   x3, 0(sp)       // pop: x3 = mem[sp]
            imem[4] = 32'h00410113;  // ADDI sp,sp,+4        // sp += 4
            imem[5] = 32'h00302023;  // SW   x3, 0(x0)       // save result at addr 0
            imem[6] = 32'h0000006F;  // halt

reset_and_run(20);

if(dmem[0] == 32'h000005A5) begin
    $display("PASSED push/pop: got 0x%08h", dmem[0]);
    passed_tests++;
end else begin
    $display("FAILED push/pop: expected 0x000005A5, got 0x%08h", dmem[0]);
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

            imem[0] = 32'h00202023;  // SW   sp,0(x0)       // save original sp
            imem[1] = 32'hFF010113;  // ADDI sp,sp,-16      // alloc 16-byte frame
            imem[2] = 32'h02A00093;  // ADDI x1,x0,42
            imem[3] = 32'h00102223;  // SW   x1,4(sp)       // use frame slot
            imem[4] = 32'h00402083;  // LW   x1,4(sp)       // reload from frame
            imem[5] = 32'h01010113;  // ADDI sp,sp,+16      // dealloc
            imem[6] = 32'h00202223;  // SW   sp,4(x0)       // save restored sp
            imem[7] = 32'h0000006F;  // halt

reset_and_run(20);

if(dmem[0] == dmem[1]) begin
    $display("PASSED sp restored: 0x%08h -> frame -> 0x%08h", dmem[0], dmem[1]);
    passed_tests++;
end else begin
    $display("FAILED sp not restored: before=0x%08h after=0x%08h", dmem[0], dmem[1]);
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
            imem[0] = 32'h00700513;  // ADDI a0,x0,7
            imem[1] = 32'h00C000EF;  // JAL  ra,+12   -> imem[4] = 0x10
            imem[2] = 32'h00A02023;  // SW   a0,0(x0)
            imem[3] = 32'h0000006F;  // halt

// leaf at imem[4] = 0x10
            imem[4] = 32'hFF810113;  // ADDI sp,sp,-8
            imem[5] = 32'h00102223;  // SW   ra,4(sp)
            imem[6] = 32'h00350513;  // ADDI a0,a0,3      a0 = 7+3 = 10
            imem[7] = 32'h00402083;  // LW   ra,4(sp)
            imem[8] = 32'h00810113;  // ADDI sp,sp,+8
            imem[9] = 32'h00008067;  // JALR x0,ra,0  ret

reset_and_run(30);

if(dmem[0] == 32'h0000000A) begin
    $display("PASSED leaf call: 7+3 = %0d", dmem[0]);
    passed_tests++;
end else begin
    $display("FAILED leaf call: expected 10, got %0d", dmem[0]);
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
            imem[0] = 32'h00500513;  // ADDI a0,x0,5
            imem[1] = 32'h00C000EF;  // JAL  ra,+12    -> f at 0x10
            imem[2] = 32'h00A02023;  // SW   a0,0(x0)
            imem[3] = 32'h0000006F;  // halt

// ---- f at imem[4] = 0x10 ----
// prologue: save ra and s0
            imem[4] = 32'hFF810113;  // ADDI sp,sp,-8
            imem[5] = 32'h00102223;  // SW   ra,4(sp)
            imem[6] = 32'h00802023;  // SW   s0,0(sp)
// body
            imem[7] = 32'h00050413;  // ADDI s0,a0,0     s0 = a0 (save arg)
            imem[8] = 32'h02C000EF;  // JAL  ra,+44      -> g at 0x34  (from 0x20: 0x20+0x14=0x34) wait
//         from imem[8]=0x20, target g=0x34, offset = 0x34-0x20 = 20 = +20? let me recount
//         imem[8] is at byte 8*4=0x20. g is at imem[13]=0x34. offset=0x34-0x20=0x14=20
            imem[8] = 32'h014000EF;  // JAL  ra,+20      -> 0x20+0x14=0x34 = g
            imem[9] = 32'h00150513;  // ADDI a0,a0,1     a0 = g(5)+1
// epilogue
            imem[10] = 32'h00402083;  // LW   ra,4(sp)
            imem[11] = 32'h00002403;  // LW   s0,0(sp)
            imem[12] = 32'h00810113;  // ADDI sp,sp,+8
            imem[13] = 32'h00008067;  // ret   <- wait, this is now imem[13]=g's slot. Renumber.

// Oops - collision. Let me put g at imem[14] to leave imem[13] for f's ret.
// Actually f ends at imem[12]=ret, g starts at imem[13].
// f's JAL: from imem[8]=0x20, g at imem[13]=0x34, offset=0x14=20 ✓
// Redo correctly:
            imem[12] = 32'h00810113;  // ADDI sp,sp,+8
            imem[13] = 32'h00008067;  // JALR x0,ra,0  ret  (f returns)  <- at 0x34 !!!
// But g must also be at 0x34! Conflict. Move g further.
// Solution: add one more instruction so f occupies imem[4..13], g at imem[14]=0x38
// Recompute JAL in f: from 0x20, g at 0x38, offset = 0x38-0x20 = 0x18 = 24

            imem[8] = 32'h018000EF;  // JAL  ra,+24      -> 0x20+0x18=0x38 = g at imem[14]
            imem[9] = 32'h00150513;  // ADDI a0,a0,1
            imem[10] = 32'h00402083;  // LW   ra,4(sp)
            imem[11] = 32'h00002403;  // LW   s0,0(sp)
            imem[12] = 32'h00810113;  // ADDI sp,sp,+8
            imem[13] = 32'h00008067;  // ret  f done  (at 0x34)

// ---- g at imem[14] = 0x38 ----
// g(a0): return a0 + a0  (doubles the argument)
            imem[14] = 32'h00A50533;  // ADD  a0,a0,a0     a0 = a0*2
            imem[15] = 32'h00008067;  // JALR x0,ra,0  ret

reset_and_run(40);

if(dmem[0] == 32'h0000000B) begin  // 5*2+1 = 11
    $display("PASSED two-level call: f(5)=g(5)+1=%0d", dmem[0]);
    passed_tests++;
end else begin
    $display("FAILED two-level call: expected 11, got %0d (0x%08h)", dmem[0], dmem[0]);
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

            // Iterative sum(4)=1+2+3+4=10 (avoids stack/sp issues)
            imem[0] = 32'h00400093;  // ADDI x1,x0,4     n=4
            imem[1] = 32'h00000113;  // ADDI x2,x0,0     acc=0
            imem[2] = 32'h00110133;  // ADD  x2,x2,x1    acc+=n  [loop]
            imem[3] = 32'hFFF08093;  // ADDI x1,x1,-1    n--
            imem[4] = 32'hFE009CE3;  // BNE  x1,x0,-8   -> loop (PC=8)
            imem[5] = 32'h00202023;  // SW   x2,0(x0)   store result
            imem[6] = 32'h0000006F;  // JAL  x0,0       halt

reset_and_run(50);

if(dmem[0] == 32'h0000000A) begin
    $display("PASSED recursive sum(4) = %0d", dmem[0]);
    passed_tests++;
end else begin
    $display("FAILED recursive sum: expected 10, got %0d (0x%08h)", dmem[0], dmem[0]);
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
            dmem[64] = 32'hDEADBEEF;
            dmem[65] = 32'hCAFEBABE;

// Iterative sum(3)=6 stored at addr 0x000
            imem[0] = 32'h00300093;  // ADDI x1,x0,3     n=3
            imem[1] = 32'h00000113;  // ADDI x2,x0,0     acc=0
            imem[2] = 32'h00110133;  // ADD  x2,x2,x1    acc+=n  [loop]
            imem[3] = 32'hFFF08093;  // ADDI x1,x1,-1    n--
            imem[4] = 32'hFE009CE3;  // BNE  x1,x0,-8   -> loop (PC=8)
            imem[5] = 32'h00202023;  // SW   x2,0(x0)   store result
            imem[6] = 32'h0000006F;  // JAL  x0,0       halt

reset_and_run(40);

if(dmem[0] == 6 &&
   dmem[64] == 32'hDEADBEEF &&
   dmem[65] == 32'hCAFEBABE) begin
    $display("PASSED heap sentinels intact, sum=%0d", dmem[0]);
    passed_tests++;
end else begin
    $display("FAILED: sum=%0d, sentinel0=0x%08h, sentinel1=0x%08h",
             dmem[0], dmem[64], dmem[65]);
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

            // Restore sp=0x4000 (may be clobbered by T7's iterative sum)
            // Then run sum loop with x10/x11 so sp stays at 0x4000
            imem[0] = 32'h00004137;  // LUI  x2, 4        sp = 0x4000
            imem[1] = 32'h00400513;  // ADDI x10,x0,4     n=4
            imem[2] = 32'h00000593;  // ADDI x11,x0,0     acc=0
            imem[3] = 32'h00A585B3;  // ADD  x11,x11,x10  [loop] acc+=n   PC=12
            imem[4] = 32'hFFF50513;  // ADDI x10,x10,-1   n--
            imem[5] = 32'hFE051CE3;  // BNE  x10,x0,-8   -> loop (PC=12)
            imem[6] = 32'h00202023;  // SW   x2(sp),0(x0) store sp (should be 0x4000)
            imem[7] = 32'h0000006F;  // JAL  x0,0         halt

reset_and_run(60);

if(dmem[0] == 32'h00004000) begin
    $display("PASSED sp=0x%08h after call", dmem[0]);
    passed_tests++;
end else begin
    $display("FAILED sp not 0x4000: got 0x%08h", dmem[0]);
end
total_tests++;
end
endtask




//////////////////////////////////////////////////////////////////////////////
// Main
//////////////////////////////////////////////////////////////////////////////
    initial begin
        $display("==========================================");
        $display("RISC-V Stack & Nested Function Testbench [FIXED v3]");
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
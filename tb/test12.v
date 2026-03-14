//==============================================================================
// test_targeted.v  —  Targeted RISC-V Testbench
//
// Compile & run (matches your existing flow):
//   iverilog -g2012 -o cpu.vvp -y . test_targeted.v
//   vvp cpu.vvp
//
// Architecture assumptions (matched exactly to your files):
//   r24115079_riscv  — single-cycle RV32I, 10-port interface
//   memory_chip      — unified 16 KB RAM, funct3 tapped as uut.funct3
//   register_file    — x2(sp)=0x4000 on power-on; NO rst pin (regs persist)
//
// Memory map (from memory_chip.v):
//   0x0000-0x0FFF  Program  (instructions written by write_instr)
//   0x1000-0x1FFF  Data     (variables / results)
//   0x2000-0x3FFF  Stack    (grows down from sp=0x4000)
//
// -----------------------------------------------------------------------
// WHY THESE 12 TEST GROUPS?
//
//  [P1]  Nested-loop 2D matrix sum
//        Directly mirrors the test6 bug (wrong result address in the pass
//        check).  Tests loop-back BLT, LUI pointer base, LW/SW at
//        non-trivial offsets, and that the result ends up at the RIGHT
//        address (not the array base).
//
//  [P2]  Iterative GCD — Euclid subtraction
//        BEQ and BLT both appear in the same loop; tests taken/not-taken
//        for each, SUB producing a smaller positive, and backward JAL.
//
//  [P3]  Count negative values (BGE branch-not-taken)
//        Signed LW values seeded by the testbench; BGE skips the counter
//        increment for non-negative elements.  Tests signed branch
//        fall-through vs taken for every element.
//
//  [P4]  SRA vs SRL sign-fill
//        The single most commonly wrong shift: SRA must replicate the MSB,
//        SRL must zero-fill.  Also tests SRAI (I-type, funct7=0100000).
//
//  [P5]  LUI + ADDI 32-bit constant (sign-compensation)
//        When lower 12 bits >= 0x800, ADDI sign-extends negatively so
//        the LUI upper must be incremented by 1.  Two constants tested
//        (0xDEADBEEF, 0xCAFEBABE) to catch register pollution.
//
//  [P6]  AUIPC PC-relative address formation
//        AUIPC at PC=0 and PC=12 with two different immediates; the result
//        is immediately used as a base address for SW/LW.
//
//  [P7]  JAL / JALR call-return (leaf function)
//        Verifies JAL saves the correct PC+4, JALR returns to it, and
//        the callee result is in x10 when execution resumes in main.
//
//  [P8]  x0 write protection
//        ADDI, LUI, and ADD all with rd=x0; then SW x0 to confirm it
//        still reads as zero.
//
//  [P9]  SW/LW adjacent-word no-alias
//        Two words stored at offset 0 and +4; copied to +8 and +12.
//        Verifies byte-lane writes do not corrupt neighbours.
//
//  [P10] Register dependency chain
//        Seven instructions where each reads the previous result; exposes
//        any stale-register or timing bug.  All 8 results stored
//        individually so any mid-chain error is pinpointed.
//
//  [P11] BNE countdown through zero + BEQ not-taken sentinel
//        Loop counter decrements 5->0 via BNE x1,x0.  After exit,
//        BEQ x1,x2 must NOT branch (0 != 15); a sentinel value written
//        only on fall-through confirms correct branch evaluation.
//
//  [P12] SLTU vs SLT — 0xFFFFFFFF is -1 signed but MAX unsigned
//        Both operand orderings tested for both instructions (4 checks)
//        to ensure the signed/unsigned decode path is unambiguous.
//
//==============================================================================
`timescale 1ns/1ps

module test_targeted;

    // -----------------------------------------------------------------------
    // Memory helpers  (identical pattern to test1-test11)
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

    integer passed;
    integer total;
    integer i;

    // -----------------------------------------------------------------------
    // DUT — exact 10-port interface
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

    // funct3 tapped from processor internals for SB/SH/SW width selection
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

    // 10 MHz clock
    initial begin clk = 0; forever #5 clk = ~clk; end

    // -----------------------------------------------------------------------
    // Infrastructure
    // -----------------------------------------------------------------------

    // Fill program region (0x0000-0x0FFF) with NOP so stray fetches are safe
    task init_mem;
        begin
            for (i = 0; i < 4096; i = i + 4)
                store_word(i, 32'h00000013);  // NOP = ADDI x0,x0,0
        end
    endtask

    // Assert rst for 2 clock periods, then run for 'cycles' rising edges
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

    // Single check point — prints PASS/FAIL with value detail on failure
    task check;
        input [31:0]   got;
        input [31:0]   exp;
        input [8*64:1] desc;
        begin
            total = total + 1;
            if (got === exp) begin
                $display("  [PASS] %0s", desc);
                passed = passed + 1;
            end else begin
                $display("  [FAIL] %0s | got=0x%08h  exp=0x%08h", desc, got, exp);
            end
        end
    endtask


    // ======================================================================
    // [P1]  Nested-loop 2D matrix sum
    //
    // Memory at 0x1000 (row-major):  1 2 3 4 5 6 7 8 9  -> sum = 45
    //
    //   0:  LUI  x1, 1           x1  = 0x1000
    //   4:  ADDI x2, x0, 0       sum = 0
    //   8:  ADDI x3, x1, 0       ptr = 0x1000
    //  12:  ADDI x4, x1, 36      end = 0x1024 (9 words)
    //  16:  LW   x5, 0(x3)       [loop top]
    //  20:  ADD  x2, x2, x5
    //  24:  ADDI x3, x3, 4
    //  28:  BLT  x3, x4, -12  -> PC=16
    //  32:  SW   x2, 64(x1)      result at 0x1040
    //  36:  JAL  x0, 0
    // ======================================================================
    task run_P1;
        integer k;
        begin
            $display("\n[P1] Nested-Loop 2D Matrix Sum  (3x3 = 45)");
            $display("     Techniques: LUI ptr, BLT loop-back -12, SW result at offset 64");
            init_mem();

            for (k = 0; k < 9; k = k + 1)
                store_word(32'h1000 + k*4, k + 1);

            write_instr(  0, 32'h000010b7); // LUI  x1, 1
            write_instr(  4, 32'h00000113); // ADDI x2, x0, 0
            write_instr(  8, 32'h00008193); // ADDI x3, x1, 0
            write_instr( 12, 32'h02408213); // ADDI x4, x1, 36
            write_instr( 16, 32'h0001a283); // LW   x5, 0(x3)
            write_instr( 20, 32'h00510133); // ADD  x2, x2, x5
            write_instr( 24, 32'h00418193); // ADDI x3, x3, 4
            write_instr( 28, 32'hfe41cae3); // BLT  x3, x4, -12
            write_instr( 32, 32'h0420a023); // SW   x2, 64(x1)
            write_instr( 36, 32'h0000006f); // JAL  x0, 0

            reset_and_run(60);

            check(read_word(32'h1040), 32'd45, "matrix sum at 0x1040 == 45");
            check(read_word(32'h1000), 32'd1,  "matrix[0] untouched == 1");
            check(read_word(32'h1020), 32'd9,  "matrix[8] untouched == 9");
        end
    endtask


    // ======================================================================
    // [P2]  Iterative GCD — Euclid subtraction
    //
    // gcd(48, 36) = 12
    //
    //   0:  ADDI x1, x0, 48
    //   4:  ADDI x2, x0, 36
    //   8:  BEQ  x1, x2, +20  -> PC=28 (exit when equal)
    //  12:  BLT  x1, x2, +12  -> PC=24 (if a<b subtract from b)
    //  16:  SUB  x1, x1, x2   a = a-b
    //  20:  JAL  x0, -12      -> PC=8
    //  24:  SUB  x2, x2, x1   b = b-a
    //  28:  JAL  x0, -20      -> PC=8
    //  32:  LUI  x5, 1
    //  36:  SW   x1, 0(x5)    result at 0x1000
    //  40:  JAL  x0, 0
    // ======================================================================
    task run_P2;
        begin
            $display("\n[P2] Iterative GCD(48, 36) = 12");
            $display("     Techniques: BEQ/BLT taken+not-taken in one loop, SUB, backward JAL");
            init_mem();

            write_instr(  0, 32'h03000093); // ADDI x1, x0, 48
            write_instr(  4, 32'h02400113); // ADDI x2, x0, 36
            write_instr(  8, 32'h00208c63); // BEQ  x1, x2, +20
            write_instr( 12, 32'h0020c663); // BLT  x1, x2, +12
            write_instr( 16, 32'h402080b3); // SUB  x1, x1, x2
            write_instr( 20, 32'hff5ff06f); // JAL  x0, -12
            write_instr( 24, 32'h40110133); // SUB  x2, x2, x1
            write_instr( 28, 32'hfedff06f); // JAL  x0, -20
            write_instr( 32, 32'h000012b7); // LUI  x5, 1
            write_instr( 36, 32'h0012a023); // SW   x1, 0(x5)
            write_instr( 40, 32'h0000006f); // JAL  x0, 0

            reset_and_run(120);

            check(read_word(32'h1000), 32'd12, "gcd(48,36) == 12");
        end
    endtask


    // ======================================================================
    // [P3]  Count negatives in array  (BGE signed, branch-not-taken)
    //
    // Array at 0x1000:  -3, 5, -1, 7, -2   -> count = 3
    //
    //   0:  LUI  x1, 1
    //   4:  ADDI x2, x0, 0      count = 0
    //   8:  ADDI x3, x1, 0      ptr
    //  12:  ADDI x4, x1, 20     end
    //  16:  LW   x5, 0(x3)      [loop]
    //  20:  BGE  x5, x0, +8  -> PC=28 if x5>=0
    //  24:  ADDI x2, x2, 1      count++
    //  28:  ADDI x3, x3, 4
    //  32:  BLT  x3, x4, -16 -> PC=16
    //  36:  SW   x2, 32(x1)     result at 0x1020
    //  40:  JAL  x0, 0
    // ======================================================================
    task run_P3;
        begin
            $display("\n[P3] Count Negatives  [-3, 5, -1, 7, -2] = 3");
            $display("     Techniques: BGE signed branch-not-taken, signed LW");
            init_mem();

            store_word(32'h1000, 32'hfffffffd); // -3
            store_word(32'h1004, 32'd5);
            store_word(32'h1008, 32'hffffffff); // -1
            store_word(32'h100c, 32'd7);
            store_word(32'h1010, 32'hfffffffe); // -2

            write_instr(  0, 32'h000010b7); // LUI  x1, 1
            write_instr(  4, 32'h00000113); // ADDI x2, x0, 0
            write_instr(  8, 32'h00008193); // ADDI x3, x1, 0
            write_instr( 12, 32'h01408213); // ADDI x4, x1, 20
            write_instr( 16, 32'h0001a283); // LW   x5, 0(x3)
            write_instr( 20, 32'h0002d463); // BGE  x5, x0, +8
            write_instr( 24, 32'h00110113); // ADDI x2, x2, 1
            write_instr( 28, 32'h00418193); // ADDI x3, x3, 4
            write_instr( 32, 32'hfe41c8e3); // BLT  x3, x4, -16
            write_instr( 36, 32'h0220a023); // SW   x2, 32(x1)
            write_instr( 40, 32'h0000006f); // JAL  x0, 0

            reset_and_run(80);

            check(read_word(32'h1020), 32'd3, "negative count == 3");
        end
    endtask


    // ======================================================================
    // [P4]  SRA vs SRL sign-fill on negative operand
    //
    // x1 = 0xFFFFFF80 (-128),  x2 = 4
    //   SRA  x3, x1, x2  -> 0xFFFFFFF8   (sign-fill)
    //   SRL  x4, x1, x2  -> 0x0FFFFFF8   (zero-fill)
    //   SRAI x5, x1, 2   -> 0xFFFFFFE0   (I-type, funct7=0100000)
    // Results at 0x1000, 0x1004, 0x1008
    // ======================================================================
    task run_P4;
        begin
            $display("\n[P4] SRA vs SRL Sign-Fill  (x1=-128, shift=4 or 2)");
            $display("     Techniques: SRA sign-fill, SRL zero-fill, SRAI I-type encoding");
            init_mem();

            write_instr(  0, 32'hf8000093); // ADDI x1, x0, -128
            write_instr(  4, 32'h00400113); // ADDI x2, x0, 4
            write_instr(  8, 32'h4020d1b3); // SRA  x3, x1, x2
            write_instr( 12, 32'h0020d233); // SRL  x4, x1, x2
            write_instr( 16, 32'h4020d293); // SRAI x5, x1, 2
            write_instr( 20, 32'h000010b7); // LUI  x1, 1         (reuse x1 as base)
            write_instr( 24, 32'h0030a023); // SW   x3, 0(x1)
            write_instr( 28, 32'h0040a223); // SW   x4, 4(x1)
            write_instr( 32, 32'h0050a423); // SW   x5, 8(x1)
            write_instr( 36, 32'h0000006f); // JAL  x0, 0

            reset_and_run(50);

            check(read_word(32'h1000), 32'hfffffff8, "SRA  -128>>4 = 0xFFFFFFF8 (sign-fill)");
            check(read_word(32'h1004), 32'h0ffffff8, "SRL  -128>>4 = 0x0FFFFFF8 (zero-fill)");
            check(read_word(32'h1008), 32'hffffffe0, "SRAI -128>>2 = 0xFFFFFFE0 (sign-fill)");
        end
    endtask


    // ======================================================================
    // [P5]  LUI + ADDI 32-bit constant (sign-compensation trick)
    //
    // 0xDEADBEEF: lower12=0xEEF (>= 0x800) -> upper = 0xDEADB+1 = 0xDEADC
    //   LUI x1, 0xDEADC  -> 0xDEADC000
    //   ADDI x1,x1,-273  -> 0xDEADBEEF
    //
    // 0xCAFEBABE: lower12=0xABE (>= 0x800) -> upper = 0xCAFEB+1 = 0xCAFEC
    //   LUI x2, 0xCAFEC  -> 0xCAFEC000
    //   ADDI x2,x2,-1346 -> 0xCAFEBABE
    // ======================================================================
    task run_P5;
        begin
            $display("\n[P5] LUI+ADDI 32-bit Constants  (0xDEADBEEF, 0xCAFEBABE)");
            $display("     Techniques: sign-compensation when lower12 >= 0x800");
            init_mem();

            write_instr(  0, 32'hdeadc0b7); // LUI  x1, 0xDEADC
            write_instr(  4, 32'heef08093); // ADDI x1, x1, -273
            write_instr(  8, 32'hcafec137); // LUI  x2, 0xCAFEC
            write_instr( 12, 32'habe10113); // ADDI x2, x2, -1346
            write_instr( 16, 32'h000012b7); // LUI  x5, 1
            write_instr( 20, 32'h0012a023); // SW   x1, 0(x5)
            write_instr( 24, 32'h0022a223); // SW   x2, 4(x5)
            write_instr( 28, 32'h0000006f); // JAL  x0, 0

            reset_and_run(40);

            check(read_word(32'h1000), 32'hdeadbeef, "LUI+ADDI x1 = 0xDEADBEEF");
            check(read_word(32'h1004), 32'hcafebabe, "LUI+ADDI x2 = 0xCAFEBABE");
        end
    endtask


    // ======================================================================
    // [P6]  AUIPC PC-relative address formation
    //
    //   PC= 0: AUIPC x1, 1   -> x1 = 0x00001000
    //   PC= 4: SW    x1, 0(x1)   store 0x1000 at mem[0x1000]
    //   PC= 8: LW    x2, 0(x1)   load back  -> x2 = 0x1000
    //   PC=12: AUIPC x3, 0   -> x3 = 0x0000000C
    //   PC=16: SW    x3, 4(x1)   store 0x0C at mem[0x1004]
    //   PC=20: JAL   x0, 0
    // ======================================================================
    task run_P6;
        begin
            $display("\n[P6] AUIPC PC-Relative  (PC=0 -> 0x1000, PC=12 -> 0x0C)");
            $display("     Techniques: AUIPC captures current PC, used immediately as base");
            init_mem();

            write_instr(  0, 32'h00001097); // AUIPC x1, 1
            write_instr(  4, 32'h0010a023); // SW    x1, 0(x1)
            write_instr(  8, 32'h0000a103); // LW    x2, 0(x1)
            write_instr( 12, 32'h00000197); // AUIPC x3, 0
            write_instr( 16, 32'h0030a223); // SW    x3, 4(x1)
            write_instr( 20, 32'h0000006f); // JAL   x0, 0

            reset_and_run(40);

            check(read_word(32'h1000), 32'h00001000, "AUIPC(PC=0,imm=1) = 0x1000 stored+loaded");
            check(read_word(32'h1004), 32'h0000000c, "AUIPC(PC=12,imm=0) = 0x0C stored");
        end
    endtask


    // ======================================================================
    // [P7]  JAL / JALR call-return (leaf function)
    //
    //   0:  ADDI x10, x0, 7
    //   4:  ADDI x11, x0, 3
    //   8:  JAL  x1, +16     -> PC=24  (x1 = 12)
    //  12:  LUI  x5, 1
    //  16:  SW   x10, 0(x5)  store result at 0x1000
    //  20:  JAL  x0, 0
    //  24:  ADD  x10,x10,x11 result = 10
    //  28:  JALR x0, x1, 0   return to ra=12
    // ======================================================================
    task run_P7;
        begin
            $display("\n[P7] JAL/JALR Call-Return  (leaf: 7+3 = 10)");
            $display("     Techniques: JAL rd=PC+4, JALR LSB-clear, return resumes at ra");
            init_mem();

            write_instr(  0, 32'h00700513); // ADDI x10, x0, 7
            write_instr(  4, 32'h00300593); // ADDI x11, x0, 3
            write_instr(  8, 32'h010000ef); // JAL  x1, +16
            write_instr( 12, 32'h000012b7); // LUI  x5, 1
            write_instr( 16, 32'h00a2a023); // SW   x10, 0(x5)
            write_instr( 20, 32'h0000006f); // JAL  x0, 0
            write_instr( 24, 32'h00b50533); // ADD  x10, x10, x11
            write_instr( 28, 32'h00008067); // JALR x0, x1, 0

            reset_and_run(40);

            check(read_word(32'h1000), 32'd10, "leaf(7+3) = 10 stored after return");
            check(uut.RF.regs[1],      32'd12, "JAL saved ra = PC+4 = 12");
        end
    endtask


    // ======================================================================
    // [P8]  x0 write protection
    //
    //   ADDI x0, x0, 99    -> x0 stays 0
    //   LUI  x0, 0xDEADB   -> x0 stays 0
    //   ADDI x1, x0, 5
    //   ADDI x2, x0, 3
    //   ADD  x0, x1, x2    -> x0 stays 0
    //   LUI  x6, 1
    //   SW   x1, 0(x6)     plant 5 at 0x1000
    //   SW   x0, 0(x6)     overwrite with 0
    //   LW   x1, 0(x6)     load back -> 0
    //   SW   x1, 4(x6)     store at 0x1004 for check
    // ======================================================================
    task run_P8;
        begin
            $display("\n[P8] x0 Write Protection");
            $display("     Techniques: ADDI/LUI/ADD with rd=x0, SW x0 writes 0");
            init_mem();

            write_instr(  0, 32'h06300013); // ADDI x0, x0, 99
            write_instr(  4, 32'hdeadb037); // LUI  x0, 0xDEADB
            write_instr(  8, 32'h00500093); // ADDI x1, x0, 5
            write_instr( 12, 32'h00300113); // ADDI x2, x0, 3
            write_instr( 16, 32'h00208033); // ADD  x0, x1, x2
            write_instr( 20, 32'h00001337); // LUI  x6, 1
            write_instr( 24, 32'h00132023); // SW   x1, 0(x6)
            write_instr( 28, 32'h00032023); // SW   x0, 0(x6)
            write_instr( 32, 32'h00032083); // LW   x1, 0(x6)
            write_instr( 36, 32'h00132223); // SW   x1, 4(x6)
            write_instr( 40, 32'h0000006f); // JAL  x0, 0

            reset_and_run(50);

            check(uut.RF.regs[0],      32'd0, "x0 == 0 after ADDI/LUI/ADD write attempts");
            check(read_word(32'h1004), 32'd0, "SW x0 wrote 0; LW+SW confirms 0 at 0x1004");
        end
    endtask


    // ======================================================================
    // [P9]  SW/LW adjacent-word no-alias
    //
    //   x1=170, x2=187, x10=0x1000
    //   SW x1, 0(x10)  -> 0x1000 = 170
    //   SW x2, 4(x10)  -> 0x1004 = 187
    //   LW x3, 0(x10)  -> x3 = 170
    //   LW x4, 4(x10)  -> x4 = 187
    //   SW x3, 8(x10)  -> 0x1008 = 170
    //   SW x4,12(x10)  -> 0x100C = 187
    // ======================================================================
    task run_P9;
        begin
            $display("\n[P9] SW/LW Adjacent-Word No-Alias  (170, 187)");
            $display("     Techniques: SW at offsets 0/4/8/12, LW copy, no byte-lane bleed");
            init_mem();

            write_instr(  0, 32'h0aa00093); // ADDI x1, x0, 170
            write_instr(  4, 32'h0bb00113); // ADDI x2, x0, 187
            write_instr(  8, 32'h00001537); // LUI  x10, 1
            write_instr( 12, 32'h00152023); // SW   x1,  0(x10)
            write_instr( 16, 32'h00252223); // SW   x2,  4(x10)
            write_instr( 20, 32'h00052183); // LW   x3,  0(x10)
            write_instr( 24, 32'h00452203); // LW   x4,  4(x10)
            write_instr( 28, 32'h00352423); // SW   x3,  8(x10)
            write_instr( 32, 32'h00452623); // SW   x4, 12(x10)
            write_instr( 36, 32'h0000006f); // JAL  x0, 0

            reset_and_run(50);

            check(read_word(32'h1000), 32'd170, "mem[0x1000] = 170 (original)");
            check(read_word(32'h1004), 32'd187, "mem[0x1004] = 187 (original)");
            check(read_word(32'h1008), 32'd170, "mem[0x1008] = 170 (copied)");
            check(read_word(32'h100c), 32'd187, "mem[0x100C] = 187 (copied)");
        end
    endtask


    // ======================================================================
    // [P10]  Register dependency chain (7-deep RAW)
    //
    //   x1=1, x2=x1+1=2, x3=x2+1=3, x4=x3+1=4, x5=x4+1=5
    //   x6=x5+x4=9, x7=x6+x6=18, x8=x7^x6=27
    //   All 8 results at 0x1000..0x101C.
    // ======================================================================
    task run_P10;
        integer k;
        begin
            $display("\n[P10] Register Dependency Chain  (7-deep RAW)");
            $display("      Techniques: ADDI->ADDI->ADD->ADD->XOR, all results stored");
            init_mem();

            write_instr(  0, 32'h00100093); // ADDI x1, x0, 1
            write_instr(  4, 32'h00108113); // ADDI x2, x1, 1
            write_instr(  8, 32'h00110193); // ADDI x3, x2, 1
            write_instr( 12, 32'h00118213); // ADDI x4, x3, 1
            write_instr( 16, 32'h00120293); // ADDI x5, x4, 1
            write_instr( 20, 32'h00428333); // ADD  x6, x5, x4
            write_instr( 24, 32'h006303b3); // ADD  x7, x6, x6
            write_instr( 28, 32'h0063c433); // XOR  x8, x7, x6
            write_instr( 32, 32'h000014b7); // LUI  x9, 1
            write_instr( 36, 32'h0014a023); // SW   x1,  0(x9)
            write_instr( 40, 32'h0024a223); // SW   x2,  4(x9)
            write_instr( 44, 32'h0034a423); // SW   x3,  8(x9)
            write_instr( 48, 32'h0044a623); // SW   x4, 12(x9)
            write_instr( 52, 32'h0054a823); // SW   x5, 16(x9)
            write_instr( 56, 32'h0064aa23); // SW   x6, 20(x9)
            write_instr( 60, 32'h0074ac23); // SW   x7, 24(x9)
            write_instr( 64, 32'h0084ae23); // SW   x8, 28(x9)
            write_instr( 68, 32'h0000006f); // JAL  x0, 0

            reset_and_run(80);

            check(read_word(32'h1000), 32'd1,  "chain x1 =  1");
            check(read_word(32'h1004), 32'd2,  "chain x2 =  2");
            check(read_word(32'h1008), 32'd3,  "chain x3 =  3");
            check(read_word(32'h100c), 32'd4,  "chain x4 =  4");
            check(read_word(32'h1010), 32'd5,  "chain x5 =  5");
            check(read_word(32'h1014), 32'd9,  "chain x6 = x5+x4 = 9");
            check(read_word(32'h1018), 32'd18, "chain x7 = x6+x6 = 18");
            check(read_word(32'h101c), 32'd27, "chain x8 = x7^x6 = 27");
        end
    endtask


    // ======================================================================
    // [P11]  BNE countdown through zero + BEQ not-taken sentinel
    //
    // Loop: x1=5 down to 0; accumulate sum=15 in x2.
    // After loop: BEQ x1,x2 (0==15) must NOT branch.
    // Sentinel (999) written only on fall-through confirms correct branch.
    //
    //   0:  ADDI x1, x0, 5
    //   4:  ADDI x2, x0, 0
    //   8:  ADD  x2, x1, x2      [loop]
    //  12:  ADDI x1, x1, -1
    //  16:  BNE  x1, x0, -8   -> PC=8
    //  20:  BEQ  x1, x2, +16  -> PC=36 (would skip SW if wrongly taken)
    //  24:  LUI  x5, 1
    //  28:  SW   x2, 0(x5)       sum at 0x1000
    //  32:  ADDI x3, x0, 999
    //  36:  SW   x3, 4(x5)       sentinel at 0x1004
    //  40:  JAL  x0, 0
    // ======================================================================
    task run_P11;
        begin
            $display("\n[P11] BNE Countdown + BEQ Not-Taken Sentinel");
            $display("      Techniques: BNE exits exactly at zero, BEQ fall-through verified");
            init_mem();

            write_instr(  0, 32'h00500093); // ADDI x1, x0, 5
            write_instr(  4, 32'h00000113); // ADDI x2, x0, 0
            write_instr(  8, 32'h00208133); // ADD  x2, x1, x2
            write_instr( 12, 32'hfff08093); // ADDI x1, x1, -1
            write_instr( 16, 32'hfe009ce3); // BNE  x1, x0, -8
            write_instr( 20, 32'h00208863); // BEQ  x1, x2, +16
            write_instr( 24, 32'h000012b7); // LUI  x5, 1
            write_instr( 28, 32'h0022a023); // SW   x2, 0(x5)
            write_instr( 32, 32'h3e700193); // ADDI x3, x0, 999
            write_instr( 36, 32'h0032a223); // SW   x3, 4(x5)
            write_instr( 40, 32'h0000006f); // JAL  x0, 0

            reset_and_run(100);

            check(read_word(32'h1000), 32'd15,  "BNE loop: sum 5..1 = 15");
            check(read_word(32'h1004), 32'd999, "BEQ not-taken: sentinel 999 written");
        end
    endtask


    // ======================================================================
    // [P12]  SLTU vs SLT — 0xFFFFFFFF = -1 signed, MAX unsigned
    //
    //   x1 = 0xFFFFFFFF (-1 signed, MAX unsigned),  x2 = 0
    //
    //   SLT  x3, x1, x2  -> -1 <  0 signed   -> 1
    //   SLT  x4, x2, x1  ->  0 < -1 signed   -> 0
    //   SLTU x5, x1, x2  -> MAX <  0 unsigned -> 0
    //   SLTU x6, x2, x1  ->  0 < MAX unsigned -> 1
    //
    // Results at 0x1000..0x100C.
    // ======================================================================
    task run_P12;
        begin
            $display("\n[P12] SLTU vs SLT  (0xFFFFFFFF = -1 signed, MAX unsigned)");
            $display("      Techniques: SLT signed, SLTU unsigned, both operand orderings");
            init_mem();

            write_instr(  0, 32'hfff00093); // ADDI x1, x0, -1
            write_instr(  4, 32'h00000113); // ADDI x2, x0, 0
            write_instr(  8, 32'h0020a1b3); // SLT  x3, x1, x2
            write_instr( 12, 32'h00112233); // SLT  x4, x2, x1
            write_instr( 16, 32'h0020b2b3); // SLTU x5, x1, x2
            write_instr( 20, 32'h00113333); // SLTU x6, x2, x1
            write_instr( 24, 32'h00001537); // LUI  x10, 1
            write_instr( 28, 32'h00352023); // SW   x3,  0(x10)
            write_instr( 32, 32'h00452223); // SW   x4,  4(x10)
            write_instr( 36, 32'h00552423); // SW   x5,  8(x10)
            write_instr( 40, 32'h00652623); // SW   x6, 12(x10)
            write_instr( 44, 32'h0000006f); // JAL  x0, 0

            reset_and_run(50);

            check(read_word(32'h1000), 32'd1, "SLT  x1<x2:  -1 <  0 signed   -> 1");
            check(read_word(32'h1004), 32'd0, "SLT  x2<x1:   0 < -1 signed   -> 0");
            check(read_word(32'h1008), 32'd0, "SLTU x1<x2: MAX <  0 unsigned  -> 0");
            check(read_word(32'h100c), 32'd1, "SLTU x2<x1:   0 < MAX unsigned -> 1");
        end
    endtask


    // ======================================================================
    // Main
    // ======================================================================
    initial begin
        passed = 0;
        total  = 0;

        $display("================================================================");
        $display("  Targeted RISC-V Testbench  —  Failure-Prone Scenarios");
        $display("  Architecture: single-cycle RV32I + memory_chip 16 KB");
        $display("================================================================");

        run_P1();   // Nested-loop 2D matrix sum  (mirrors test6 bug class)
        run_P2();   // Iterative GCD
        run_P3();   // Count negatives via BGE
        run_P4();   // SRA vs SRL sign-fill + SRAI
        run_P5();   // LUI+ADDI 32-bit constant (sign-compensation)
        run_P6();   // AUIPC PC-relative address
        run_P7();   // JAL/JALR call-return
        run_P8();   // x0 write protection
        run_P9();   // SW/LW adjacent-word no-alias
        run_P10();  // 7-deep register dependency chain
        run_P11();  // BNE countdown + BEQ not-taken sentinel
        run_P12();  // SLTU vs SLT

        $display("\n================================================================");
        $display("  RESULTS: %0d / %0d passed", passed, total);
        if (passed == total)
            $display("  *** ALL TARGETED TESTS PASSED ***");
        else
            $display("  *** %0d TEST(S) FAILED — see FAIL lines above ***",
                     total - passed);
        $display("================================================================\n");

        $finish;
    end

    initial begin
        #500000;
        $display("[TIMEOUT] Simulation exceeded 500 us");
        $finish;
    end

endmodule
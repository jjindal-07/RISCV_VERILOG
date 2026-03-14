//==============================================================================
// Adversarial RISC-V Testbench — CORRECTED v2
//
// Fixes applied vs v1:
//
//  [D3]  SB/LB address collision: SW x3,0(x0) was overwriting mem[1] where
//        0x7F was stored. Fixed by separating byte test addresses — 0xFF at
//        addr 0, 0x7F at addr 4, all result SWs at addr 8+ (no overlap).
//
//  [E1-E3] Register pollution: register_file has no rst input; regs persist
//        between test groups. Fixed by pre-zeroing every register that will
//        be checked at the start of each group (ADDI xN, x0, 0).
//
//  [E6]  Wrong BLTU encoding: 0x00106463 decoded to BLTU x0,x1 (rs1=x0
//        instead of x2), making 0<3 always TRUE -> always branching. Fixed
//        to 0x00116463 = BLTU x2,x1 (rs1=x2=5, rs2=x1=3 -> 5<3 = FALSE).
//
//  [F2]  Register pollution on x2: x2 held stale value from Group E, making
//        "SW x2,4(x0) exp 0" fail. Fixed by inserting ADDI x2,x0,0 before
//        the JALR sequence and adjusting the jump target address accordingly.
//
//  [I5]  Wrong SLTI encoding: 0x00012313 decoded to SLTI x6,x2,0 (rs1=x2=1)
//        instead of SLTI x6,x1,0. Fixed to 0x0000A313 (rs1=x1).
//==============================================================================
`timescale 1ns/1ps

module test_adversarial;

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

    integer passed_tests;
    integer total_tests;
    integer passed, total;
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
    // funct3 tapped internally for SB/SH/SW width selection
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
    task init_imem;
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


    //------------------------------------------------------------------
    // Infrastructure
    //------------------------------------------------------------------
    task init_mem;
        begin
            for (i = 0; i < 1024; i = i + 1)
                write_instr((i)*4, 32'h00000013);  // NOP
        end
    endtask

    task reset_run;
        input integer cycles;
        integer j;
        begin
            rst = 1; #20; rst = 0;
            for (j = 0; j < cycles; j = j + 1)
                @(posedge clk);
        end
    endtask

    task check;
        input [31:0] got;
        input [31:0] exp;
        input [8*48:1] desc;
        begin
            total = total + 1;
            if (got === exp) begin
                $display("    PASS  %0s", desc);
                passed = passed + 1;
            end else begin
                $display("    FAIL  %0s | got=0x%08h  exp=0x%08h", desc, got, exp);
            end
        end
    endtask

    //==================================================================
    // GROUP A — Arithmetic boundary & overflow
    //==================================================================
    task run_A;
        begin
            $display("\n[A] Arithmetic Boundary & Overflow");
            init_mem();

            write_instr(  0, 32'h80000093); // ADDI x1, x0, -2048
            write_instr(  4, 32'h7FF00113); // ADDI x2, x0, 2047
            write_instr(  8, 32'h002081B3); // ADD  x3, x1, x2   -> -1
            write_instr( 12, 32'h00302023); // SW   x3, 0(x0)

            write_instr( 16, 32'hFFF00213); // ADDI x4, x0, -1   -> 0xFFFFFFFF
            write_instr( 20, 32'h00100293); // ADDI x5, x0, 1
            write_instr( 24, 32'h00520333); // ADD  x6, x4, x5   -> 0  (wraps)
            write_instr( 28, 32'h00602223); // SW   x6, 4(x0)

            write_instr( 32, 32'h400003B3); // SUB  x7, x0, x0   -> 0
            write_instr( 36, 32'h00702423); // SW   x7, 8(x0)

            write_instr( 40, 32'h00300413); // ADDI x8, x0, 3
            write_instr( 44, 32'h00500493); // ADDI x9, x0, 5
            write_instr( 48, 32'h40940533); // SUB  x10, x8, x9  -> -2 = 0xFFFFFFFE
            write_instr( 52, 32'h00A02623); // SW   x10, 12(x0)

            write_instr( 56, 32'h0000006F); // HALT

            reset_run(25);

            check(read_word(0),  32'hFFFFFFFF, "ADD: -2048+2047 = -1");
            check(read_word(4),  32'h00000000, "ADD: 0xFFFFFFFF+1 wraps to 0");
            check(read_word(8),  32'h00000000, "SUB: 0-0 = 0");
            check(read_word(12), 32'hFFFFFFFE, "SUB: 3-5 = -2 = 0xFFFFFFFE");
        end
    endtask

    //==================================================================
    // GROUP B — LUI / AUIPC
    //==================================================================
    task run_B;
        begin
            $display("\n[B] LUI and AUIPC");
            init_mem();

            // LUI x1, 1  -> x1 = 0x00001000
            write_instr(  0, 32'h000010B7); // LUI   x1, 1
            write_instr(  4, 32'h00102023); // SW    x1, 0(x0)    exp 0x1000

            // AUIPC at PC=8: x2 = 8 + 0x1000 = 0x1008
            write_instr(  8, 32'h00001117); // AUIPC x2, 1        PC=8
            write_instr( 12, 32'h00202223); // SW    x2, 4(x0)    exp 0x1008

            // LUI with all-ones upper: 0xFFFFF000
            write_instr( 16, 32'hFFFFF1B7); // LUI   x3, 0xFFFFF
            write_instr( 20, 32'h00302423); // SW    x3, 8(x0)    exp 0xFFFFF000

            // LUI 0 -> 0
            write_instr( 24, 32'h00000237); // LUI   x4, 0
            write_instr( 28, 32'h00402623); // SW    x4, 12(x0)   exp 0

            write_instr( 32, 32'h0000006F); // HALT

            reset_run(20);

            check(read_word(0),  32'h00001000, "LUI x1,1 -> 0x1000");
            check(read_word(4),  32'h00001008, "AUIPC at PC=8: 8+0x1000=0x1008");
            check(read_word(8),  32'hFFFFF000, "LUI 0xFFFFF -> 0xFFFFF000");
            check(read_word(12), 32'h00000000, "LUI 0 -> 0");
        end
    endtask

    //==================================================================
    // GROUP C — Shift edge cases
    //==================================================================
    task run_C;
        begin
            $display("\n[C] Shift Edge Cases (by 31, SRA sign fill, SRAI vs SRLI)");
            init_mem();

            write_instr(  0, 32'hFFF00093); // ADDI x1, x0, -1   -> 0xFFFFFFFF
            write_instr(  4, 32'h01F00113); // ADDI x2, x0, 31

            write_instr(  8, 32'h0020D1B3); // SRL  x3, x1, x2   -> 1   (logical)
            write_instr( 12, 32'h00302023); // SW   x3, 0(x0)

            write_instr( 16, 32'h4020D233); // SRA  x4, x1, x2   -> 0xFFFFFFFF  (arith)
            write_instr( 20, 32'h00402223); // SW   x4, 4(x0)

            write_instr( 24, 32'h002092B3); // SLL  x5, x1, x2   -> 0x80000000
            write_instr( 28, 32'h00502423); // SW   x5, 8(x0)

            write_instr( 32, 32'h4010D313); // SRAI x6, x1, 1    -> 0xFFFFFFFF  (arith imm)
            write_instr( 36, 32'h00602623); // SW   x6, 12(x0)

            write_instr( 40, 32'h0010D393); // SRLI x7, x1, 1    -> 0x7FFFFFFF  (logical imm)
            write_instr( 44, 32'h00702823); // SW   x7, 16(x0)

            write_instr( 48, 32'h00109413); // SLLI x8, x1, 1    -> 0xFFFFFFFE
            write_instr( 52, 32'h00802A23); // SW   x8, 20(x0)

            write_instr( 56, 32'h0000D4B3); // SRL  x9, x1, x0   -> 0xFFFFFFFF  (shift by 0)
            write_instr( 60, 32'h00902C23); // SW   x9, 24(x0)

            write_instr( 64, 32'h0000006F); // HALT

            reset_run(30);

            check(read_word(0),  32'h00000001, "SRL  0xFFFFFFFF>>31 = 1");
            check(read_word(4),  32'hFFFFFFFF, "SRA  0xFFFFFFFF>>31 = -1 (sign-fill)");
            check(read_word(8),  32'h80000000, "SLL  0xFFFFFFFF<<31 = 0x80000000");
            check(read_word(12), 32'hFFFFFFFF, "SRAI -1>>1 = -1 (arithmetic)");
            check(read_word(16), 32'h7FFFFFFF, "SRLI 0xFFFFFFFF>>1 = 0x7FFFFFFF");
            check(read_word(20), 32'hFFFFFFFE, "SLLI 0xFFFFFFFF<<1 = 0xFFFFFFFE");
            check(read_word(24), 32'hFFFFFFFF, "SRL  by 0 = unchanged");
        end
    endtask

    //==================================================================
    // GROUP D — Load sign/zero extension  [FIXED: no address overlaps]
    //==================================================================
    task run_D;
        begin
            $display("\n[D] Load Sign/Zero Extension (LB, LBU, LH, LHU)");
            init_mem();

            // --- Byte tests ---
            // Store 0xFF at addr 0, 0x7F at addr 4 (4 bytes apart -> no SW overlap)
            write_instr(  0, 32'h0FF00093); // ADDI x1, x0, 255   -> 0xFF
            write_instr(  4, 32'h00100023); // SB   x1, 0(x0)      mem[0]=0xFF
            write_instr(  8, 32'h07F00113); // ADDI x2, x0, 127   -> 0x7F
            write_instr( 12, 32'h00200223); // SB   x2, 4(x0)      mem[4]=0x7F  (FIX: was addr 1)

            // LB 0xFF: sign-extend -> 0xFFFFFFFF (-1)
            write_instr( 16, 32'h00000183); // LB   x3, 0(x0)
            write_instr( 20, 32'h00302423); // SW   x3, 8(x0)      exp 0xFFFFFFFF (FIX: addr 8)

            // LBU 0xFF: zero-extend -> 255
            write_instr( 24, 32'h00004203); // LBU  x4, 0(x0)
            write_instr( 28, 32'h00402623); // SW   x4, 12(x0)     exp 255

            // LB 0x7F: sign-extend -> +127  (positive, no sign change)
            write_instr( 32, 32'h00400283); // LB   x5, 4(x0)      (FIX: was addr 1, now addr 4)
            write_instr( 36, 32'h00502823); // SW   x5, 16(x0)     exp 127

            // --- Halfword tests ---
            // Store 0xFFFF at addr 20 via SH
            write_instr( 40, 32'hFFF00313); // ADDI x6, x0, -1    -> 0xFFFFFFFF
            write_instr( 44, 32'h00601A23); // SH   x6, 20(x0)    mem[20..21]=0xFFFF

            // LH 0xFFFF: sign-extend -> 0xFFFFFFFF (-1)
            write_instr( 48, 32'h01401383); // LH   x7, 20(x0)
            write_instr( 52, 32'h00702C23); // SW   x7, 24(x0)    exp 0xFFFFFFFF

            // LHU 0xFFFF: zero-extend -> 65535
            write_instr( 56, 32'h01405403); // LHU  x8, 20(x0)
            write_instr( 60, 32'h00802E23); // SW   x8, 28(x0)    exp 65535

            // Store 0x7FFF at addr 32 (positive halfword, no sign change)
            write_instr( 64, 32'h7FF00493); // ADDI x9, x0, 2047   -> 0x7FF
            write_instr( 68, 32'h00449493); // SLLI x9, x9, 4      -> 0x7FF0
            write_instr( 72, 32'h00F4E493); // ORI  x9, x9, 15     -> 0x7FFF
            write_instr( 76, 32'h02901023); // SH   x9, 32(x0)    mem[32..33]=0x7FFF

            // LH 0x7FFF: -> +32767
            write_instr( 80, 32'h02001503); // LH   x10, 32(x0)
            write_instr( 84, 32'h02A02223); // SW   x10, 36(x0)   exp 32767

            write_instr( 88, 32'h0000006F); // HALT

            reset_run(35);

            check(read_word(8),  32'hFFFFFFFF, "LB  0xFF -> sign-ext -1");
            check(read_word(12), 32'h000000FF, "LBU 0xFF -> zero-ext 255");
            check(read_word(16), 32'h0000007F, "LB  0x7F -> +127 (no sign change)");  // FIX
            check(read_word(24), 32'hFFFFFFFF, "LH  0xFFFF -> sign-ext -1");
            check(read_word(28), 32'h0000FFFF, "LHU 0xFFFF -> zero-ext 65535");
            check(read_word(36), 32'h00007FFF, "LH  0x7FFF -> +32767 (no sign change)");
        end
    endtask

    //==================================================================
    // GROUP E — BGE / BLTU / BGEU  [FIXED: pre-zero regs + correct encodings]
    //==================================================================
    task run_E;
        begin
            $display("\n[E] BGE / BLTU / BGEU (signed vs unsigned branches)");

            // --- Sub-test 1: all three taken ---
            // x1=-1=0xFFFFFFFF (negative signed, max unsigned)
            // x2=1
            // BGE  x2,x1: signed  1>=-1  = TRUE  -> taken
            // BLTU x2,x1: unsigned 1<0xFFFF = TRUE  -> taken
            // BGEU x1,x2: unsigned 0xFFFF>=1 = TRUE  -> taken
            init_mem();

            // FIX: pre-zero x3, x4, x5 so register pollution cannot fake a pass
            write_instr(  0, 32'h00000193); // ADDI x3, x0, 0
            write_instr(  4, 32'h00000213); // ADDI x4, x0, 0
            write_instr(  8, 32'h00000293); // ADDI x5, x0, 0
            write_instr( 12, 32'hFFF00093); // ADDI x1, x0, -1
            write_instr( 16, 32'h00100113); // ADDI x2, x0, 1

            // BGE x2,x1,+8 at PC=20: taken -> skip imem[6], land imem[7]
            write_instr( 20, 32'h00115463); // BGE  x2, x1, +8   signed: 1>=-1 taken
            write_instr( 24, 32'h06300193); // ADDI x3, x0, 99   SKIPPED
            write_instr( 28, 32'h00000013); // NOP

            // BLTU x2,x1,+8 at PC=32: taken -> skip imem[9], land imem[10]
            write_instr( 32, 32'h00116463); // BLTU x2, x1, +8   unsigned: 1<0xFFFF taken
                                     //   (FIX: was 0x00106463 = BLTU x0,x1)
            write_instr( 36, 32'h06300213); // ADDI x4, x0, 99   SKIPPED
            write_instr( 40, 32'h00000013); // NOP

            // BGEU x1,x2,+8 at PC=44: taken -> skip imem[12], land imem[13]
            write_instr( 44, 32'h0020F463); // BGEU x1, x2, +8   unsigned: 0xFFFF>=1 taken
            write_instr( 48, 32'h06300293); // ADDI x5, x0, 99   SKIPPED
            write_instr( 52, 32'h00000013); // NOP

            // Sentinel: prove execution reached here
            write_instr( 56, 32'h02A00313); // ADDI x6, x0, 42
            write_instr( 60, 32'h00302023); // SW   x3, 0(x0)    exp 0 (never written)
            write_instr( 64, 32'h00402223); // SW   x4, 4(x0)    exp 0
            write_instr( 68, 32'h00502423); // SW   x5, 8(x0)    exp 0
            write_instr( 72, 32'h00602623); // SW   x6, 12(x0)   exp 42
            write_instr( 76, 32'h0000006F); // HALT

            reset_run(35);

            check(read_word(0),  32'h00000000, "BGE  taken: x3 not written (exp 0)");
            check(read_word(4),  32'h00000000, "BLTU taken: x4 not written (exp 0)");
            check(read_word(8),  32'h00000000, "BGEU taken: x5 not written (exp 0)");
            check(read_word(12), 32'h0000002A, "Sentinel: execution continued (exp 42)");

            // --- Sub-test 2: all three NOT taken ---
            // x1=3, x2=5
            // BGE  x1,x2: signed  3>=5  = FALSE -> fall through
            // BLTU x2,x1: unsigned 5<3  = FALSE -> fall through
            // BGEU x1,x2: unsigned 3>=5 = FALSE -> fall through
            $display("  [E5-E7] BGE/BLTU/BGEU not-taken (fall-through)");
            init_mem();

            write_instr(  0, 32'h00300093); // ADDI x1, x0, 3
            write_instr(  4, 32'h00500113); // ADDI x2, x0, 5

            // BGE x1,x2,+8: 3>=5 signed? NO -> fall through -> imem[3]
            write_instr(  8, 32'h0020D463); // BGE  x1, x2, +8   (rs1=x1=3, rs2=x2=5)
            write_instr( 12, 32'h04D00193); // ADDI x3, x0, 77   must execute
            write_instr( 16, 32'h00302023); // SW   x3, 0(x0)

            // BLTU x2,x1,+8: 5<3 unsigned? NO -> fall through -> imem[6]
            write_instr( 20, 32'h00116463); // BLTU x2, x1, +8   (rs1=x2=5, rs2=x1=3)  FIX
            write_instr( 24, 32'h03700213); // ADDI x4, x0, 55   must execute
            write_instr( 28, 32'h00402223); // SW   x4, 4(x0)

            // BGEU x1,x2,+8: 3>=5 unsigned? NO -> fall through -> imem[9]
            write_instr( 32, 32'h0020F463); // BGEU x1, x2, +8  (rs1=x1=3, rs2=x2=5)
            write_instr( 36, 32'h02100293); // ADDI x5, x0, 33   must execute
            write_instr( 40, 32'h00502423); // SW   x5, 8(x0)

            write_instr( 44, 32'h0000006F); // HALT

            reset_run(25);

            check(read_word(0), 32'h0000004D, "BGE  not taken: x3=77 written");
            check(read_word(4), 32'h00000037, "BLTU not taken: x4=55 written");  // FIX
            check(read_word(8), 32'h00000021, "BGEU not taken: x5=33 written");
        end
    endtask

    //==================================================================
    // GROUP F — JALR LSB clearing  [FIXED: pre-zero x2, adjusted target]
    //==================================================================
    task run_F;
        begin
            $display("\n[F] JALR LSB Clearing (PC = (rs1+imm) & ~1)");
            init_mem();

            // FIX: pre-zero x2 so we can reliably test it was not written
            // x1=17 (odd). JALR x0,x1,0 -> PC=(17)&~1=16 -> imem[4]
            // imem[3]=ADDI x2,x0,99 is SKIPPED (at PC=12, between JALR and target)
            write_instr(  0, 32'h00000113); // ADDI x2, x0, 0    FIX: pre-zero x2
            write_instr(  4, 32'h01100093); // ADDI x1, x0, 17   (odd byte address)
            write_instr(  8, 32'h00008067); // JALR x0, x1, 0    PC=(17)&~1=16 -> imem[4]
            write_instr( 12, 32'h06300113); // ADDI x2, x0, 99   SKIPPED
            write_instr( 16, 32'h02A00193); // ADDI x3, x0, 42   executes
            write_instr( 20, 32'h00302023); // SW   x3, 0(x0)    exp 42
            write_instr( 24, 32'h00202223); // SW   x2, 4(x0)    exp 0 (ADDI x2,99 skipped)
            write_instr( 28, 32'h0000006F); // HALT

            reset_run(20);

            check(read_word(0), 32'h0000002A, "JALR: LSB cleared, PC=16, x3=42");
            check(read_word(4), 32'h00000000, "JALR: imem[3] skipped, x2=0 (pre-zeroed)");  // FIX

            // JALR with negative immediate
            $display("  [F3] JALR with negative offset");
            init_mem();

            write_instr(  0, 32'h00F00093); // ADDI x1, x0, 15
            write_instr(  4, 32'hFFE08067); // JALR x0, x1, -2   (15-2)&~1=12=imem[3]
            write_instr(  8, 32'h06300113); // ADDI x2, x0, 99   SKIPPED
            write_instr( 12, 32'h05500193); // ADDI x3, x0, 85   executes
            write_instr( 16, 32'h00302023); // SW   x3, 0(x0)    exp 85
            write_instr( 20, 32'h0000006F); // HALT

            reset_run(20);
            check(read_word(0), 32'h00000055, "JALR neg imm: (15-2)&~1=12, x3=85");
        end
    endtask

    //==================================================================
    // GROUP G — JAL return address
    //==================================================================
    task run_G;
        begin
            $display("\n[G] JAL Return Address (rd = PC+4)");
            init_mem();

            write_instr(  0, 32'h008000EF); // JAL  x1, +8   x1=0+4=4, PC->8
            write_instr(  4, 32'h06300113); // ADDI x2, x0, 99   SKIPPED
            write_instr(  8, 32'h00102023); // SW   x1, 0(x0)    exp 4
            write_instr( 12, 32'h04D00193); // ADDI x3, x0, 77
            write_instr( 16, 32'h00302223); // SW   x3, 4(x0)    exp 77
            write_instr( 20, 32'h0000006F); // HALT

            reset_run(20);

            check(read_word(0), 32'h00000004, "JAL: rd=PC+4=4 saved correctly");
            check(read_word(4), 32'h0000004D, "JAL: execution continues after jump");

            $display("  [G3] JALR return address");
            init_mem();

            write_instr(  0, 32'h01000093); // ADDI x1, x0, 16   (jump to imem[4])
            write_instr(  4, 32'h000082E7); // JALR x5, x1, 0    x5=PC+4=8, PC->16
            write_instr(  8, 32'h06300113); // SKIPPED
            write_instr( 12, 32'h06300193); // SKIPPED
            write_instr( 16, 32'h00502023); // SW   x5, 0(x0)    exp 8
            write_instr( 20, 32'h0000006F); // HALT

            reset_run(20);
            check(read_word(0), 32'h00000008, "JALR: rd=PC+4=8 saved correctly");
        end
    endtask

    //==================================================================
    // GROUP H — Store-then-load read-after-write
    //==================================================================
    task run_H;
        begin
            $display("\n[H] Store-then-Load Read-After-Write");
            init_mem();

            write_instr(  0, 32'h0AB00093); // ADDI x1, x0, 0xAB
            write_instr(  4, 32'h00102023); // SW   x1, 0(x0)
            write_instr(  8, 32'h00002103); // LW   x2, 0(x0)
            write_instr( 12, 32'h00202223); // SW   x2, 4(x0)    exp 0xAB

            write_instr( 16, 32'h05500193); // ADDI x3, x0, 0x55
            write_instr( 20, 32'h00302023); // SW   x3, 0(x0)    overwrite
            write_instr( 24, 32'h00002203); // LW   x4, 0(x0)
            write_instr( 28, 32'h00402423); // SW   x4, 8(x0)    exp 0x55

            write_instr( 32, 32'hFFF00293); // ADDI x5, x0, -1
            write_instr( 36, 32'h00500823); // SB   x5, 16(x0)  mem[16]=0xFF
            write_instr( 40, 32'h01004303); // LBU  x6, 16(x0)
            write_instr( 44, 32'h00602A23); // SW   x6, 20(x0)  exp 255

            write_instr( 48, 32'h0000006F); // HALT

            reset_run(25);

            check(read_word(4),  32'h000000AB, "SW+LW: read 0xAB after write");
            check(read_word(8),  32'h00000055, "SW+LW: overwrite 0x55 seen by LW");
            check(read_word(20), 32'h000000FF, "SB+LBU: 0xFF zero-extended = 255");
        end
    endtask

    //==================================================================
    // GROUP I — SLT / SLTU signed vs unsigned boundary  [FIXED: SLTI encoding]
    //==================================================================
    task run_I;
        begin
            $display("\n[I] SLT vs SLTU: -1 is negative signed but max unsigned");
            init_mem();

            write_instr(  0, 32'hFFF00093); // ADDI x1, x0, -1   -> 0xFFFFFFFF

            // SLT  x2, x1, x0: -1 < 0 signed?    YES -> 1
            write_instr(  4, 32'h0000A133); // SLT  x2, x1, x0
            // SLTU x3, x1, x0: 0xFFFF < 0 unsigned? NO -> 0
            write_instr(  8, 32'h0000B1B3); // SLTU x3, x1, x0
            // SLT  x4, x0, x1: 0 < -1 signed?    NO -> 0
            write_instr( 12, 32'h00102233); // SLT  x4, x0, x1
            // SLTU x5, x0, x1: 0 < 0xFFFF unsigned? YES -> 1
            write_instr( 16, 32'h001032B3); // SLTU x5, x0, x1

            // SLTI x6, x1, 0: -1 < 0 signed? YES -> 1
            // FIX: was 0x00012313 (rs1=x2), correct is 0x0000A313 (rs1=x1)
            write_instr( 20, 32'h0000A313); // SLTI  x6, x1, 0

            // SLTIU x7, x0, 1: 0 < 1 unsigned? YES -> 1
            write_instr( 24, 32'h00103393); // SLTIU x7, x0, 1

            write_instr( 28, 32'h00202023); // SW x2, 0(x0)    exp 1
            write_instr( 32, 32'h00302223); // SW x3, 4(x0)    exp 0
            write_instr( 36, 32'h00402423); // SW x4, 8(x0)    exp 0
            write_instr( 40, 32'h00502623); // SW x5, 12(x0)   exp 1
            write_instr( 44, 32'h00602823); // SW x6, 16(x0)   exp 1
            write_instr( 48, 32'h00702A23); // SW x7, 20(x0)   exp 1
            write_instr( 52, 32'h0000006F); // HALT

            reset_run(25);

            check(read_word(0),  32'h00000001, "SLT  x1<x0: -1<0 signed -> 1");
            check(read_word(4),  32'h00000000, "SLTU x1<x0: 0xFFFF<0 unsigned -> 0");
            check(read_word(8),  32'h00000000, "SLT  x0<x1: 0<-1 signed -> 0");
            check(read_word(12), 32'h00000001, "SLTU x0<x1: 0<0xFFFF unsigned -> 1");
            check(read_word(16), 32'h00000001, "SLTI  x1,0: -1<0 signed -> 1");  // FIX
            check(read_word(20), 32'h00000001, "SLTIU x0,1: 0<1 unsigned -> 1");
        end
    endtask

    //==================================================================
    // GROUP J — Branch NOT taken (fall-through)
    //==================================================================
    task run_J;
        begin
            $display("\n[J] Branch NOT Taken (fall-through correctness)");
            init_mem();

            write_instr(  0, 32'h00500093); // ADDI x1, x0, 5
            write_instr(  4, 32'h00300113); // ADDI x2, x0, 3

            // BEQ x1,x2: 5==3? NO -> fall through
            write_instr(  8, 32'h00208463); // BEQ  x1, x2, +8
            write_instr( 12, 32'h04D00193); // ADDI x3, x0, 77   must execute
            write_instr( 16, 32'h00302023); // SW   x3, 0(x0)

            // BNE x1,x1: 5!=5? NO -> fall through
            write_instr( 20, 32'h00109463); // BNE  x1, x1, +8
            write_instr( 24, 32'h03700213); // ADDI x4, x0, 55   must execute
            write_instr( 28, 32'h00402223); // SW   x4, 4(x0)

            // BLT x2,x0: 3<0 signed? NO -> fall through
            write_instr( 32, 32'h00014463); // BLT  x2, x0, +8
            write_instr( 36, 32'h02100293); // ADDI x5, x0, 33   must execute
            write_instr( 40, 32'h00502423); // SW   x5, 8(x0)

            // BGE x2,x1: 3>=5 signed? NO -> fall through
            write_instr( 44, 32'h00115463); // BGE  x2, x1, +8   (rs1=x2=3, rs2=x1=5)
            write_instr( 48, 32'h01900313); // ADDI x6, x0, 25   must execute
            write_instr( 52, 32'h00602623); // SW   x6, 12(x0)

            write_instr( 56, 32'h0000006F); // HALT

            reset_run(25);

            check(read_word(0),  32'h0000004D, "BEQ  5==3: NOT taken, x3=77");
            check(read_word(4),  32'h00000037, "BNE  5!=5: NOT taken, x4=55");
            check(read_word(8),  32'h00000021, "BLT  3<0:  NOT taken, x5=33");
            check(read_word(12), 32'h00000019, "BGE  3>=5: NOT taken, x6=25");
        end
    endtask

    //==================================================================
    // GROUP K — XORI -1 (bitwise NOT)
    //==================================================================
    task run_K;
        begin
            $display("\n[K] XORI with -1 Immediate (Bitwise NOT)");
            init_mem();

            write_instr(  0, 32'h00500093); // ADDI x1, x0, 5
            write_instr(  4, 32'hFFF0C113); // XORI x2, x1, -1   -> ~5 = 0xFFFFFFFA
            write_instr(  8, 32'h00202023); // SW   x2, 0(x0)    exp 0xFFFFFFFA

            write_instr( 12, 32'h00000093); // ADDI x1, x0, 0
            write_instr( 16, 32'hFFF0C113); // XORI x2, x1, -1   -> ~0 = 0xFFFFFFFF
            write_instr( 20, 32'h00202223); // SW   x2, 4(x0)    exp 0xFFFFFFFF

            write_instr( 24, 32'hFFF00093); // ADDI x1, x0, -1
            write_instr( 28, 32'hFFF0C113); // XORI x2, x1, -1   -> ~(-1) = 0
            write_instr( 32, 32'h00202423); // SW   x2, 8(x0)    exp 0

            write_instr( 36, 32'h0000006F); // HALT

            reset_run(20);

            check(read_word(0), 32'hFFFFFFFA, "XORI 5,-1 = ~5 = 0xFFFFFFFA");
            check(read_word(4), 32'hFFFFFFFF, "XORI 0,-1 = ~0 = 0xFFFFFFFF");
            check(read_word(8), 32'h00000000, "XORI -1,-1 = ~(-1) = 0");
        end
    endtask

    //==================================================================
    // GROUP L — AUIPC uses current PC (not hardwired 0)
    //==================================================================
    task run_L;
        begin
            $display("\n[L] AUIPC Uses Correct Current PC");
            init_mem();

            write_instr(  0, 32'h00001097); // AUIPC x1, 1   PC=0  -> x1=0x1000
            write_instr(  4, 32'h00102023); // SW    x1, 0(x0)     exp 0x1000

            write_instr(  8, 32'h00001117); // AUIPC x2, 1   PC=8  -> x2=0x1008
            write_instr( 12, 32'h00202223); // SW    x2, 4(x0)     exp 0x1008

            write_instr( 16, 32'h00000197); // AUIPC x3, 0   PC=16 -> x3=16=0x10
            write_instr( 20, 32'h00302423); // SW    x3, 8(x0)     exp 16

            write_instr( 24, 32'h0000006F); // HALT

            reset_run(20);

            check(read_word(0), 32'h00001000, "AUIPC at PC=0:  0+0x1000=0x1000");
            check(read_word(4), 32'h00001008, "AUIPC at PC=8:  8+0x1000=0x1008");
            check(read_word(8), 32'h00000010, "AUIPC at PC=16: 16+0=16");
        end
    endtask

    //==================================================================
    // GROUP M — Fibonacci stress test
    //==================================================================
    task run_M;
        begin
            $display("\n[M] Fibonacci Stress (fib(8)=21, multi-cycle loop)");
            init_mem();

            // fib(8)=21: loop 8 times: temp=a+b; a=b; b=temp; n--
            write_instr(  0, 32'h00800093); // ADDI x1, x0, 8    n=8
            write_instr(  4, 32'h00000113); // ADDI x2, x0, 0    a=0
            write_instr(  8, 32'h00100193); // ADDI x3, x0, 1    b=1
            // loop at PC=12:
            write_instr( 12, 32'h00008C63); // BEQ  x1, x0, +24  if n==0 done (PC=36)
            write_instr( 16, 32'h00310233); // ADD  x4, x2, x3   temp=a+b
            write_instr( 20, 32'h00018113); // ADDI x2, x3, 0    a=b
            write_instr( 24, 32'h00020193); // ADDI x3, x4, 0    b=temp
            write_instr( 28, 32'hFFF08093); // ADDI x1, x1, -1   n--
            write_instr( 32, 32'hFEDFF06F); // JAL  x0, -20      goto loop (PC=32->12)
            // done at PC=36:
            write_instr( 36, 32'h00202023); // SW   x2, 0(x0)    exp 21
            write_instr( 40, 32'h0000006F); // HALT

            reset_run(120);
            check(read_word(0), 32'h00000015, "Fibonacci fib(8)=21");

            $display("  [M2] fib(1)=1");
            init_mem();

            write_instr(  0, 32'h00100093); // ADDI x1, x0, 1    n=1
            write_instr(  4, 32'h00000113); // ADDI x2, x0, 0    a=0
            write_instr(  8, 32'h00100193); // ADDI x3, x0, 1    b=1
            write_instr( 12, 32'h00008C63); // BEQ  x1, x0, +24
            write_instr( 16, 32'h00310233); // ADD  x4, x2, x3
            write_instr( 20, 32'h00018113); // ADDI x2, x3, 0
            write_instr( 24, 32'h00020193); // ADDI x3, x4, 0
            write_instr( 28, 32'hFFF08093); // ADDI x1, x1, -1
            write_instr( 32, 32'hFEDFF06F); // JAL  x0, -20
            write_instr( 36, 32'h00202023); // SW   x2, 0(x0)
            write_instr( 40, 32'h0000006F);

            reset_run(30);
            check(read_word(0), 32'h00000001, "Fibonacci fib(1)=1");
        end
    endtask

    //==================================================================
    // MAIN
    //==================================================================
    initial begin
        $display("============================================================");
        $display("  Adversarial RISC-V Testbench  (corrected v2)");
        $display("  Fixes: D addr-overlap, E reg-pollution + BLTU encoding,");
        $display("         F reg-pollution, I SLTI encoding");
        $display("============================================================");

        passed = 0; total = 0; rst = 1;

        run_A();
        run_B();
        run_C();
        run_D();
        run_E();
        run_F();
        run_G();
        run_H();
        run_I();
        run_J();
        run_K();
        run_L();
        run_M();

        $display("\n============================================================");
        $display("  RESULT: %0d / %0d tests passed", passed, total);
        if (passed == total)
            $display("  *** ALL ADVERSARIAL TESTS PASSED ***");
        else
            $display("  *** %0d TEST(S) FAILED ***", total - passed);
        $display("============================================================\n");
        $finish;
    end

    initial begin #500000; $display("\n[TIMEOUT]"); $finish; end

endmodule
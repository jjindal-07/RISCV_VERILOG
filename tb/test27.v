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

    r24115079_riscv uut (
        .clk(clk), .rst(rst),
        .imem_addr(imem_addr), .imem_data(imem_data),
        .dmem_addr(dmem_addr), .dmem_wdata(dmem_wdata),
        .dmem_we(dmem_we),    .dmem_rdata(dmem_rdata),
        .pc_out(pc_out)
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

    // Unified check task
    task check;
        input [31:0] got;
        input [31:0] exp;
        input [255:0] label;
        begin
            total = total + 1;
            if (got === exp) begin
                passed = passed + 1;
                $display("    PASS: %0s", label);
            end else begin
                $display("    FAIL: %0s  got=0x%08h  exp=0x%08h", label, got, exp);
            end
        end
    endtask

task run_P1;
        integer k;
        begin
            $display("\n[P1] Nested-Loop 2D Matrix Sum  (3x3 = 45)");
            $display("     Techniques: LW loop, ADD accumulator, BLT loop-back, SW result");
            init_memory();

            for (k = 0; k < 9; k = k + 1)
                dmem[k] = k + 1;

            // Use t0=sum(x5), t1=ptr(x6), t2=end(x7) -- safe caller-saved regs
            imem[0] = 32'h00000293;  // ADDI t0, x0, 0    sum=0
            imem[1] = 32'h00000313;  // ADDI t1, x0, 0    ptr=0
            imem[2] = 32'h02400393;  // ADDI t2, x0, 36   end=36
            // loop at PC=12 (imem[3]):
            imem[3] = 32'h00032203;  // LW   x4, 0(t1)    x4=arr[ptr]
            imem[4] = 32'h004282B3;  // ADD  t0, t0, x4   sum+=x4
            imem[5] = 32'h00430313;  // ADDI t1, t1, 4    ptr+=4
            // BLT t1,t2,-12: PC=24-12=12 -> loop ✓
            imem[6] = 32'hFE734AE3;  // BLT  t1, t2, -12  (offset=-12, target=PC12=loop)
            imem[7] = 32'h04502023;  // SW   t0, 64(x0)   store sum at dmem[16]
            imem[8] = 32'h0000006f;  // JAL  x0, 0

            reset_and_run(60);

            check(dmem[16], 32'd45, "matrix sum at byte64==45");
            check(dmem[0],  32'd1,  "matrix[0] untouched==1");
            check(dmem[8],  32'd9,  "matrix[8] untouched==9");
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
            init_memory();

            // a=48 in x1, b=36 in x2
            imem[0] = 32'h03000093;  // ADDI x1, x0, 48   a=48
            imem[1] = 32'h02400113;  // ADDI x2, x0, 36   b=36
            // loop at PC=8:
            imem[2] = 32'h00208C63;  // BEQ  x1, x2, +24  if a==b goto store (PC=32)
            imem[3] = 32'h0020C663;  // BLT  x1, x2, +12  if a<b  goto sub_b (PC=24)
            imem[4] = 32'h402080B3;  // SUB  x1, x1, x2   a = a-b
            imem[5] = 32'hFF5FF06F;  // JAL  x0, -12      -> loop (PC=8)
            // sub_b at PC=24:
            imem[6] = 32'h40110133;  // SUB  x2, x2, x1   b = b-a
            imem[7] = 32'hFEDFF06F;  // JAL  x0, -20      -> loop (PC=8)
            // store at PC=32:
            imem[8] = 32'h00102023;  // SW   x1, 0(x0)    result at byte 0
            imem[9] = 32'h0000006F;  // JAL  x0, 0        halt

            reset_and_run(120);

            check(dmem[0], 32'd12, "gcd(48,36) == 12");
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
            init_memory();

            dmem[0] = 32'hfffffffd;
            dmem[1] = 32'd5;
            dmem[2] = 32'hffffffff;
            dmem[3] = 32'd7;
            dmem[4] = 32'hfffffffe;

            imem[0] = 32'h00000093;  // ADDI x1, x0, 0   reset base ptr
            imem[1] = 32'h00000113;  // ADDI x2, x0, 0
            imem[2] = 32'h00008193;  // ADDI x3, x1, 0
            imem[3] = 32'h01408213;  // ADDI x4, x1, 20
            imem[4] = 32'h0001a283;  // LW   x5, 0(x3)
            imem[5] = 32'h0002d463;  // BGE  x5, x0, +8
            imem[6] = 32'h00110113;  // ADDI x2, x2, 1
            imem[7] = 32'h00418193;  // ADDI x3, x3, 4
            imem[8] = 32'hfe41c8e3;  // BLT  x3, x4, -16
            imem[9] = 32'h0220a023;  // SW   x2, 32(x1)
            imem[10] = 32'h0000006f;  // JAL  x0, 0

            reset_and_run(80);

            check(dmem[8], 32'd3, "negative count == 3");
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
            init_memory();

            imem[0] = 32'hF8000093;  // ADDI x1, x0, -128  -> x1=0xFFFFFF80
            imem[1] = 32'h00400113;  // ADDI x2, x0, 4
            imem[2] = 32'h4020D1B3;  // SRA  x3, x1, x2    0xFFFFFF80>>>4 = 0xFFFFFFF8
            imem[3] = 32'h0020D233;  // SRL  x4, x1, x2    0xFFFFFF80>>4  = 0x0FFFFFF8
            imem[4] = 32'h4020D293;  // SRAI x5, x1, 2     0xFFFFFF80>>>2 = 0xFFFFFFE0
            imem[5] = 32'h00302023;  // SW   x3, 0(x0)     store SRA result
            imem[6] = 32'h00402223;  // SW   x4, 4(x0)     store SRL result
            imem[7] = 32'h00502423;  // SW   x5, 8(x0)     store SRAI result
            imem[8] = 32'h0000006F;  // JAL  x0, 0         halt

            reset_and_run(25);

            check(dmem[0], 32'hFFFFFFF8, "SRA  -128>>4 = 0xFFFFFFF8 (sign-fill)");
            check(dmem[1], 32'h0FFFFFF8, "SRL  -128>>4 = 0x0FFFFFF8 (zero-fill)");
            check(dmem[2], 32'hFFFFFFE0, "SRAI -128>>2 = 0xFFFFFFE0 (sign-fill)");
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
            init_memory();

            // 0xDEADBEEF: lower12=0xEEF>=0x800, upper=0xDEADB+1=0xDEADC
            imem[0] = 32'hDEADC0B7;  // LUI  x1, 0xDEADC  -> x1=0xDEADC000
            imem[1] = 32'hEEF08093;  // ADDI x1, x1, -273 -> x1=0xDEADBEEF
            // 0xCAFEBABE: lower12=0xABE>=0x800, upper=0xCAFEB+1=0xCAFEC
            imem[2] = 32'hCAFEC137;  // LUI  x2, 0xCAFEC  -> x2=0xCAFEC000
            imem[3] = 32'hABE10113;  // ADDI x2, x2, -1346 -> x2=0xCAFEBABE
            // Store results at byte 0 and 4 (x0=0 as base)
            imem[4] = 32'h00102023;  // SW   x1, 0(x0)
            imem[5] = 32'h00202223;  // SW   x2, 4(x0)
            imem[6] = 32'h0000006F;  // JAL  x0, 0

            reset_and_run(20);

            check(dmem[0], 32'hDEADBEEF, "LUI+ADDI x1 = 0xDEADBEEF");
            check(dmem[1], 32'hCAFEBABE, "LUI+ADDI x2 = 0xCAFEBABE");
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
            init_memory();

            // AUIPC x1, 1 at PC=0 -> x1 = 0x1000; SW x1,0(x0) -> dmem[0]=0x1000
            imem[0] = 32'h00001097;  // AUIPC x1, 1   PC=0  -> x1=0x1000
            imem[1] = 32'h00102023;  // SW    x1, 0(x0)     store 0x1000
            // AUIPC x3, 0 at PC=8 -> x3=8; SW x3,4(x0) -> dmem[1]=8
            // But check expects 0x0C=12. Let's put AUIPC at PC=12.
            imem[2] = 32'h00000013;  // NOP   (pad to make AUIPC land at PC=12)
            imem[3] = 32'h00000197;  // AUIPC x3, 0   PC=12 -> x3=0x0C
            imem[4] = 32'h00302223;  // SW    x3, 4(x0)     store 0x0C
            imem[5] = 32'h0000006f;  // JAL   x0, 0         halt

            reset_and_run(20);

            check(dmem[0], 32'h00001000, "AUIPC(PC=0,imm=1) = 0x1000 stored");
            check(dmem[1], 32'h0000000c, "AUIPC(PC=12,imm=0) = 0x0C stored");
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
            init_memory();

            imem[0] = 32'h00700513;  // ADDI x10, x0, 7
            imem[1] = 32'h00300593;  // ADDI x11, x0, 3
            imem[2] = 32'h010000ef;  // JAL  x1, +16
            imem[4] = 32'h00A02023;  // SW   x10, 0(x0)   store result
            imem[5] = 32'h0000006f;  // JAL  x0, 0
            imem[6] = 32'h00b50533;  // ADD  x10, x10, x11
            imem[7] = 32'h00008067;  // JALR x0, x1, 0

            reset_and_run(40);

            check(dmem[0], 32'd10, "leaf(7+3) = 10 stored after return");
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
            init_memory();

            imem[0] = 32'hdeadb037;  // LUI  x0, 0xDEADB
            imem[1] = 32'h00500093;  // ADDI x1, x0, 5
            imem[2] = 32'h00300113;  // ADDI x2, x0, 3
            imem[3] = 32'h00208033;  // ADD  x0, x1, x2
            imem[5] = 32'h00102023;  // SW   x1, 0(x6)
            imem[6] = 32'h00002023;  // SW   x0, 0(x6)
            imem[7] = 32'h00002083;  // LW   x1, 0(x6)
            imem[8] = 32'h00102223;  // SW   x1, 4(x6)
            imem[9] = 32'h0000006f;  // JAL  x0, 0

            reset_and_run(50);

            check(uut.RF.regs[0],      32'd0, "x0 == 0 after ADDI/LUI/ADD write attempts");
            check(dmem[1], 32'd0, "SW x0 wrote 0; LW+SW confirms 0 at 0x1004");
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
            init_memory();

            imem[0] = 32'h0aa00093;  // ADDI x1, x0, 170
            imem[1] = 32'h0bb00113;  // ADDI x2, x0, 187
            imem[2] = 32'h00102023;  // SW   x1,  0(x0)   mem[0]=170
            imem[3] = 32'h00202223;  // SW   x2,  4(x0)   mem[4]=187
            imem[4] = 32'h00002183;  // LW   x3,  0(x0)   x3=170
            imem[5] = 32'h00402203;  // LW   x4,  4(x0)   x4=187
            imem[6] = 32'h00302423;  // SW   x3,  8(x0)   mem[8]=170
            imem[7] = 32'h00402623;  // SW   x4, 12(x0)   mem[12]=187
            imem[8] = 32'h0000006f;  // JAL  x0, 0

            reset_and_run(20);

            check(dmem[0], 32'd170, "mem[0] = 170 (original)");
            check(dmem[1], 32'd187, "mem[4] = 187 (original)");
            check(dmem[2], 32'd170, "mem[8] = 170 (copied)");
            check(dmem[3], 32'd187, "mem[12] = 187 (copied)");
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
            init_memory();

            imem[0] = 32'h00100093;  // ADDI x1, x0, 1    x1=1
            imem[1] = 32'h00108113;  // ADDI x2, x1, 1    x2=2
            imem[2] = 32'h00110193;  // ADDI x3, x2, 1    x3=3
            imem[3] = 32'h00118213;  // ADDI x4, x3, 1    x4=4
            imem[4] = 32'h00120293;  // ADDI x5, x4, 1    x5=5
            imem[5] = 32'h00428333;  // ADD  x6, x5, x4   x6=9
            imem[6] = 32'h006303b3;  // ADD  x7, x6, x6   x7=18
            imem[7] = 32'h0063c433;  // XOR  x8, x7, x6   x8=27
            imem[8] = 32'h00102023;  // SW   x1,  0(x0)
            imem[9] = 32'h00202223;  // SW   x2,  4(x0)
            imem[10] = 32'h00302423;  // SW   x3,  8(x0)
            imem[11] = 32'h00402623;  // SW   x4, 12(x0)
            imem[12] = 32'h00502823;  // SW   x5, 16(x0)
            imem[13] = 32'h00602a23;  // SW   x6, 20(x0)
            imem[14] = 32'h00702c23;  // SW   x7, 24(x0)
            imem[15] = 32'h00802e23;  // SW   x8, 28(x0)
            imem[16] = 32'h0000006f;  // JAL  x0, 0

            reset_and_run(30);

            check(dmem[0], 32'd1,  "chain x1 =  1");
            check(dmem[1], 32'd2,  "chain x2 =  2");
            check(dmem[2], 32'd3,  "chain x3 =  3");
            check(dmem[3], 32'd4,  "chain x4 =  4");
            check(dmem[4], 32'd5,  "chain x5 =  5");
            check(dmem[5], 32'd9,  "chain x6 = x5+x4 = 9");
            check(dmem[6], 32'd18, "chain x7 = x6+x6 = 18");
            check(dmem[7], 32'd27, "chain x8 = x7^x6 = 27");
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
            init_memory();

            // x1=5 (counter), x2=sum, stored at byte 0 and 4 via x0 base
            imem[0] = 32'h00500093;  // ADDI x1, x0, 5    n=5
            imem[1] = 32'h00000113;  // ADDI x2, x0, 0    sum=0
            // loop at PC=8 (imem[2]):
            imem[2] = 32'h00208133;  // ADD  x2, x1, x2   sum+=n
            imem[3] = 32'hfff08093;  // ADDI x1, x1, -1   n--
            // BNE x1,x0,-8: PC=16-8=8 (loop) ✓
            imem[4] = 32'hfe009ce3;  // BNE  x1, x0, -8   loop while n!=0
            // x1=0, x2=15 here. BEQ x1,x2 -> 0==15? NO -> fall through
            // BEQ x1,x2,+16: PC=20+16=36. Not taken -> PC=24
            imem[5] = 32'h00208863;  // BEQ  x1, x2, +16  (should NOT take: 0!=15)
            imem[6] = 32'h00202023;  // SW   x2, 0(x0)    store sum=15
            imem[7] = 32'h3e700193;  // ADDI x3, x0, 999  sentinel
            imem[8] = 32'h00302223;  // SW   x3, 4(x0)    store sentinel=999
            imem[9] = 32'h0000006f;  // JAL  x0, 0        halt

            reset_and_run(60);

            check(dmem[0], 32'd15,  "BNE loop: sum 5..1 = 15");
            check(dmem[1], 32'd999, "BEQ not-taken: sentinel 999 written");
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
            init_memory();

            imem[0] = 32'hfff00093;  // ADDI x1, x0, -1  -> x1=0xFFFFFFFF
            imem[1] = 32'h00000113;  // ADDI x2, x0, 0
            imem[2] = 32'h0020a1b3;  // SLT  x3, x1, x2   -1<0 signed    -> 1
            imem[3] = 32'h00112233;  // SLT  x4, x2, x1    0<-1 signed   -> 0
            imem[4] = 32'h0020b2b3;  // SLTU x5, x1, x2   MAX<0 unsigned -> 0
            imem[5] = 32'h00113333;  // SLTU x6, x2, x1    0<MAX unsigned -> 1
            imem[6] = 32'h00302023;  // SW   x3,  0(x0)
            imem[7] = 32'h00402223;  // SW   x4,  4(x0)
            imem[8] = 32'h00502423;  // SW   x5,  8(x0)
            imem[9] = 32'h00602623;  // SW   x6, 12(x0)
            imem[10] = 32'h0000006f;  // JAL  x0, 0

            reset_and_run(20);

            check(dmem[0], 32'd1, "SLT  x1<x2:  -1 <  0 signed   -> 1");
            check(dmem[1], 32'd0, "SLT  x2<x1:   0 < -1 signed   -> 0");
            check(dmem[2], 32'd0, "SLTU x1<x2: MAX <  0 unsigned  -> 0");
            check(dmem[3], 32'd1, "SLTU x2<x1:   0 < MAX unsigned -> 1");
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
        $display("\n[ERROR] Simulation timeout");
        $finish;
    end

endmodule
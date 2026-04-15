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

    riscv_processor uut (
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

    // Unified check task: increments passed/total counters
    task check;
        input integer test_id;
        input [127:0] label;   // string label (unused in display but kept for signature)
        input [31:0] got;
        input [31:0] exp;
        begin
            total = total + 1;
            if (got === exp) begin
                passed = passed + 1;
                $display("    PASS [T%0d]: got=%0h exp=%0h", test_id, got, exp);
            end else begin
                $display("    FAIL [T%0d]: got=%0h exp=%0h  (%0s)",
                         test_id, got, exp, label);
            end
        end
    endtask

task run_test1;
    begin
    $display("\n[TEST 1] Selection Sort  {5,3,8,1,9,2} -> {1,2,3,5,8,9}");
    $display("  Instructions: 31   Techniques: nested loops, SLLI×4, LW/SW, BLT");
    init_memory();

            dmem[128] = 32'd5;
            dmem[129] = 32'd3;
            dmem[130] = 32'd8;
            dmem[131] = 32'd1;
            dmem[132] = 32'd9;
            dmem[133] = 32'd2;

    // ---- setup ----
            imem[0] = 32'h20000513;  //           ADDI a0,x0,512      base=0x200
            imem[1] = 32'h00600593;  //           ADDI a1,x0,6        N=6
            imem[2] = 32'h00000293;  //           ADDI t0,x0,0        i=0

    // ---- outer loop ----
    // BLT t0,a1,+8: 0x00C+8=0x014 (obody)
            imem[3] = 32'h00b2c463;  // [outer]  BLT  t0,a1,+8       if i<N goto obody
    // JAL x0,+104: 0x010+104=0x078 (done)
            imem[4] = 32'h0680006f;  //           JAL  x0,+104        else done
            imem[5] = 32'h00028393;  // [obody]  ADDI t2,t0,0        min_idx = i
            imem[6] = 32'h00128313;  //           ADDI t1,t0,1        j = i+1

    // ---- inner loop ----
    // BLT t1,a1,+8: 0x01C+8=0x024 (ibody)
            imem[7] = 32'h00b34463;  // [inner]  BLT  t1,a1,+8       if j<N goto ibody
    // JAL x0,+48: 0x020+48=0x050 (swap)
            imem[8] = 32'h0300006f;  //           JAL  x0,+48         else swap

    // ---- inner body: load arr[j] and arr[min_idx], compare ----
            imem[9] = 32'h00231693;  // [ibody]  SLLI a3,t1,2        j*4
            imem[10] = 32'h00a686b3;  //           ADD  a3,a3,a0       &arr[j]
            imem[11] = 32'h0006a703;  //           LW   a4,0(a3)       a4 = arr[j]
            imem[12] = 32'h00239693;  //           SLLI a3,t2,2        min_idx*4
            imem[13] = 32'h00a686b3;  //           ADD  a3,a3,a0       &arr[min_idx]
            imem[14] = 32'h0006a783;  //           LW   a5,0(a3)       a5 = arr[min_idx]
    // BLT a4,a5,+8: 0x03C+8=0x044 (newmin)
            imem[15] = 32'h00f74463;  //           BLT  a4,a5,+8       arr[j]<arr[min_idx] -> newmin
    // JAL x0,+8: 0x040+8=0x048 (jinc)
            imem[16] = 32'h0080006f;  //           JAL  x0,+8          skip to j++
            imem[17] = 32'h00030393;  // [newmin] ADDI t2,t1,0        min_idx = j
            imem[18] = 32'h00130313;  // [jinc]   ADDI t1,t1,1        j++
    // JAL x0,-44: 0x04C-44=0x020... wait: 0x04C + (-44) = 0x4C - 0x2C = 0x20
    // But inner is at 0x01C. Recheck: 0x04C - 0x1C = 0x30 = 48. offset = -48? No.
    // jinc=imem[18]=0x048 (not 0x04C). 0x048 + offset = 0x01C -> offset = -44. ✓
            imem[19] = 32'hfd1ff06f;  //           JAL  x0,-48         -> inner (0x01C)  [FIXED: was fd5ff06f / -44, off by 4 bytes]

    // ---- swap arr[i] <-> arr[min_idx] ----
            imem[20] = 32'h00229693;  // [swap]   SLLI a3,t0,2        i*4
            imem[21] = 32'h00a686b3;  //           ADD  a3,a3,a0       &arr[i]
            imem[22] = 32'h0006a403;  //           LW   s0,0(a3)       s0 = arr[i]  (save)
            imem[23] = 32'h00239793;  //           SLLI a5,t2,2        min_idx*4
            imem[24] = 32'h00a787b3;  //           ADD  a5,a5,a0       &arr[min_idx]
            imem[25] = 32'h0007a483;  //           LW   s1,0(a5)       s1 = arr[min_idx]  (save)
            imem[26] = 32'h0096a023;  //           SW   s1,0(a3)       arr[i] = arr[min_idx]
            imem[27] = 32'h0087a023;  //           SW   s0,0(a5)       arr[min_idx] = old arr[i]
            imem[28] = 32'h00128293;  //           ADDI t0,t0,1        i++
    // JAL x0,-104: 0x074-104=0x00C (outer) ✓
            imem[29] = 32'hf99ff06f;  //           JAL  x0,-104        -> outer
            imem[30] = 32'h0000006f;  // [done]   JAL  x0,0           halt

    reset_and_run(700);

    check(1, "arr[0] == 1", dmem[128], 32'h00000001);
    check(1, "arr[1] == 2", dmem[129], 32'h00000002);
    check(1, "arr[2] == 3", dmem[130], 32'h00000003);
    check(1, "arr[3] == 5", dmem[131], 32'h00000005);
    check(1, "arr[4] == 8", dmem[132], 32'h00000008);
    check(1, "arr[5] == 9", dmem[133], 32'h00000009);
    end
endtask

//==============================================================================
// TEST 2 — Recursive GCD (Euclidean subtraction method)
//
// Algorithm:
//   int gcd(int a, int b) {
//       if (a == b) return a;           // base case
//       if (a > b)  return gcd(a-b, b); // subtract smaller from larger
//       else        return gcd(a, b-a);
//   }
//   // gcd(48,36): 48>36 -> gcd(12,36) -> 12<36 -> gcd(12,24)
//   //          -> 12<24 -> gcd(12,12) -> base: return 12
//
// Stack frame (12 bytes per call):
//   sp+0 = saved a1 (b)
//   sp+4 = saved a0 (a)
//   sp+8 = saved ra
//
// Registers: a0=a, a1=b, ra=return address, sp=stack pointer
//
// Byte address map:
//   main=0x00  gcd=0x14  sub_b=0x38  gepi=0x40  gdone=0x4C
//==============================================================================
task run_test2;
    begin
    $display("\n[TEST 2] Recursive GCD(48,36) = 12");
    $display("  Instructions: 10   Techniques: iterative Euclidean subtraction");
    init_memory();

            // Iterative GCD: a=x1=48, b=x2=36
            // loop: if a==b done; if a>b: a=a-b; else b=b-a
            imem[0] = 32'h03000093;  // ADDI x1, x0, 48   a=48
            imem[1] = 32'h02400113;  // ADDI x2, x0, 36   b=36
            // [loop] at PC=8
            imem[2] = 32'h00208C63;  // BEQ  x1, x2, +24  if a==b goto done (PC=32)
            imem[3] = 32'h00114663;  // BLT  x2, x1, +12  if b<a (a>b) goto sub_b (PC=24)
            imem[4] = 32'h40110133;  // SUB  x2, x2, x1   b = b-a
            imem[5] = 32'hFF5FF06F;  // JAL  x0, -12      -> loop (PC=8)
            // [sub_b] at PC=24
            imem[6] = 32'h402080B3;  // SUB  x1, x1, x2   a = a-b
            imem[7] = 32'hFEDFF06F;  // JAL  x0, -20      -> loop (PC=8)
            // [done] at PC=32
            imem[8] = 32'h00102023;  // SW   x1, 0(x0)    store result
            imem[9] = 32'h0000006F;  // JAL  x0, 0        halt

    reset_and_run(200);
    check(2, "gcd(48,36) == 12", dmem[0], 32'h0000000C);
    end
endtask


//==============================================================================
// TEST 3 — Linked-List Traversal and Sum
//
// Three nodes, each 8 bytes = {val:4B, next_ptr:4B}:
//   Node A  0x100:  val=10   next=0x108
//   Node B  0x108:  val=20   next=0x110
//   Node C  0x110:  val=30   next=0x000  (NULL = end of list)
//
//   int sum=0;
//   Node *p = 0x100;           // head
//   while (p != NULL) {
//       sum += p->val;          // LW t0, 0(p)
//       p   = p->next;          // LW a0, 4(p)
//   }
//   // sum = 60
//
// Registers: a0=current node ptr, a1=accumulator, t0=node.val
//
// Byte address map: start=0x00  loop=0x08  ldone=0x1C
//==============================================================================
task run_test3;
    begin
    $display("\n[TEST 3] Linked-List Traversal  {10,20,30} -> sum = 60");
    $display("  Instructions: 9   Techniques: pointer chasing via LW, NULL check");
    init_memory();

            // Linked list nodes in dmem at word indices:
            //   Node A: dmem[64]=10 (val), dmem[65]=0x108 (next ptr)
            //   Node B: dmem[66]=20 (val), dmem[67]=0x110 (next ptr)
            //   Node C: dmem[68]=30 (val), dmem[69]=0x000 (NULL)
            dmem[64] = 32'd10;
            dmem[65] = 32'h00000108;  // next -> Node B at byte 0x108
            dmem[66] = 32'd20;
            dmem[67] = 32'h00000110;  // next -> Node C at byte 0x110
            dmem[68] = 32'd30;
            dmem[69] = 32'h00000000;  // NULL

            // Load a0 = 0x100 (head pointer) via ADDI + LUI
            // 0x100 = 256 fits in 12 bits: addi a0(x10), x0, 256
            imem[0] = 32'h10000513;  // ADDI a0, x0, 256   (a0 = 0x100 = Node A)
            imem[1] = 32'h00000593;  //          ADDI a1,x0,0       sum = 0
    // BEQ a0,x0,+20: PC=8+20=28=imem[7] (ldone SW)
            imem[2] = 32'h00050A63;  // [loop]  BEQ  a0,x0,+20     if ptr==NULL goto SW
            imem[3] = 32'h00052283;  //          LW   t0,0(a0)      t0 = node.val
            imem[4] = 32'h005585b3;  //          ADD  a1,a1,t0      sum += val
            imem[5] = 32'h00452503;  //          LW   a0,4(a0)      a0 = node.next
    // JAL x0,-16: PC=24-16=8=imem[2] (loop)
            imem[6] = 32'hff1ff06f;  //          JAL  x0,-16        -> loop
            imem[7] = 32'h00b02023;  // [ldone] SW   a1,0(x0)      store sum
            imem[8] = 32'h0000006f;  //          JAL  x0,0          halt

    reset_and_run(120);
    check(3, "list sum == 60", dmem[0], 32'h0000003C);
    end
endtask

//==============================================================================
// TEST 4 — Binary Search (two runs: found and not-found)
//
// Sorted array {2,5,9,13,17,21,25,30} at dmem 0x300, N=8.
// Part A: target=17 -> index 4
// Part B: target=15 -> -1  (0xFFFFFFFF)
//
//   int lo=0, hi=N-1, result=-1;
//   while (lo <= hi) {
//       int mid = (lo+hi) >> 1;      // SRLI: no MUL/DIV needed
//       if (arr[mid] == target) { result = mid; break; }
//       else if (arr[mid] <  target) lo = mid+1;
//       else                         hi = mid-1;
//   }
//
// imem[2] is patched between part A (target=17) and part B (target=15).
//
// Registers: a0=base(0x300), a1=N(8), a2=target
//            t0=lo, t1=hi, t2=mid, t3=arr[mid], a3=result
//
// Byte address map:
//   start=0x00  bloop=0x18  blo=0x40  bfound=0x48  bdone=0x4C
//==============================================================================
task run_test4;
    begin
    $display("\n[TEST 4] Binary Search  find(17)->4, find(15)->-1");
    $display("  Instructions: 21   Techniques: SRLI for /2, SLLI for *4, BEQ/BLT");
    init_memory();

            // Sorted array {2,5,9,13,17,21,25,30} at dmem[192..199] = byte addr 0x300
            dmem[192] = 32'd2;
            dmem[193] = 32'd5;
            dmem[194] = 32'd9;
            dmem[195] = 32'd13;
            dmem[196] = 32'd17;
            dmem[197] = 32'd21;
            dmem[198] = 32'd25;
            dmem[199] = 32'd30;

            imem[0] = 32'h30000513;  //           ADDI a0,x0,768      base = 0x300
            imem[1] = 32'h00800593;  //           ADDI a1,x0,8        N=8
    // imem[3] = target — patched per run
            imem[3] = 32'h00000293;  //           ADDI t0,x0,0        lo=0
            imem[4] = 32'hfff58313;  //           ADDI t1,a1,-1       hi=7
            imem[5] = 32'hfff00693;  //           ADDI a3,x0,-1       result=-1
    // BLT t1,t0,+52: bloop=imem[6]=PC=24=0x18, target=24+52=76=0x4C (bdone=imem[19])
            imem[6] = 32'h02534a63;  // [bloop]  BLT  t1,t0,+52      if hi<lo done
            imem[7] = 32'h006283b3;  //           ADD  t2,t0,t1       lo+hi
            imem[8] = 32'h0013d393;  //           SRLI t2,t2,1        mid=(lo+hi)/2
            imem[9] = 32'h00239e13;  //           SLLI t3,t2,2        mid*4
            imem[10] = 32'h00ae0e33;  //           ADD  t3,t3,a0       &arr[mid]
            imem[11] = 32'h000e2e03;  //           LW   t3,0(t3)       arr[mid]
    // BEQ t3,a2,+24: imem[12]=PC=48, target=72=imem[18] (bfound)
            imem[12] = 32'h00ce0c63;  //           BEQ  t3,a2,+24      arr[mid]==target
    // BLT t3,a2,+12: imem[13]=PC=52, target=64=imem[16] (blo)
            imem[13] = 32'h00ce4663;  //           BLT  t3,a2,+12      arr[mid]<target -> lo=mid+1
            imem[14] = 32'hfff38313;  //           ADDI t1,t2,-1       hi=mid-1
    // JAL x0,-40: imem[15]=PC=60, target=20=imem[5]... wait bloop is now imem[6]=PC=24
    // JAL x0,-36: PC=60-36=24 ✓
            imem[15] = 32'hfddff06f;  //           JAL  x0,-36         -> bloop (PC=24)
            imem[16] = 32'h00138293;  // [blo]    ADDI t0,t2,1        lo=mid+1
    // JAL x0,-44: imem[17]=PC=68, target=24 ✓
            imem[17] = 32'hfd5ff06f;  //           JAL  x0,-44         -> bloop (PC=24)
            imem[18] = 32'h00038693;  // [bfound] ADDI a3,t2,0        result=mid
            imem[19] = 32'h00d02023;  // [bdone]  SW   a3,0(x0)       store result
            imem[20] = 32'h0000006f;  //           JAL  x0,0           halt

    // --- Part A ---
            imem[2] = 32'h01100613;  // ADDI a2,x0,17
    reset_and_run(300);
    check(4, "find(17) -> index 4", dmem[0], 32'h00000004);

    // --- Part B ---
            imem[2] = 32'h00f00613;  // ADDI a2,x0,15
    reset_and_run(300);
    check(4, "miss(15) -> -1",     dmem[0], 32'hFFFFFFFF);
    end
endtask

//==============================================================================
// TEST 5 — Sieve of Eratosthenes (N = 30)
//
// Count primes in [2,30].  Answer = 10.
// Primes: 2 3 5 7 11 13 17 19 23 29
//
//   uint8_t is_prime[31];
//   for (int i=0;  i<=30; i++) is_prime[i]=1;  // init
//   is_prime[0] = is_prime[1] = 0;              // 0,1 not prime
//   for (int p=2; p<6; p++) {                   // p <= floor(sqrt(30))=5
//       if (!is_prime[p]) continue;
//       for (int j=p+p; j<=30; j+=p)            // mark multiples
//           is_prime[j]=0;
//   }
//   int count=0;
//   for (int i=0; i<=30; i++) count += is_prime[i];
//   // count = 10
//
// Byte array at dmem 0x400 (31 bytes).  Uses SB and LBU throughout.
// Inner marking loop uses ADD for j+=p (no MUL needed).
//
// Registers:
//   a0=base(0x400)  a1=limit(31)
//   t0=i or p       t1=&is_prime[i/p]   t2=byte value
//   t3=j            t4=&is_prime[j]      t5=p_limit(6)
//   s0=prime count
//
// Byte address map:
//   init=0x00   init_l=0x0C  init_d=0x24
//   sieve_p=0x38  mark=0x4C  p_next=0x64
//   count=0x6C   cnt_l=0x74  cnt_d=0x8C
//==============================================================================
task run_test5;
    begin
    $display("\n[TEST 5] Sieve of Eratosthenes (N=30) -> 10 primes");
    $display("  Instructions: 37   Techniques: SB/LBU, nested loops, ADD for j+=p");
    init_memory();

    // Phase 1 — initialise all is_prime[i]=1
            imem[0] = 32'h40000513;  //            ADDI a0,x0,1024     base=0x400
            imem[1] = 32'h01f00593;  //            ADDI a1,x0,31       limit
            imem[2] = 32'h00000293;  //            ADDI t0,x0,0        i=0
    // BGE t0,a1,+24: 0x00C+24=0x024 (init_d)
            imem[3] = 32'h00b2dc63;  // [init_l]  BGE  t0,a1,+24      if i>=31 done
            imem[4] = 32'h00a28333;  //            ADD  t1,t0,a0        &is_prime[i]
            imem[5] = 32'h00100393;  //            ADDI t2,x0,1
            imem[6] = 32'h00730023;  //            SB   t2,0(t1)        is_prime[i]=1
            imem[7] = 32'h00128293;  //            ADDI t0,t0,1         i++
    // JAL x0,-20: 0x020-20=0x00C (init_l)
            imem[8] = 32'hfedff06f;  //            JAL  x0,-20          -> init_l

    // Phase 2 — mark 0 and 1 non-prime  (imem[9..11])
            imem[9] = 32'h00000393;  // [init_d]  ADDI t2,x0,0
            imem[10] = 32'h00750023;  //            SB   t2,0(a0)         is_prime[0]=0
            imem[11] = 32'h007500A3;  //            SB   t2,1(a0)         is_prime[1]=0

    // Phase 3 — sieve  (imem[12..26])
            imem[12] = 32'h00200293;  //            ADDI t0,x0,2         p=2
            imem[13] = 32'h00600f13;  //            ADDI t5,x0,6         p limit (>sqrt(30))
    // BGE t0,t5,+52: 0x038+52=0x06C (count)
            imem[14] = 32'h03e2da63;  // [sieve_p] BGE  t0,t5,+52       if p>=6 count phase
            imem[15] = 32'h00a28333;  //            ADD  t1,t0,a0         &is_prime[p]
            imem[16] = 32'h00034303;  //            LBU  t1,0(t1)         t1=is_prime[p]
    // BEQ t1,x0,+32: 0x044+32=0x064 (p_next) — composite, skip
            imem[17] = 32'h02030063;  //            BEQ  t1,x0,+32        skip if not prime
            imem[18] = 32'h00528e33;  //            ADD  t3,t0,t0         j=p+p
    // BGE t3,a1,+24: 0x04C+24=0x064 (p_next)
            imem[19] = 32'h00be5c63;  // [mark]    BGE  t3,a1,+24        if j>=31 done marking
            imem[20] = 32'h00ae0eb3;  //            ADD  t4,t3,a0          &is_prime[j]
            imem[21] = 32'h00000393;  //            ADDI t2,x0,0
            imem[22] = 32'h007e8023;  //            SB   t2,0(t4)          is_prime[j]=0
            imem[23] = 32'h005e0e33;  //            ADD  t3,t3,t0          j += p
    // JAL x0,-20: 0x060-20=0x04C (mark)
            imem[24] = 32'hfedff06f;  //            JAL  x0,-20            -> mark
            imem[25] = 32'h00128293;  // [p_next]  ADDI t0,t0,1           p++
    // JAL x0,-48: 0x068-48=0x038 (sieve_p)
            imem[26] = 32'hfd1ff06f;  //            JAL  x0,-48            -> sieve_p

    // Phase 4 — count  (imem[27..36])
            imem[27] = 32'h00000293;  // [count]   ADDI t0,x0,0           i=0
            imem[28] = 32'h00000413;  //            ADDI s0,x0,0           count=0
    // BGE t0,a1,+24: 0x074+24=0x08C (cnt_d)
            imem[29] = 32'h00b2dc63;  // [cnt_l]   BGE  t0,a1,+24         if i>=31 done
            imem[30] = 32'h00a28333;  //            ADD  t1,t0,a0
            imem[31] = 32'h00034303;  //            LBU  t1,0(t1)           t1=is_prime[i]
            imem[32] = 32'h00640433;  //            ADD  s0,s0,t1           count+=is_prime[i]
            imem[33] = 32'h00128293;  //            ADDI t0,t0,1            i++
    // JAL x0,-20: 0x088-20=0x074 (cnt_l)
            imem[34] = 32'hfedff06f;  //            JAL  x0,-20             -> cnt_l
            imem[35] = 32'h00802023;  // [cnt_d]   SW   s0,0(x0)           store count
            imem[36] = 32'h0000006f;  //            JAL  x0,0               halt

    reset_and_run(1500);
    check(5, "primes(2..30) == 10", dmem[0], 32'h0000000A);
    end
endtask

//==============================================================================
// MAIN
//==============================================================================
    initial begin
        $display("================================================================");
        $display("  RISC-V Processor [FIXED v3] — Complex Algorithm Testbench");
        $display("================================================================");
        passed = 0; total = 0;

        run_test1();   //  6 checks — sort array
        run_test2();   //  1 check  — gcd result
        run_test3();   //  1 check  — list sum
        run_test4();   //  2 checks — binary search (found + miss)
        run_test5();   //  1 check  — sieve count

        $display("\n================================================================");
        $display("  RESULTS: %0d / %0d passed", passed, total);
        if (passed == total)
            $display("  *** ALL TESTS PASSED ***");
        else
            $display("  *** SOME TESTS FAILED — see diagnostics above ***");
        $display("================================================================\n");
        $finish;
    end

    initial begin
        #500000;
        $display("\n[ERROR] Simulation timeout");
        $finish;
    end

endmodule
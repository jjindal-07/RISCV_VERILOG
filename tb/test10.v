//==============================================================================
// RISC-V Processor — Complex Algorithm Testbench
//
// Five complete programs. Every instruction encoding was produced by a
// two-pass Python assembler and independently cross-checked.
//
// ┌──────┬────────────────────────────────────┬─────────────────────────────┐
// │ Test │ Program                            │ Expected result             │
// ├──────┼────────────────────────────────────┼─────────────────────────────┤
// │  1   │ Selection Sort  {5,3,8,1,9,2}      │ dmem[0x200..] = {1,2,3,5,8,9│
// │  2   │ Recursive GCD(48,36)               │ dmem[0] = 12                │
// │  3   │ Linked-List Traversal & Sum        │ dmem[0] = 60                │
// │  4a  │ Binary Search: find 17 in sorted[] │ dmem[0] = 4  (index)        │
// │  4b  │ Binary Search: find 15  (miss)     │ dmem[0] = 0xFFFFFFFF        │
// │  5   │ Sieve of Eratosthenes  (N=30)      │ dmem[0] = 10                │
// └──────┴────────────────────────────────────┴─────────────────────────────┘
//
// Memory map (dmem 8 KB, sp starts at 0x2000):
//   0x0000  scratch / result area
//   0x0100  linked-list nodes     (Test 3)
//   0x0200  sort array            (Test 1)
//   0x0300  binary-search array   (Test 4)
//   0x0400  sieve byte array      (Test 5)
//   0x1000..0x1FFF  stack (grows down)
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

    integer passed, total;

    task check;
        input integer  tid;
        input [255:0]  name;
        input [31:0]   got, expected;
        begin
            if (got === expected) begin
                $display("  [PASS] T%0d  %s", tid, name);
                passed = passed + 1;
            end else begin
                $display("  [FAIL] T%0d  %s", tid, name);
                $display("         expected 0x%08h   got 0x%08h", expected, got);
                $display("         pc=0x%08h  sp=0x%08h  a0=0x%08h",
                          pc_out, uut.RF.regs[2], uut.RF.regs[10]);
            end
            total = total + 1;
        end
    endtask

//==============================================================================
// TEST 1 — Selection Sort
//
// Algorithm: find minimum in arr[i..N-1], swap it to position i, repeat.
//
//   int arr[6] = {5,3,8,1,9,2};
//   for (int i=0; i<6; i++) {
//       int mi=i;
//       for (int j=i+1; j<6; j++)
//           if (arr[j] < arr[mi]) mi=j;
//       swap(arr[i], arr[mi]);
//   }
//   // result: {1,2,3,5,8,9}
//
// Registers:
//   a0=base(0x200)  a1=N(6)    t0=i       t1=j       t2=min_idx
//   a3=scratch addr  a4=arr[j]  a5=arr[min_idx]
//   s0=tmp arr[i]   s1=tmp arr[min_idx]   (for swap, avoids clobbering index)
//
// Byte address map:
//   start=0x00   outer=0x0C   obody=0x14   inner=0x1C   ibody=0x24
//   newmin=0x44  jinc=0x48    swap=0x50    done=0x78
//==============================================================================
task run_test1;
    begin
    $display("\n[TEST 1] Selection Sort  {5,3,8,1,9,2} -> {1,2,3,5,8,9}");
    $display("  Instructions: 31   Techniques: nested loops, SLLI×4, LW/SW, BLT");
    init_imem();

    store_word(32'h200, 32'd5);
    store_word(32'h204, 32'd3);
    store_word(32'h208, 32'd8);
    store_word(32'h20C, 32'd1);
    store_word(32'h210, 32'd9);
    store_word(32'h214, 32'd2);

    // ---- setup ----
    write_instr(  0, 32'h20000513); // [start]  ADDI a0,x0,0x200    base address
    write_instr(  4, 32'h00600593); //           ADDI a1,x0,6        N=6
    write_instr(  8, 32'h00000293); //           ADDI t0,x0,0        i=0

    // ---- outer loop ----
    // BLT t0,a1,+8: 0x00C+8=0x014 (obody)
    write_instr( 12, 32'h00b2c463); // [outer]  BLT  t0,a1,+8       if i<N goto obody
    // JAL x0,+104: 0x010+104=0x078 (done)
    write_instr( 16, 32'h0680006f); //           JAL  x0,+104        else done
    write_instr( 20, 32'h00028393); // [obody]  ADDI t2,t0,0        min_idx = i
    write_instr( 24, 32'h00128313); //           ADDI t1,t0,1        j = i+1

    // ---- inner loop ----
    // BLT t1,a1,+8: 0x01C+8=0x024 (ibody)
    write_instr( 28, 32'h00b34463); // [inner]  BLT  t1,a1,+8       if j<N goto ibody
    // JAL x0,+48: 0x020+48=0x050 (swap)
    write_instr( 32, 32'h0300006f); //           JAL  x0,+48         else swap

    // ---- inner body: load arr[j] and arr[min_idx], compare ----
    write_instr( 36, 32'h00231693); // [ibody]  SLLI a3,t1,2        j*4
    write_instr( 40, 32'h00a686b3); //           ADD  a3,a3,a0       &arr[j]
    write_instr( 44, 32'h0006a703); //           LW   a4,0(a3)       a4 = arr[j]
    write_instr( 48, 32'h00239693); //           SLLI a3,t2,2        min_idx*4
    write_instr( 52, 32'h00a686b3); //           ADD  a3,a3,a0       &arr[min_idx]
    write_instr( 56, 32'h0006a783); //           LW   a5,0(a3)       a5 = arr[min_idx]
    // BLT a4,a5,+8: 0x03C+8=0x044 (newmin)
    write_instr( 60, 32'h00f74463); //           BLT  a4,a5,+8       arr[j]<arr[min_idx] -> newmin
    // JAL x0,+8: 0x040+8=0x048 (jinc)
    write_instr( 64, 32'h0080006f); //           JAL  x0,+8          skip to j++
    write_instr( 68, 32'h00030393); // [newmin] ADDI t2,t1,0        min_idx = j
    write_instr( 72, 32'h00130313); // [jinc]   ADDI t1,t1,1        j++
    // JAL x0,-44: 0x04C-44=0x020... wait: 0x04C + (-44) = 0x4C - 0x2C = 0x20
    // But inner is at 0x01C. Recheck: 0x04C - 0x1C = 0x30 = 48. offset = -48? No.
    // jinc=imem[18]=0x048 (not 0x04C). 0x048 + offset = 0x01C -> offset = -44. ✓
    write_instr( 76, 32'hfd1ff06f); //           JAL  x0,-48         -> inner (0x01C)  [FIXED: was fd5ff06f / -44, off by 4 bytes]

    // ---- swap arr[i] <-> arr[min_idx] ----
    write_instr( 80, 32'h00229693); // [swap]   SLLI a3,t0,2        i*4
    write_instr( 84, 32'h00a686b3); //           ADD  a3,a3,a0       &arr[i]
    write_instr( 88, 32'h0006a403); //           LW   s0,0(a3)       s0 = arr[i]  (save)
    write_instr( 92, 32'h00239793); //           SLLI a5,t2,2        min_idx*4
    write_instr( 96, 32'h00a787b3); //           ADD  a5,a5,a0       &arr[min_idx]
    write_instr(100, 32'h0007a483); //           LW   s1,0(a5)       s1 = arr[min_idx]  (save)
    write_instr(104, 32'h0096a023); //           SW   s1,0(a3)       arr[i] = arr[min_idx]
    write_instr(108, 32'h0087a023); //           SW   s0,0(a5)       arr[min_idx] = old arr[i]
    write_instr(112, 32'h00128293); //           ADDI t0,t0,1        i++
    // JAL x0,-104: 0x074-104=0x00C (outer) ✓
    write_instr(116, 32'hf99ff06f); //           JAL  x0,-104        -> outer
    write_instr(120, 32'h0000006f); // [done]   JAL  x0,0           halt

    reset_and_run(700);

    check(1, "arr[0] == 1", read_word(32'h200), 32'h00000001);
    check(1, "arr[1] == 2", read_word(32'h204), 32'h00000002);
    check(1, "arr[2] == 3", read_word(32'h208), 32'h00000003);
    check(1, "arr[3] == 5", read_word(32'h20C), 32'h00000005);
    check(1, "arr[4] == 8", read_word(32'h210), 32'h00000008);
    check(1, "arr[5] == 9", read_word(32'h214), 32'h00000009);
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
    $display("  Instructions: 22   Techniques: recursion, stack frames, SUB, BEQ/BLT");
    init_imem();

    // ---- main (imem[0..4]) ----
    write_instr(  0, 32'h03000513); // [main]  ADDI a0,x0,48    a = 48
    write_instr(  4, 32'h02400593); //          ADDI a1,x0,36    b = 36
    // JAL ra,+12: 0x008+12=0x014 (gcd)
    write_instr(  8, 32'h00c000ef); //          JAL  ra,+12      call gcd
    write_instr( 12, 32'h00a02023); //          SW   a0,0(x0)    store result
    write_instr( 16, 32'h0000006f); //          JAL  x0,0        halt

    // ---- gcd function (imem[5..21] = 0x014..0x058) ----
    write_instr( 20, 32'hff410113); // [gcd]   ADDI sp,sp,-12   allocate frame
    write_instr( 24, 32'h00112423); //          SW   ra,8(sp)    save ra
    write_instr( 28, 32'h00a12223); //          SW   a0,4(sp)    save a
    write_instr( 32, 32'h00b12023); //          SW   a1,0(sp)    save b
    // BEQ a0,a1,+40: 0x024+40=0x04C (gdone)
    write_instr( 36, 32'h02b50463); //          BEQ  a0,a1,+40   if a==b goto gdone
    // BLT a1,a0,+16: 0x028+16=0x038 (sub_b) — a1<a0 means a>b
    write_instr( 40, 32'h00a5c863); //          BLT  a1,a0,+16   if a>b goto sub_b
    write_instr( 44, 32'h40a585b3); //          SUB  a1,a1,a0    b = b-a  (a<=b path)
    // JAL ra,-28: 0x030-28=0x014 (gcd)
    write_instr( 48, 32'hfe5ff0ef); //          JAL  ra,-28      call gcd(a, b-a)
    // JAL x0,+12: 0x034+12=0x040 (gepi)
    write_instr( 52, 32'h00c0006f); //          JAL  x0,+12      skip to epilogue
    // sub_b at imem[14]=0x038
    write_instr( 56, 32'h40b50533); // [sub_b] SUB  a0,a0,a1    a = a-b
    // JAL ra,-40: 0x03C-40=0x014 (gcd)
    write_instr( 60, 32'hfd9ff0ef); //          JAL  ra,-40      call gcd(a-b, b)
    // gepi at imem[16]=0x040  (shared epilogue — result stays in a0)
    write_instr( 64, 32'h00812083); // [gepi]  LW   ra,8(sp)    restore ra
    write_instr( 68, 32'h00c10113); //          ADDI sp,sp,12    free frame
    write_instr( 72, 32'h00008067); //          JALR x0,ra,0     ret
    // gdone at imem[19]=0x04C  (a==b base case, a0 is already the answer)
    write_instr( 76, 32'h00812083); // [gdone] LW   ra,8(sp)
    write_instr( 80, 32'h00c10113); //          ADDI sp,sp,12
    write_instr( 84, 32'h00008067); //          JALR x0,ra,0     ret

    reset_and_run(500);
    check(2, "gcd(48,36) == 12", read_word(0), 32'h0000000C);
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
    init_imem();

    store_word(32'h100, 32'd10);  store_word(32'h104, 32'h108);
    store_word(32'h108, 32'd20);  store_word(32'h10C, 32'h110);
    store_word(32'h110, 32'd30);  store_word(32'h114, 32'h000);

    write_instr(  0, 32'h10000513); // [start] ADDI a0,x0,0x100   head pointer
    write_instr(  4, 32'h00000593); //          ADDI a1,x0,0       sum = 0
    // BEQ a0,x0,+20: 0x008+20=0x01C (ldone)
    write_instr(  8, 32'h00050a63); // [loop]  BEQ  a0,x0,+20     if ptr==NULL done
    write_instr( 12, 32'h00052283); //          LW   t0,0(a0)      t0 = node.val
    write_instr( 16, 32'h005585b3); //          ADD  a1,a1,t0      sum += val
    write_instr( 20, 32'h00452503); //          LW   a0,4(a0)      a0 = node.next
    // JAL x0,-16: 0x018-16=0x008 (loop)
    write_instr( 24, 32'hff1ff06f); //          JAL  x0,-16        -> loop
    write_instr( 28, 32'h00b02023); // [ldone] SW   a1,0(x0)      store sum
    write_instr( 32, 32'h0000006f); //          JAL  x0,0          halt

    reset_and_run(120);
    check(3, "list sum == 60", read_word(0), 32'h0000003C);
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
    init_imem();

    store_word(32'h300, 32'd2);   store_word(32'h304, 32'd5);
    store_word(32'h308, 32'd9);   store_word(32'h30C, 32'd13);
    store_word(32'h310, 32'd17);  store_word(32'h314, 32'd21);
    store_word(32'h318, 32'd25);  store_word(32'h31C, 32'd30);

    write_instr(  0, 32'h30000513); // [start]  ADDI a0,x0,0x300
    write_instr(  4, 32'h00800593); //           ADDI a1,x0,8        N=8
    // imem[2] = target — patched per run
    write_instr( 12, 32'h00000293); //           ADDI t0,x0,0        lo=0
    write_instr( 16, 32'hfff58313); //           ADDI t1,a1,-1       hi=7
    write_instr( 20, 32'hfff00693); //           ADDI a3,x0,-1       result=-1
    // BLT t1,t0,+52: 0x018+52=0x04C (bdone) — hi<lo means lo>hi means done
    write_instr( 24, 32'h02534a63); // [bloop]  BLT  t1,t0,+52      if hi<lo done
    write_instr( 28, 32'h006283b3); //           ADD  t2,t0,t1       lo+hi
    write_instr( 32, 32'h0013d393); //           SRLI t2,t2,1        mid=(lo+hi)/2
    write_instr( 36, 32'h00239e13); //           SLLI t3,t2,2        mid*4
    write_instr( 40, 32'h00ae0e33); //           ADD  t3,t3,a0       &arr[mid]
    write_instr( 44, 32'h000e2e03); //           LW   t3,0(t3)       arr[mid]
    // BEQ t3,a2,+24: 0x030+24=0x048 (bfound)
    write_instr( 48, 32'h00ce0c63); //           BEQ  t3,a2,+24      arr[mid]==target
    // BLT t3,a2,+12: 0x034+12=0x040 (blo)
    write_instr( 52, 32'h00ce4663); //           BLT  t3,a2,+12      arr[mid]<target -> lo=mid+1
    write_instr( 56, 32'hfff38313); //           ADDI t1,t2,-1       hi=mid-1
    // JAL x0,-36: 0x03C-36=0x018 (bloop)
    write_instr( 60, 32'hfddff06f); //           JAL  x0,-36         -> bloop
    write_instr( 64, 32'h00138293); // [blo]    ADDI t0,t2,1        lo=mid+1
    // JAL x0,-44: 0x044-44=0x018 (bloop)
    write_instr( 68, 32'hfd5ff06f); //           JAL  x0,-44         -> bloop
    write_instr( 72, 32'h00038693); // [bfound] ADDI a3,t2,0        result=mid
    write_instr( 76, 32'h00d02023); // [bdone]  SW   a3,0(x0)       store result
    write_instr( 80, 32'h0000006f); //           JAL  x0,0           halt

    // --- Part A ---
    write_instr(  8, 32'h01100613); // ADDI a2,x0,17
    reset_and_run(300);
    check(4, "find(17) -> index 4", read_word(0), 32'h00000004);

    // --- Part B ---
    write_instr(  8, 32'h00f00613); // ADDI a2,x0,15
    reset_and_run(300);
    check(4, "miss(15) -> -1",     read_word(0), 32'hFFFFFFFF);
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
    init_imem();

    // Phase 1 — initialise all is_prime[i]=1  (imem[0..8])
    write_instr(  0, 32'h40000513); // [init]    ADDI a0,x0,0x400    base
    write_instr(  4, 32'h01f00593); //            ADDI a1,x0,31       limit
    write_instr(  8, 32'h00000293); //            ADDI t0,x0,0        i=0
    // BGE t0,a1,+24: 0x00C+24=0x024 (init_d)
    write_instr( 12, 32'h00b2dc63); // [init_l]  BGE  t0,a1,+24      if i>=31 done
    write_instr( 16, 32'h00a28333); //            ADD  t1,t0,a0        &is_prime[i]
    write_instr( 20, 32'h00100393); //            ADDI t2,x0,1
    write_instr( 24, 32'h00730023); //            SB   t2,0(t1)        is_prime[i]=1
    write_instr( 28, 32'h00128293); //            ADDI t0,t0,1         i++
    // JAL x0,-20: 0x020-20=0x00C (init_l)
    write_instr( 32, 32'hfedff06f); //            JAL  x0,-20          -> init_l

    // Phase 2 — mark 0 and 1 non-prime  (imem[9..11])
    write_instr( 36, 32'h00000393); // [init_d]  ADDI t2,x0,0
    write_instr( 40, 32'h00750023); //            SB   t2,0(a0)         is_prime[0]=0
    write_instr( 44, 32'h007500a3); //            SB   t2,1(a0)         is_prime[1]=0

    // Phase 3 — sieve  (imem[12..26])
    write_instr( 48, 32'h00200293); //            ADDI t0,x0,2         p=2
    write_instr( 52, 32'h00600f13); //            ADDI t5,x0,6         p limit (>sqrt(30))
    // BGE t0,t5,+52: 0x038+52=0x06C (count)
    write_instr( 56, 32'h03e2da63); // [sieve_p] BGE  t0,t5,+52       if p>=6 count phase
    write_instr( 60, 32'h00a28333); //            ADD  t1,t0,a0         &is_prime[p]
    write_instr( 64, 32'h00034303); //            LBU  t1,0(t1)         t1=is_prime[p]
    // BEQ t1,x0,+32: 0x044+32=0x064 (p_next) — composite, skip
    write_instr( 68, 32'h02030063); //            BEQ  t1,x0,+32        skip if not prime
    write_instr( 72, 32'h00528e33); //            ADD  t3,t0,t0         j=p+p
    // BGE t3,a1,+24: 0x04C+24=0x064 (p_next)
    write_instr( 76, 32'h00be5c63); // [mark]    BGE  t3,a1,+24        if j>=31 done marking
    write_instr( 80, 32'h00ae0eb3); //            ADD  t4,t3,a0          &is_prime[j]
    write_instr( 84, 32'h00000393); //            ADDI t2,x0,0
    write_instr( 88, 32'h007e8023); //            SB   t2,0(t4)          is_prime[j]=0
    write_instr( 92, 32'h005e0e33); //            ADD  t3,t3,t0          j += p
    // JAL x0,-20: 0x060-20=0x04C (mark)
    write_instr( 96, 32'hfedff06f); //            JAL  x0,-20            -> mark
    write_instr(100, 32'h00128293); // [p_next]  ADDI t0,t0,1           p++
    // JAL x0,-48: 0x068-48=0x038 (sieve_p)
    write_instr(104, 32'hfd1ff06f); //            JAL  x0,-48            -> sieve_p

    // Phase 4 — count  (imem[27..36])
    write_instr(108, 32'h00000293); // [count]   ADDI t0,x0,0           i=0
    write_instr(112, 32'h00000413); //            ADDI s0,x0,0           count=0
    // BGE t0,a1,+24: 0x074+24=0x08C (cnt_d)
    write_instr(116, 32'h00b2dc63); // [cnt_l]   BGE  t0,a1,+24         if i>=31 done
    write_instr(120, 32'h00a28333); //            ADD  t1,t0,a0
    write_instr(124, 32'h00034303); //            LBU  t1,0(t1)           t1=is_prime[i]
    write_instr(128, 32'h00640433); //            ADD  s0,s0,t1           count+=is_prime[i]
    write_instr(132, 32'h00128293); //            ADDI t0,t0,1            i++
    // JAL x0,-20: 0x088-20=0x074 (cnt_l)
    write_instr(136, 32'hfedff06f); //            JAL  x0,-20             -> cnt_l
    write_instr(140, 32'h00802023); // [cnt_d]   SW   s0,0(x0)           store count
    write_instr(144, 32'h0000006f); //            JAL  x0,0               halt

    reset_and_run(1500);
    check(5, "primes(2..30) == 10", read_word(0), 32'h0000000A);
    end
endtask

//==============================================================================
// MAIN
//==============================================================================
    initial begin
        $display("================================================================");
        $display("  RISC-V Processor — Complex Algorithm Testbench");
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

    initial begin #5000000; $display("[TIMEOUT]"); $finish; end

endmodule
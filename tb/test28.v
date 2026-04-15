`timescale 1ns/1ps

// ============================================================
//  RISC-V  >>>  SINGLE TEST RUNNER  <<<
//
//  HOW TO USE:
//    1. Paste your imem[] instructions into the INSTRUCTIONS block
//    2. Paste your dmem[] preload values into the PRELOAD block
//    3. Edit the CHECK block with your expected pass condition
//    4. Compile & run:
//         iverilog -o sim.vvp riscv_single_run_tb.v riscv_processor.v
//         vvp sim.vvp
//         gtkwave dump.vcd
// ============================================================

module riscv_single_run_tb;

    // ----------------------------------------------------------------
    // Signals
    // ----------------------------------------------------------------
    reg  clk, rst;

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

    integer i;

    // ----------------------------------------------------------------
    // DUT
    // ----------------------------------------------------------------
    riscv_processor uut (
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

    // ----------------------------------------------------------------
    // Clock  (10 ns period)
    // ----------------------------------------------------------------
    initial clk = 0;
    always  #5 clk = ~clk;

    // ----------------------------------------------------------------
    // Memory buses
    // ----------------------------------------------------------------
    assign imem_data  = imem[imem_addr[31:2]];
    assign dmem_rdata = dmem[dmem_addr[31:2]];

    always @(posedge clk)
        if (dmem_we) dmem[dmem_addr[31:2]] <= dmem_wdata;

    // ----------------------------------------------------------------
    // VCD dump  →  open GTKWave with:  gtkwave dump.vcd
    // ----------------------------------------------------------------
    initial begin
        $dumpfile("dump.vcd");
        $dumpvars(0, riscv_single_run_tb);
    end

    // ================================================================
    //  MAIN TEST
    // ================================================================
    initial begin

        // ── Clear memories ──────────────────────────────────────────
        for (i = 0; i < 1024; i = i + 1) begin
            imem[i] = 32'h00000013;  // NOP
            dmem[i] = 32'h00000000;
        end

        // ============================================================
        //  SECTION 1 — TEST NAME  (edit this string)
        // ============================================================
        $display("============================================");
        $display(" TEST: SW + LW baseline");
        $display("============================================");

        // ============================================================
        //  SECTION 2 — DMEM PRELOAD  (paste dmem lines here)
        // ============================================================
        // Example:
        // dmem[0] = 32'hAABBCCDD;
        // dmem[1] = 32'd5;
        dmem[0] = 32'hAABBCCDD;


        // ============================================================
        //  SECTION 3 — INSTRUCTIONS  (paste imem lines here)
        // ============================================================
        imem[0] = 32'h12300093; // ADDI x1, x0, 0x123  (12-bit imm = 0x123)
        imem[1] = 32'h00101023; // SH x1, 0(x0)
        imem[2] = 32'h0000006F;

        // ============================================================
        //  SECTION 4 — RUN CYCLES  (increase if your program is long)
        // ============================================================
        rst = 1; #20; rst = 0;
        $display("[%0t ns] Reset released, running...", $time);
        repeat (40) @(posedge clk);   // <-- adjust cycle count here

        // ============================================================
        //  SECTION 5 — DEBUG DISPLAY  (add any signals you want)
        // ============================================================
        $display("--------------------------------------------");
        $display("  PC      = 0x%08h", pc_out);
        $display("  dmem[0] = 0x%08h", dmem[0]);
        $display("  dmem[1] = 0x%08h", dmem[1]);
        $display("  dmem[2] = 0x%08h", dmem[2]);
        $display("  x1      = 0x%08h", uut.RF.regs[1]);
        $display("  x2      = 0x%08h", uut.RF.regs[2]);
        $display("--------------------------------------------");

        // ============================================================
        //  SECTION 6 — PASS / FAIL CHECK  (edit condition & message)
        // ============================================================
        if (dmem[0] == 32'hAABB0123) begin
            $display("PASSED SH half0");
        end else
            $display("FAILED  dmem[0]=%h  (expect AABB0123)", dmem[0]);

        $display("============================================");

        // Extra cycles so GTKWave shows clean end-of-trace
        repeat (5) @(posedge clk);
        $finish;
    end

    // ----------------------------------------------------------------
    // Safety timeout
    // ----------------------------------------------------------------
    initial begin
        #500000;
        $display("[ERROR] Simulation timeout");
        $finish;
    end

endmodule
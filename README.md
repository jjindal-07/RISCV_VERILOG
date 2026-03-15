> For best viewing in VS Code, press **Ctrl + Shift + V** to open Markdown Preview.
# Single-Cycle RV32I Processor

A complete single-cycle RISC-V processor implementing the full **RV32I Base Integer Instruction Set** (37 instructions, excluding `ecall` and `ebreak`) written in Verilog.

---

## Table of Contents

1. [File Structure](#file-structure)
2. [How to Compile and Run](#how-to-compile-and-run)
3. [Module Reference](#module-reference)
   - [pc.v](#1-pcv--program-counter)
   - [imm_gen.v](#2-imm_genv--immediate-generator)
   - [register_file.v](#3-register_filev--register-file)
   - [alu.v](#4-aluv--arithmetic-logic-unit)
   - [memory_chip.v](#5-memory_chipv--unified-memory-chip)
   - [control_unit.v](#6-control_unitv--control-unit)
   - [r24115079_riscv.v](#7-r24115079_riscvv--top-module)
4. [Datapath Diagram](#datapath-diagram)
5. [Supported Instructions](#supported-instructions)
6. [Register Table](#register-table)
7. [Test Suite](#test-suite)
8. [Writing Your Own Testbench](#writing-your-own-testbench)
9. [Encoder / Assembler](#encoder--assembler)

---

## File Structure

```
r24115079_riscv.v      ← Top module (required interface for grader)
control_unit.v         ← Main decoder — generates all control signals
alu.v                  ← Arithmetic Logic Unit (10 operations)
register_file.v        ← 32 × 32-bit register file
imm_gen.v              ← Immediate generator (all 5 RV32I formats)
memory_chip.v          ← 16 KB unified dual-port memory chip (external to CPU)
pc.v                   ← Program counter
Encoder/
├── rv32i_assembler.py ← RV32I two-pass assembler (Python)
└── example.asm        ← Example assembly program
```

---

## How to Compile and Run

Install [iVerilog](https://steveicarus.github.io/iverilog/), then:


```bash
iverilog -g2012 -o sim/cpu.vvp -y . tb/testN.v
vvp sim/cpu.vvp
```

---

## Module Reference

### 1. `pc.v` — Program Counter

**Ports**

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `clk` | input | 1 | Clock |
| `rst` | input | 1 | Synchronous reset — drives PC to 0 on posedge |
| `next_pc` | input | 32 | Next PC value computed by top module |
| `pc` | output | 32 | Current PC — connects to `imem_addr` |

**Behaviour**

- On `posedge rst`: PC ← `0x00000000`
- On `posedge clk` (rst=0): PC ← `next_pc`

`next_pc` is selected by the top module from four sources in priority order:

```
jalr_target  →  pc + imm (JAL)  →  pc + imm (branch, if taken)  →  pc + 4
```

---

### 2. `imm_gen.v` — Immediate Generator

**Ports**

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `instruction` | input | 32 | Raw 32-bit instruction word |
| `imm_out` | output | 32 | Sign-extended immediate |

**Behaviour**

Decodes the immediate field based on the opcode and sign-extends to 32 bits. Covers all five RV32I immediate formats:

| Format | Instructions | Bit fields used |
|--------|-------------|-----------------|
| I | ADDI, XORI, ORI, ANDI, SLTI, SLTIU, SLLI, SRLI, SRAI, LB, LH, LW, LBU, LHU, JALR | `inst[31:20]` |
| S | SB, SH, SW | `inst[31:25]` ∥ `inst[11:7]` |
| B | BEQ, BNE, BLT, BGE, BLTU, BGEU | `inst[31]` ∥ `inst[7]` ∥ `inst[30:25]` ∥ `inst[11:8]` ∥ `1'b0` |
| U | LUI, AUIPC | `inst[31:12]` ∥ `12'b0` |
| J | JAL | `inst[31]` ∥ `inst[19:12]` ∥ `inst[20]` ∥ `inst[30:21]` ∥ `1'b0` |

---

### 3. `register_file.v` — Register File

**Ports**

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `clk` | input | 1 | Clock |
| `rs1` | input | 5 | Source register 1 index |
| `rs2` | input | 5 | Source register 2 index |
| `rd` | input | 5 | Destination register index |
| `write_data` | input | 32 | Data to write into `rd` |
| `reg_write` | input | 1 | Write enable |
| `rs1_data` | output | 32 | Value of register `rs1` |
| `rs2_data` | output | 32 | Value of register `rs2` |

**Behaviour**

- Reads are combinational; writes are synchronous on `posedge clk`.
- `x0` is hardwired to zero and can never be written.
- `x2` (sp) is pre-initialised to `0x00004000` — the top of the 16 KB memory chip.
- The register file has **no reset pin** — register values persist between test groups within a simulation. Testbenches that share a simulation must zero registers they depend on.

**Initial register state**

| Register | Initial value | Notes |
|----------|--------------|-------|
| x0 | 0x00000000 | Always zero, cannot be written |
| x2 | 0x00004000 | Stack pointer (top of 16 KB memory chip) |
| x1, x3–x31 | 0x00000000 | General purpose |

---

### 4. `alu.v` — Arithmetic Logic Unit

**Ports**

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `a` | input | 32 | Operand A |
| `b` | input | 32 | Operand B |
| `alu_control` | input | 4 | Operation select |
| `result` | output | 32 | Computed result |
| `zero` | output | 1 | 1 when result == 0 |
| `lt` | output | 1 | 1 when `$signed(a) < $signed(b)` |

**`alu_control` encoding**

| `alu_control` | Operation | Used by |
|--------------|-----------|---------|
| `4'b0000` | `a + b` | ADD, ADDI, LW/SW address, AUIPC |
| `4'b0001` | `a - b` | SUB |
| `4'b0010` | `a & b` | AND, ANDI |
| `4'b0011` | `a \| b` | OR, ORI |
| `4'b0100` | `a ^ b` | XOR, XORI |
| `4'b0101` | `a << b[4:0]` | SLL, SLLI |
| `4'b0110` | `a >> b[4:0]` | SRL, SRLI |
| `4'b0111` | `$signed(a) >>> b[4:0]` | SRA, SRAI |
| `4'b1000` | `($signed(a) < $signed(b)) ? 1 : 0` | SLT, SLTI |
| `4'b1001` | `(a < b) ? 1 : 0` | SLTU, SLTIU |

---

### 5. `memory_chip.v` — Unified Memory Chip

Models a real SRAM chip sitting **outside** the CPU. Both instruction fetch and data load/store share one 16 KB physical array — the same von Neumann architecture used in microcontrollers and small SoCs.

**Ports**

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `clk` | input | 1 | Clock |
| `addr_a` | input | 32 | Port A address (`imem_addr` from CPU) |
| `data_a` | output | 32 | Port A data out (`imem_data` to CPU) |
| `addr_b` | input | 32 | Port B address (`dmem_addr` from CPU) |
| `wdata_b` | input | 32 | Port B write data (`dmem_wdata` from CPU) |
| `we_b` | input | 1 | Port B write enable (`dmem_we` from CPU) |
| `funct3_b` | input | 3 | Port B access width — tapped from `uut.funct3` |
| `rdata_b` | output | 32 | Port B word-aligned read data (`dmem_rdata` to CPU) |

**Behaviour**

- **Size**: 16 384 bytes (16 KB), addresses `0x0000` to `0x3FFF`.
- **Port A**: combinational read — always returns the 32-bit word at `addr_a`.
- **Port B writes**: synchronous on `posedge clk`. `funct3_b` selects width: `000`=SB (1 byte), `001`=SH (2 bytes), `010`=SW (4 bytes). The CPU sends a **read-modify-write merged word** on `wdata_b`; `memory_chip` extracts the correct byte lane from `wdata_b` using `addr_b[1:0]` and writes only the target byte(s).
- **Port B reads**: combinational, returns the **word-aligned** 32-bit word containing `addr_b` (i.e. `{addr_b[31:2], 2'b00}`). The CPU then extracts the correct byte/halfword using `byte_offset = alu_result[1:0]` — exactly as a word-array testbench does. This unified approach makes the CPU compatible with **both** testbench memory styles.
- All bytes initialised to `0x00`. Little-endian byte order.

**Memory map**

| Range | Purpose |
|-------|---------|
| `0x0000 – 0x0FFF` | Program area (instructions loaded by testbench) |
| `0x1000 – 0x1FFF` | Data area (results and variables) |
| `0x2000 – 0x3FFF` | Stack (grows downward from sp = 0x4000) |

> **Why external?** Real CPUs never contain their own RAM. The processor drives address/data buses and the RAM chip responds independently. This design mirrors that — `r24115079_riscv` has no internal memory. The testbench wires `memory_chip` to both the `imem` and `dmem` buses, just like a real PCB.

---

### 6. `control_unit.v` — Control Unit

**Ports**

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `opcode` | input | 7 | `instruction[6:0]` |
| `funct3` | input | 3 | `instruction[14:12]` |
| `funct7` | input | 7 | `instruction[31:25]` |
| `reg_write` | output | 1 | Enable register file write |
| `mem_write` | output | 1 | Enable data memory write |
| `mem_read` | output | 1 | Enable data memory read (selects `load_data` in WB mux) |
| `alu_src` | output | 1 | 0 = rs2, 1 = imm into ALU B |
| `alu_src_pc` | output | 1 | 0 = rs1, 1 = PC into ALU A (AUIPC) |
| `branch` | output | 1 | Instruction is a branch |
| `jump` | output | 1 | Instruction is JAL |
| `jalr` | output | 1 | Instruction is JALR |
| `branch_type` | output | 3 | Passes `funct3` to branch comparator |
| `alu_control` | output | 4 | ALU operation select |

**Design notes**

- All outputs default to 0 at the top of the `always @(*)` block — no latches.
- JAL and JALR are explicitly separated (`jump` vs `jalr`) to avoid ambiguous PC mux selection.
- SRAI uses an explicit `funct7 == 7'b0100000` check, not a catch-all `else`.
- Unknown R-type encodings clear `reg_write` in the default branch.

---

### 7. `r24115079_riscv.v` — Top Module

**This is the module the grader instantiates. The port list matches the assignment specification exactly and must not be changed.**

**Ports**

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `clk` | input | 1 | Clock |
| `rst` | input | 1 | Active-high reset |
| `imem_addr` | output | 32 | Address sent to instruction memory |
| `imem_data` | input | 32 | Instruction word returned by instruction memory |
| `dmem_addr` | output | 32 | Address sent to data memory |
| `dmem_wdata` | output | 32 | Write data sent to data memory (pre-merged for SB/SH) |
| `dmem_we` | output | 1 | Data memory write enable |
| `dmem_rdata` | input | 32 | Read data returned by data memory |
| `pc_out` | output | 32 | Current PC (debug) |
| `reg_write_data` | output | 32 | Current write-back value (debug) |

> `funct3` (`instruction[14:12]`) is an **internal wire** used for load sign/zero extension. The testbench accesses it via `uut.funct3` to drive `memory_chip`'s `funct3_b` for SB/SH/SW width selection.

**Dual-testbench load/store design**

The CPU is compatible with two different external memory models:

| Style | `dmem_rdata` returned | CPU extraction |
|---|---|---|
| Word-array (`testls.v`) | `dmem[addr >> 2]` — word-aligned word | `rdata_shifted = dmem_rdata >> (byte_offset * 8)` |
| `memory_chip` (`testls6.v`) | word-aligned word at `{addr[31:2],2'b0}` | same `rdata_shifted` logic ✅ |

Both styles now return the same word-aligned data, so the CPU's single `rdata_shifted` extraction handles both transparently.

**Store (SB / SH / SW) — read-modify-write merge**

For SB and SH, the CPU splices `rs2_data` byte(s) into the correct bit lane of the current word and sends the merged 32-bit result on `dmem_wdata`:

```verilog
assign dmem_wdata_merged =
    (funct3 == 3'b000) ?   // SB
        (byte_offset == 2'b00 ? {dmem_rdata[31:8],  rs2[7:0]              } :
         byte_offset == 2'b01 ? {dmem_rdata[31:16], rs2[7:0], rdata[7:0]  } :
         byte_offset == 2'b10 ? {dmem_rdata[31:24], rs2[7:0], rdata[15:0] } :
                                {                   rs2[7:0], rdata[23:0]  } ) :
    (funct3 == 3'b001) ?   // SH
        (byte_offset == 2'b00 ? {dmem_rdata[31:16], rs2[15:0]             } :
                                {                   rs2[15:0], rdata[15:0] } ) :
    rs2_data;              // SW — full word
```

Word-array testbenches write the entire merged word directly; `memory_chip` extracts only the target byte lane from the merged word using `addr_b[1:0]`.

**Load (LB / LH / LW / LBU / LHU) — byte-offset extraction**

```verilog
wire [31:0] rdata_shifted = dmem_rdata >> {byte_offset, 3'b000};

assign load_data =
    (funct3 == 3'b000) ? {{24{rdata_shifted[7]}},  rdata_shifted[7:0]}  : // LB
    (funct3 == 3'b001) ? {{16{rdata_shifted[15]}}, rdata_shifted[15:0]} : // LH
    (funct3 == 3'b010) ? dmem_rdata                                      : // LW
    (funct3 == 3'b100) ? {24'b0, rdata_shifted[7:0]}                     : // LBU
    (funct3 == 3'b101) ? {16'b0, rdata_shifted[15:0]}                    : // LHU
                         dmem_rdata;
```

Shifting right by `byte_offset × 8` brings the target byte/halfword to `[7:0]`/`[15:0]` regardless of which memory model is connected.

**Write-back mux priority (in `r24115079_riscv.v`)**

```verilog
assign reg_write_data =
    (jalr || jump) ? pc_plus4   :   // JAL / JALR  → return address
    mem_read       ? load_data  :   // Load        → sign/zero-extended data
    lui            ? imm        :   // LUI         → upper immediate
                     alu_result;    // R/I/AUIPC   → ALU output
```

---

## Datapath Diagram

The diagram below maps directly to the signal names in `r24115079_riscv.v`. Blue lines carry data, red dashed lines carry control signals, purple traces show the write-back path, and green dashed lines show the clock.

![RV32I Single-Cycle Datapath](diagrams/datapath.svg)

**Reading the diagram**
| Colour | Meaning |
|--------|---------|
| 🔵 Blue solid | Data / address bus |
| 🟢 Green dashed | Control signal |
| 🟣 Purple solid | Write-back path (`reg_write_data`) |
| 🟠 Orange solid | ALU data |
| 🔴 Red solid | Memory bus |
| 🩵 Teal solid | `rdata_shifted` (dual-TB fix) |
| 🔵 Blue dashed | `next_pc` feedback |
**Key datapath decisions**

- **MUX A** (`alu_src_pc`): selects `rs1_data` (normal) or `pc` (AUIPC)
- **MUX B** (`alu_src`): selects `rs2_data` (R-type) or `imm` (I/S/U/J-type)
- **next_pc MUX**: four-way priority — JALR → JAL → branch-taken → PC+4
- **Write-back MUX**: four-way priority — pc+4 → load_data → imm (LUI) → alu_result
- **JALR target**: `(rs1_data + imm) & ~32'b1` — LSB always cleared per spec
- **`rdata_shifted`**: shifts `dmem_rdata` right by `byte_offset × 8` so the target byte is always at `[7:0]`, compatible with both word-array and `memory_chip` testbenches

---

## Supported Instructions

All 37 RV32I instructions implemented (`ecall`/`ebreak` excluded per assignment).

### R-Type (opcode `0110011`)

| Inst | funct3 | funct7 | Operation |
|------|--------|--------|-----------|
| ADD  | `000` | `0000000` | rd = rs1 + rs2 |
| SUB  | `000` | `0100000` | rd = rs1 - rs2 |
| XOR  | `100` | `0000000` | rd = rs1 ^ rs2 |
| OR   | `110` | `0000000` | rd = rs1 \| rs2 |
| AND  | `111` | `0000000` | rd = rs1 & rs2 |
| SLL  | `001` | `0000000` | rd = rs1 << rs2[4:0] |
| SRL  | `101` | `0000000` | rd = rs1 >> rs2[4:0] (logical) |
| SRA  | `101` | `0100000` | rd = rs1 >>> rs2[4:0] (arithmetic) |
| SLT  | `010` | `0000000` | rd = (signed rs1 < signed rs2) ? 1 : 0 |
| SLTU | `011` | `0000000` | rd = (rs1 < rs2) ? 1 : 0 |

### I-Type ALU (opcode `0010011`)

| Inst  | funct3 | Operation |
|-------|--------|-----------|
| ADDI  | `000` | rd = rs1 + imm |
| XORI  | `100` | rd = rs1 ^ imm |
| ORI   | `110` | rd = rs1 \| imm |
| ANDI  | `111` | rd = rs1 & imm |
| SLLI  | `001` | rd = rs1 << imm[4:0] |
| SRLI  | `101` funct7=`0000000` | rd = rs1 >> imm[4:0] |
| SRAI  | `101` funct7=`0100000` | rd = rs1 >>> imm[4:0] |
| SLTI  | `010` | rd = (signed rs1 < signed imm) ? 1 : 0 |
| SLTIU | `011` | rd = (rs1 < imm) ? 1 : 0 |

### Load (opcode `0000011`) / Store (opcode `0100011`)

| Inst | funct3 | Operation |
|------|--------|-----------|
| LB   | `000` | rd = sign_ext(M[rs1+imm][7:0]) |
| LH   | `001` | rd = sign_ext(M[rs1+imm][15:0]) |
| LW   | `010` | rd = M[rs1+imm] |
| LBU  | `100` | rd = zero_ext(M[rs1+imm][7:0]) |
| LHU  | `101` | rd = zero_ext(M[rs1+imm][15:0]) |
| SB   | `000` | M[rs1+imm][7:0] = rs2[7:0] |
| SH   | `001` | M[rs1+imm][15:0] = rs2[15:0] |
| SW   | `010` | M[rs1+imm] = rs2 |

### Branch (opcode `1100011`)

| Inst | funct3 | Condition |
|------|--------|-----------|
| BEQ  | `000` | rs1 == rs2 |
| BNE  | `001` | rs1 != rs2 |
| BLT  | `100` | signed rs1 < signed rs2 |
| BGE  | `101` | signed rs1 >= signed rs2 |
| BLTU | `110` | rs1 < rs2 (unsigned) |
| BGEU | `111` | rs1 >= rs2 (unsigned) |

### Jump & Upper Immediate

| Inst  | Opcode    | Operation |
|-------|-----------|-----------|
| JAL   | `1101111` | rd = PC+4 ; PC = PC + J-imm |
| JALR  | `1100111` | rd = PC+4 ; PC = (rs1 + I-imm) & ~1 |
| LUI   | `0110111` | rd = U-imm (upper 20 bits) |
| AUIPC | `0010111` | rd = PC + U-imm |

---

## Register Table

| Number | ABI | Init | Role |
|--------|-----|------|------|
| x0 | zero | `0x00000000` | Hardwired zero |
| x1 | ra   | `0x00000000` | Return address |
| x2 | sp   | `0x00004000` | Stack pointer (top of 16 KB chip) |
| x3–x4 | gp, tp | `0x00000000` | Global/thread pointer |
| x5–x7 | t0–t2  | `0x00000000` | Temporaries |
| x8–x9 | s0–s1  | `0x00000000` | Saved |
| x10–x17 | a0–a7 | `0x00000000` | Arguments / return values |
| x18–x27 | s2–s11 | `0x00000000` | Saved |
| x28–x31 | t3–t6  | `0x00000000` | Temporaries |

---

## Test Suite

| File | Tests | What it covers |
|------|-------|---------------|
| `testls.v`  | 20 | **Load/Store — word-array style**: SW+LW baseline, SB all 4 byte offsets, SH both halfword offsets, LB/LH sign extension, LBU/LHU zero extension, LB/LBU/LH/LHU at non-zero offsets, SB→LBU and SH→LH round-trips, SB byte isolation |
| `testls6.v` | 20 | **Load/Store — memory_chip style**: identical test cases to `testls.v` but uses `memory_chip` byte-addressed RAM; instructions placed via `write_instr`, data via `store_word/store_byte/store_half`, results checked via `read_word` |

**Both testbenches — all 40 checks passing.**

> **Compatibility note:** Both testbenches pass because `memory_chip` now returns the word-aligned word on `rdata_b`, and the CPU extracts the correct byte/halfword using `rdata_shifted = dmem_rdata >> {byte_offset, 3'b000}`. This single extraction path is correct for both memory models.

---

## Writing Your Own Testbench

All testbenches follow the same pattern — two modules wired together like real hardware:

```
┌─────────────────┐   imem_addr/imem_data   ┌──────────────────────┐
│                 │ ──────────────────────► │                      │
│  r24115079_riscv│                         │   memory_chip        │
│  (CPU chip)     │   dmem_addr/wdata/we    │   (RAM chip)         │
│                 │ ──────────────────────► │   16 KB unified      │
│                 │   dmem_rdata            │   Port A = imem      │
│                 │ ◄────────────────────── │   Port B = dmem      │
└─────────────────┘                         └──────────────────────┘
```

### Step 1 — Module header and memory helpers

```verilog
`timescale 1ns/1ps

module riscv_testbench;

    // --- memory read helpers -------------------------------------------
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

    // --- memory write helpers ------------------------------------------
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

    // Write a 32-bit instruction at a byte address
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
```

### Step 2 — Signals, DUT, and memory_chip instantiation

```verilog
    // --- signals -------------------------------------------------------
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

    // --- CPU -----------------------------------------------------------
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

    // --- RAM chip (funct3 tapped via uut.funct3 for SB/SH/SW width) ---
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

    // --- clock (own initial block, runs independently) ----------------
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end
```

### Step 3 — Infrastructure tasks

```verilog
    // Fill 0x0000-0x0FFF with NOPs so stray PC fetches are harmless
    task init_memory;
        begin
            for (i = 0; i < 4096; i = i + 4)
                store_word(i, 32'h00000013);
        end
    endtask

    // Assert rst for 2 cycles, then run for 'cycles' rising clock edges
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
```

### Step 4 — Test tasks

Each task follows this exact pattern — `test_num++` and `$display` first, then `init_memory()`, then instructions, then `reset_and_run`, then the check, then `total_tests++` at the very end:

```verilog
// LUI x31,1 sets x31=0x1000 as data base — keeps results out of code area
task run_test_1;
begin
    test_num++;
    $display("\n[TEST %0d] ADD and SW", test_num);
    init_memory();

    write_instr( 0, 32'h00001FB7); // LUI  x31, 1      -> x31 = 0x1000
    write_instr( 4, 32'h00700093); // ADDI x1, x0, 7
    write_instr( 8, 32'h00300113); // ADDI x2, x0, 3
    write_instr(12, 32'h002081B3); // ADD  x3, x1, x2  -> x3 = 10
    write_instr(16, 32'h003FA023); // SW   x3, 0(x31)  -> mem[0x1000] = 10
    write_instr(20, 32'h0000006F); // JAL  x0, 0       (halt)

    reset_and_run(15);

    if (read_word(32'h1000) == 10) begin
        $display("PASSED");
        passed_tests++;
    end else begin
        $display("FAILED: got=%0d exp=10", read_word(32'h1000));
    end
    total_tests++;
end
endtask
```

> **Note:** `total_tests++` goes at the **end** of the task, after the pass/fail check — not at the top.

### Step 5 — Main `initial` block and closing `endmodule`

After all task definitions, add the main `initial` block that calls them and prints the summary. The clock block is already running in parallel.

```verilog
    // Main test sequence
    initial begin
        $display("========================================");
        $display("RISC-V Processor Testbench");
        $display("========================================");

        test_num     = 0;
        passed_tests = 0;
        total_tests  = 0;

        run_test_1();
        run_test_2();
        // ... add more tasks here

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

    // Safety timeout — fires if any JAL x0,0 loop runs the sim forever
    initial begin
        #100000;
        $display("\n[ERROR] Simulation timeout");
        $finish;
    end

endmodule
```

The clock `initial` block, the main sequence block, and the timeout block all run in parallel. The timeout fires unconditionally after 100 µs as a safety net.

---

---

## Encoder / Assembler

The `Encoder/` folder contains a Python-based **RV32I two-pass assembler** that reads a `.asm` file and outputs encoded machine code.

### Files

| File | Description |
|------|-------------|
| `rv32i_assembler.py` | Full RV32I assembler — encodes all 37 instructions |
| `example.asm` | Example assembly program (sum 1+2+3+4+5) |

### Usage

```bash
# Default output — address : hex // comment
python rv32i_assembler.py program.asm

# Verilog imem[] format (paste directly into testbench)
python rv32i_assembler.py program.asm --verilog

# Binary bit-field format (for debugging)
python rv32i_assembler.py program.asm --binary

# Bare hex only (one 8-digit value per line)
python rv32i_assembler.py program.asm --hex-only

# Save output to file
python rv32i_assembler.py program.asm -o output.hex
```

### Supported Instructions

All 37 RV32I instructions plus common pseudo-instructions:

| Type | Instructions |
|------|-------------|
| R | `ADD` `SUB` `AND` `OR` `XOR` `SLL` `SRL` `SRA` `SLT` `SLTU` |
| I | `ADDI` `ANDI` `ORI` `XORI` `SLTI` `SLTIU` `SLLI` `SRLI` `SRAI` `LW` `LH` `LB` `LHU` `LBU` `JALR` |
| S | `SW` `SH` `SB` |
| B | `BEQ` `BNE` `BLT` `BGE` `BLTU` `BGEU` |
| U | `LUI` `AUIPC` |
| J | `JAL` |
| Pseudo | `NOP` `MV` `LI` `RET` `J` `CALL` `BEQZ` `BNEZ` `SEQZ` `SNEZ` `NOT` `NEG` `HALT` |

### Directives Supported

| Directive | Description |
|-----------|-------------|
| `.equ NAME, VALUE` | Define a constant |
| `.text` / `.code` | Switch to instruction section (default) |
| `.data` | Switch to data section |
| `.main` / `.globl` | Ignored (entry-point marker) |
| `.org ADDR` | Set current address |
| `.align N` | Align to 2^N bytes |
| `.word VAL, ...` | Emit 32-bit word(s) |
| `.half VAL, ...` | Emit 16-bit halfword(s) |
| `.byte VAL, ...` | Emit 8-bit byte(s) |
| `.space N` | Emit N zero bytes |
| `.ascii "..."` | Emit ASCII string (no null) |
| `.asciiz "..."` | Emit null-terminated ASCII string |

### Example

```asm
.equ LIMIT, 6

    addi  x1, x0, 0       # sum = 0
    addi  x2, x0, 1       # i = 1
    addi  x3, x0, LIMIT   # limit = 6
loop:
    add   x1, x1, x2      # sum += i
    addi  x2, x2, 1       # i++
    blt   x2, x3, loop    # if i < limit goto loop
    sw    x1, 0(x0)        # store result
halt:
    j     halt
```

Output (`--verilog`):
```verilog
imem[  0] = 32'h00000093;  // addi  x1, x0, 0
imem[  1] = 32'h00100113;  // addi  x2, x0, 1
imem[  2] = 32'h00600193;  // addi  x3, x0, 6
imem[  3] = 32'h002080B3;  // add   x1, x1, x2
imem[  4] = 32'h00110113;  // addi  x2, x2, 1
imem[  5] = 32'hFE314CE3;  // blt   x2, x3, loop
imem[  6] = 32'h00102023;  // sw    x1, 0(x0)
imem[  7] = 32'h0000006F;  // j     halt
```

### Register Names

Both ABI names (`a0`, `sp`, `ra`, `t0` ...) and numeric names (`x0`–`x31`) are accepted everywhere.

### Number Formats

Immediates accept decimal (`42`), hex (`0x2A`), and binary (`0b101010`).

---
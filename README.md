> For best viewing in VS Code, press **Ctrl + Shift + V** to open Markdown Preview.

# Single-Cycle RV32I Processor

A complete single-cycle RISC-V processor implementing the full **RV32I Base Integer Instruction Set** (37 instructions, excluding `ecall` and `ebreak`) written in Verilog.

---

## Table of Contents

1. [File Structure](#file-structure)
2. [How to Compile and Run](#how-to-compile-and-run)
3. [Module Reference](#module-reference)
   - [pc.v](#1-pcv--program-counter)
   - [pc_adder.v](#2-pc_adderv--pc-adder)
   - [imm_gen.v](#3-imm_genv--immediate-generator)
   - [register_file.v](#4-register_filev--register-file)
   - [alu.v](#5-aluv--arithmetic-logic-unit)
   - [branch_comparator.v](#6-branch_comparatorv--branch-comparator)
   - [mem_access.v](#7-mem_accessv--memory-access)
   - [mux2.v](#8-mux2v--2-to-1-multiplexer)
   - [mux4.v](#9-mux4v--4-to-1-multiplexer)
   - [priority_encoder.v](#10-priority_encoderv--priority-encoder)
   - [memory_chip.v](#11-memory_chipv--unified-memory-chip)
   - [control_unit.v](#12-control_unitv--control-unit)
   - [24115079_riscv.v](#13-24115079_riscvv--top-module)
4. [Datapath Diagram](#datapath-diagram)
5. [Supported Instructions](#supported-instructions)
6. [Register Table](#register-table)
7. [Test Suite](#test-suite)
8. [Writing Your Own Testbench](#writing-your-own-testbench)
9. [Encoder / Assembler](#encoder--assembler)

---

## File Structure

```
src/
├── 24115079_riscv.v      ← Top module (required interface for grader)
├── control_unit.v         ← Main decoder — generates all control signals
├── alu.v                  ← Arithmetic Logic Unit (10 operations)
├── branch_comparator.v    ← Branch condition evaluator
├── register_file.v        ← 32 × 32-bit register file
├── imm_gen.v              ← Immediate generator (all 5 RV32I formats)
├── mem_access.v           ← Memory load/store handler (SB/SH/SW/LB/LH/LW/LBU/LHU)
├── memory_chip.v          ← 16 KB unified dual-port memory chip (external to CPU)
├── pc.v                   ← Program counter register
├── pc_adder.v             ← Dedicated adder for PC arithmetic
├── mux2.v                 ← Parameterised 2-to-1 multiplexer
├── mux4.v                 ← Parameterised 4-to-1 multiplexer (built from mux2)
└── priority_encoder.v     ← 4-to-2 priority encoder (WB and PC select)

tb/
├── test1.v        
├── test2.v        
├── test3.v        
└── ...


Encoder/
├── rv32i_assembler.py     ← RV32I two-pass assembler (Python)
└── example.asm            ← Example assembly program (GCD)
```

---

## How to Compile and Run

Install [iVerilog](https://steveicarus.github.io/iverilog/), then from the project root:

```powershell
iverilog -g2012 -o sim/cpu.vvp ./src/*.v .\tb\test_combined.v
vvp .\sim\cpu.vvp
```

To run a different testbench, replace `test_combined.v` with the desired file:

```powershell
iverilog -g2012 -o sim/cpu.vvp ./src/*.v .\tb\test10.v
vvp .\sim\cpu.vvp
```

> **Note:** All `.v` files in `src/` must be included together — the top module references all submodules.

---

## Module Reference

### 1. `pc.v` — Program Counter

**Ports**

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `clk` | input | 1 | Clock |
| `rst` | input | 1 | Asynchronous reset — drives PC to 0 |
| `next_pc` | input | 32 | Next PC value computed by top module |
| `pc` | output | 32 | Current PC — connects to `imem_addr` |

**Behaviour**

- On `posedge rst`: PC ← `0x00000000`
- On `posedge clk` (rst=0): PC ← `next_pc`

---

### 2. `pc_adder.v` — PC Adder

A dedicated combinational adder used for all PC arithmetic. Three instances exist in the top module:

| Instance | Computes |
|----------|----------|
| `PC4_ADD` | `pc + 4` (normal advance) |
| `PCIMM_ADD` | `pc + imm` (branch / JAL target) |
| `JALR_ADD` | `rs1 + imm` (JALR target, before LSB clear) |

**Ports**

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `a` | input | 32 | Operand A |
| `b` | input | 32 | Operand B |
| `result` | output | 32 | `a + b` |

---

### 3. `imm_gen.v` — Immediate Generator

**Ports**

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `instruction` | input | 32 | Raw 32-bit instruction word |
| `imm_out` | output | 32 | Sign-extended immediate |

**Behaviour**

Decodes the immediate field based on opcode and sign-extends to 32 bits. Covers all five RV32I immediate formats:

| Format | Instructions | Bit fields used |
|--------|-------------|-----------------|
| I | ADDI, XORI, ORI, ANDI, SLTI, SLTIU, SLLI, SRLI, SRAI, LB, LH, LW, LBU, LHU, JALR | `inst[31:20]` |
| S | SB, SH, SW | `inst[31:25]` ∥ `inst[11:7]` |
| B | BEQ, BNE, BLT, BGE, BLTU, BGEU | `inst[31]` ∥ `inst[7]` ∥ `inst[30:25]` ∥ `inst[11:8]` ∥ `1'b0` |
| U | LUI, AUIPC | `inst[31:12]` ∥ `12'b0` |
| J | JAL | `inst[31]` ∥ `inst[19:12]` ∥ `inst[20]` ∥ `inst[30:21]` ∥ `1'b0` |

---

### 4. `register_file.v` — Register File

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

- Reads are **combinational**; writes are **synchronous** on `posedge clk`.
- `x0` is hardwired to zero — read always returns 0, writes are silently ignored.
- `x2` (sp) is pre-initialised to `0x00001000` (top of accessible stack area).
- No reset pin — register state persists across test groups within a simulation.

**Initial register state**

| Register | Initial value | Notes |
|----------|--------------|-------|
| x0 | `0x00000000` | Always zero, cannot be written |
| x2 | `0x00001000` | Stack pointer |
| x1, x3–x31 | `0x00000000` | General purpose |

---

### 5. `alu.v` — Arithmetic Logic Unit

**Ports**

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `a` | input | 32 | Operand A |
| `b` | input | 32 | Operand B |
| `alu_control` | input | 4 | Operation select |
| `result` | output | 32 | Computed result |

**`alu_control` encoding**

| `alu_control` | Operation | Used by |
|--------------|-----------|---------| 
| `4'b0000` | `a + b` | ADD, ADDI, LW/SW address, AUIPC |
| `4'b0001` | `a - b` | SUB |
| `4'b0010` | `a & b` | AND, ANDI |
| `4'b0011` | `a \| b` | OR, ORI |
| `4'b0100` | `a ^ b` | XOR, XORI |
| `4'b0101` | `a << b[4:0]` | SLL, SLLI |
| `4'b0110` | `a >> b[4:0]` | SRL, SRLI (logical) |
| `4'b0111` | `$signed(a) >>> b[4:0]` | SRA, SRAI (arithmetic) |
| `4'b1000` | `($signed(a) < $signed(b)) ? 1 : 0` | SLT, SLTI |
| `4'b1001` | `(a < b) ? 1 : 0` | SLTU, SLTIU |

---

### 6. `branch_comparator.v` — Branch Comparator

Evaluates branch conditions independently of the ALU.

**Ports**

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `rs1_data` | input | 32 | First operand |
| `rs2_data` | input | 32 | Second operand |
| `branch` | input | 1 | 1 = instruction is a branch |
| `branch_type` | input | 3 | `funct3` field selects condition |
| `branch_taken` | output | 1 | 1 = branch condition true |

**`branch_type` encoding** (matches `funct3`)

| `branch_type` | Instruction | Condition |
|--------------|-------------|-----------|
| `3'b000` | BEQ | `rs1 == rs2` |
| `3'b001` | BNE | `rs1 != rs2` |
| `3'b100` | BLT | `$signed(rs1) < $signed(rs2)` |
| `3'b101` | BGE | `$signed(rs1) >= $signed(rs2)` |
| `3'b110` | BLTU | `rs1 < rs2` (unsigned) |
| `3'b111` | BGEU | `rs1 >= rs2` (unsigned) |

---

### 7. `mem_access.v` — Memory Access

Handles all load and store logic — byte offset calculation, read-modify-write merging for SB/SH, and sign/zero extension for loads.

**Ports**

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `rs2_data` | input | 32 | Data to store (from register file) |
| `alu_result` | input | 32 | Computed memory address |
| `dmem_rdata` | input | 32 | Word read back from data memory |
| `funct3` | input | 3 | Load/store width selector |
| `mem_write` | input | 1 | Store enable |
| `dmem_addr` | output | 32 | Address to data memory |
| `dmem_wdata` | output | 32 | Merged write data to data memory |
| `dmem_we` | output | 1 | Write enable to data memory |
| `load_data` | output | 32 | Sign/zero-extended load result |

**Store — read-modify-write merge**

`byte_offset = alu_result[1:0]` selects which byte lane to patch:

```
SB (funct3=000): splice rs2[7:0]  into correct byte of current word
SH (funct3=001): splice rs2[15:0] into correct halfword of current word
SW (funct3=010): pass rs2_data directly (full word replace)
```

**Load — shift and extend**

```
rdata_shifted = dmem_rdata >> (byte_offset × 8)
  → brings target byte/halfword to [7:0]/[15:0]

LB  (funct3=000): sign extend from bit 7
LH  (funct3=001): sign extend from bit 15
LW  (funct3=010): dmem_rdata directly
LBU (funct3=100): zero extend from bit 7
LHU (funct3=101): zero extend from bit 15
```

---

### 8. `mux2.v` — 2-to-1 Multiplexer

Parameterised width (default 32).

| `sel` | Output |
|-------|--------|
| `0` | `in0` |
| `1` | `in1` |

---

### 9. `mux4.v` — 4-to-1 Multiplexer

Built from three `mux2` instances. Parameterised width (default 32).

| `sel` | Output |
|-------|--------|
| `2'b00` | `in0` |
| `2'b01` | `in1` |
| `2'b10` | `in2` |
| `2'b11` | `in3` |

Two instances in the top module:

| Instance | `in0` | `in1` | `in2` | `in3` |
|----------|-------|-------|-------|-------|
| `WB_MUX` | `alu_result` | `load_data` | `imm` (LUI) | `pc_plus4` |
| `PC_MUX` | `pc+4` | `pc+imm` (branch) | `pc+imm` (JAL) | `jalr_target` |

---

### 10. `priority_encoder.v` — Priority Encoder

4-input to 2-bit priority encoder. Highest-set input bit wins.

```verilog
casez (in)
    4'b1???: out = 2'b11;
    4'b01??: out = 2'b10;
    4'b001?: out = 2'b01;
    default: out = 2'b00;
endcase
```

**WB encoder** — input `{jalr|jump, lui, mem_read, 1'b0}`:

| Signal | Bit | Output | WB mux slot |
|--------|-----|--------|-------------|
| `jalr\|jump` | bit3 | `2'b11` | `pc_plus4` |
| `lui` | bit2 | `2'b10` | `imm` |
| `mem_read` | bit1 | `2'b01` | `load_data` |
| none | — | `2'b00` | `alu_result` |

**PC encoder** — input `{jalr, jump, branch_taken, 1'b0}`:

| Signal | Bit | Output | PC mux slot |
|--------|-----|--------|-------------|
| `jalr` | bit3 | `2'b11` | `jalr_target` |
| `jump` | bit2 | `2'b10` | `pc+imm` (JAL) |
| `branch_taken` | bit1 | `2'b01` | `pc+imm` (branch) |
| none | — | `2'b00` | `pc+4` |

---

### 11. `memory_chip.v` — Unified Memory Chip

Models a real SRAM chip sitting **outside** the CPU. Both instruction fetch and data load/store share one 16 KB physical byte array.

**Ports**

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `clk` | input | 1 | Clock |
| `addr_a` | input | 32 | Port A address (`imem_addr` from CPU) |
| `data_a` | output | 32 | Port A data out (`imem_data` to CPU) |
| `addr_b` | input | 32 | Port B address (`dmem_addr` from CPU) |
| `wdata_b` | input | 32 | Port B write data — CPU sends pre-merged word |
| `we_b` | input | 1 | Port B write enable |
| `rdata_b` | output | 32 | Port B read data — always returns full word-aligned word |

**Behaviour**

- **Size**: 16 384 bytes (`0x0000`–`0x3FFF`), little-endian.
- **Port A**: combinational read — returns 32-bit word at `addr_a`.
- **Port B writes**: synchronous on `posedge clk`. Always writes the full 32-bit pre-merged word to the word-aligned address `{addr_b[31:2], 2'b00}`. The CPU's `mem_access` module handles the read-modify-write merge for SB/SH before sending `dmem_wdata`.
- **Port B reads**: combinational, returns the word-aligned word at `{addr_b[31:2], 2'b00}`. The CPU extracts the correct byte/halfword using `byte_offset = alu_result[1:0]`.
- All bytes initialised to `0x00`.

**Memory map**

| Range | Purpose |
|-------|---------|
| `0x0000–0x0FFF` | Program area (instructions) |
| `0x1000–0x1FFF` | Data area (variables / results) |
| `0x2000–0x3FFF` | Stack (grows downward from sp = `0x1000`) |

---

### 12. `control_unit.v` — Control Unit

Pure combinational decoder. All outputs default to 0 at the top of `always @(*)` — no latches.

**Ports**

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `opcode` | input | 7 | `instruction[6:0]` |
| `funct3` | input | 3 | `instruction[14:12]` |
| `funct7` | input | 7 | `instruction[31:25]` |
| `reg_write` | output | 1 | Enable register file write |
| `mem_write` | output | 1 | Enable data memory write |
| `mem_read` | output | 1 | Enable data memory read (selects `load_data` in WB mux) |
| `alu_src_imm` | output | 1 | `0` = rs2, `1` = imm into ALU B |
| `alu_src_pc` | output | 1 | `0` = rs1, `1` = PC into ALU A (AUIPC) |
| `branch` | output | 1 | Instruction is a branch |
| `jump` | output | 1 | Instruction is JAL |
| `jalr` | output | 1 | Instruction is JALR |
| `branch_type` | output | 3 | Passes `funct3` to branch comparator |
| `alu_control` | output | 4 | ALU operation select |

**Design notes**

- JAL and JALR are separated (`jump` vs `jalr`) for unambiguous PC mux selection.
- SRAI uses an explicit `funct7 == 7'b0100000` check inside the `funct3 == 3'b101` case.
- Unknown R-type encodings clear `reg_write` in the default branch.
- LUI sets only `reg_write = 1` — the `lui` flag is derived in the top module from the opcode directly.

---

### 13. `24115079_riscv.v` — Top Module

**This is the module the grader instantiates. The port list must not be changed.**

**Ports**

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `clk` | input | 1 | Clock |
| `rst` | input | 1 | Active-high asynchronous reset |
| `imem_addr` | output | 32 | Address sent to instruction memory |
| `imem_data` | input | 32 | Instruction word returned by instruction memory |
| `dmem_addr` | output | 32 | Address sent to data memory |
| `dmem_wdata` | output | 32 | Write data sent to data memory (pre-merged for SB/SH) |
| `dmem_we` | output | 1 | Data memory write enable |
| `dmem_rdata` | input | 32 | Read data returned by data memory |
| `pc_out` | output | 32 | Current PC (debug) |
| `reg_write_data` | output | 32 | Current write-back value (debug) |

**Write-back priority**

```
(jalr | jump) → 2'b11 → pc_plus4       (return address)
mem_read      → 2'b01 → load_data      (sign/zero-extended load)
lui           → 2'b10 → imm            (upper immediate)
default       → 2'b00 → alu_result     (R/I/AUIPC result)
```

**Next-PC priority**

```
jalr          → 2'b11 → jalr_target    ((rs1+imm) & ~1)
jump (JAL)    → 2'b10 → pc+imm
branch_taken  → 2'b01 → pc+imm
default       → 2'b00 → pc+4
```

---

## Datapath Diagram

![RV32I Single-Cycle Datapath](diagrams/datapath_slide(1).svg)

**Key datapath decisions**

- **MUX A** (`alu_src_pc`): selects `rs1_data` (normal) or `pc` (AUIPC)
- **MUX B** (`alu_src_imm`): selects `rs2_data` (R-type) or `imm` (I/S/U/J-type)
- **next_pc MUX**: four-way priority — JALR → JAL → branch-taken → PC+4
- **Write-back MUX**: four-way priority — pc+4 → load_data → imm (LUI) → alu_result
- **JALR target**: `(rs1_data + imm) & ~32'b1` — LSB always cleared per spec
- **`rdata_shifted`**: shifts `dmem_rdata` right by `byte_offset × 8` so target byte is always at `[7:0]`

---

## Supported Instructions

All 37 RV32I instructions implemented (`ecall`/`ebreak` excluded).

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
| SLT  | `010` | `0000000` | rd = ($signed(rs1) < $signed(rs2)) ? 1 : 0 |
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
| SLTI  | `010` | rd = ($signed(rs1) < $signed(imm)) ? 1 : 0 |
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
| BLT  | `100` | $signed(rs1) < $signed(rs2) |
| BGE  | `101` | $signed(rs1) >= $signed(rs2) |
| BLTU | `110` | rs1 < rs2 (unsigned) |
| BGEU | `111` | rs1 >= rs2 (unsigned) |

### Jump & Upper Immediate

| Inst  | Opcode    | Operation |
|-------|-----------|-----------|
| JAL   | `1101111` | rd = PC+4 ; PC = PC + J-imm |
| JALR  | `1100111` | rd = PC+4 ; PC = (rs1 + I-imm) & ~1 |
| LUI   | `0110111` | rd = U-imm (upper 20 bits, lower 12 zeroed) |
| AUIPC | `0010111` | rd = PC + U-imm |

---

## Register Table

| Number | ABI Name | Initial Value | Role |
|--------|----------|--------------|------|
| x0 | zero | `0x00000000` | Hardwired zero |
| x1 | ra   | `0x00000000` | Return address |
| x2 | sp   | `0x00001000` | Stack pointer |
| x3 | gp   | `0x00000000` | Global pointer |
| x4 | tp   | `0x00000000` | Thread pointer |
| x5–x7 | t0–t2 | `0x00000000` | Temporaries |
| x8–x9 | s0–s1 | `0x00000000` | Saved registers |
| x10–x17 | a0–a7 | `0x00000000` | Function arguments / return values |
| x18–x27 | s2–s11 | `0x00000000` | Saved registers |
| x28–x31 | t3–t6 | `0x00000000` | Temporaries |

---

## Test Suite

Two testbench styles are supported depending on how memory is modelled:

### Style A — Word-Array Memory

Uses plain `reg [31:0] imem[]` and `reg [31:0] dmem[]` arrays. Instructions loaded via `imem[word_index]`, data accessed via `dmem[word_index]`. Simpler and faster.

### Style B — `memory_chip` 

Uses the `memory_chip` module (16 KB unified byte-addressed RAM). Instructions loaded via `write_instr(byte_addr, encoding)`, data via `store_word/store_byte/store_half`, results read via `read_word/read_byte/read_half`. Closer to real hardware.


---
 
## Writing Your Own Testbench
 
Two styles are supported. **Style B** (`memory_chip`) is recommended for new tests as it accurately models byte-addressed memory and is what `test10.v` / `test_combined.v` use. **Style A** (word-array) is quicker to set up and is what `test25.v` uses.
 
---
 
### Style A — Word-Array (Simpler)
 
Memory is modelled with plain `reg [31:0]` arrays in the testbench itself. Instructions are indexed by word (`imem[i]`), data by word (`dmem[i]`). No extra module needed.
 
#### Step 1 — Signals and memory arrays
 
```verilog
`timescale 1ns/1ps
 
module riscv_testbench;
 
    reg clk, rst;
    wire [31:0] imem_addr, imem_data, dmem_addr, dmem_wdata, dmem_rdata;
    wire        dmem_we;
    wire [31:0] pc_out, reg_write_data;
    integer passed, total, i;
 
    reg [31:0] imem [0:1023];
    reg [31:0] dmem [0:1023];
 
    // Combinational reads
    assign imem_data  = imem[imem_addr[31:2]];
    assign dmem_rdata = dmem[dmem_addr[31:2]];
 
    // Synchronous write — CPU sends pre-merged word, so this covers SB/SH/SW
    always @(posedge clk)
        if (dmem_we) dmem[dmem_addr[31:2]] <= dmem_wdata;
```
 
#### Step 2 — DUT instantiation
 
```verilog
    riscv_processor uut (
        .clk(clk), .rst(rst),
        .imem_addr(imem_addr), .imem_data(imem_data),
        .dmem_addr(dmem_addr), .dmem_wdata(dmem_wdata),
        .dmem_we(dmem_we),     .dmem_rdata(dmem_rdata),
        .pc_out(pc_out),       .reg_write_data(reg_write_data)
    );
 
    initial begin clk = 0; forever #5 clk = ~clk; end
```
 
#### Step 3 — Infrastructure tasks
 
```verilog
    task init_memory;
        begin
            for (i = 0; i < 1024; i = i + 1) begin
                imem[i] = 32'h00000013;  // fill with NOPs
                dmem[i] = 32'h00000000;
            end
        end
    endtask
 
    task reset_and_run;
        input integer cycles; integer j;
        begin
            rst = 1; #20; rst = 0;
            for (j = 0; j < cycles; j = j + 1) @(posedge clk);
        end
    endtask
 
    task check;
        input integer tid; input [255:0] name;
        input [31:0] got, expected;
        begin
            if (got === expected) begin
                $display("  [PASS] T%0d %s", tid, name);
                passed = passed + 1;
            end else begin
                $display("  [FAIL] T%0d %s  got=0x%08h exp=0x%08h", tid, name, got, expected);
            end
            total = total + 1;
        end
    endtask
```
 
#### Step 4 — Example test tasks
 
**Test 1 — Selection Sort** (word-array style)
 
```verilog
task run_test1;
    begin
    $display("\n[TEST 1] Selection Sort  {5,3,8,1,9,2} -> {1,2,3,5,8,9}");
    init_memory();
 
    // Seed data — word index 128 = byte address 0x200
    dmem[128] = 32'd5;
    dmem[129] = 32'd3;
    dmem[130] = 32'd8;
    dmem[131] = 32'd1;
    dmem[132] = 32'd9;
    dmem[133] = 32'd2;
 
    imem[0] = 32'h20000513;  // ADDI a0,x0,0x200   base address
    imem[1] = 32'h00600593;  // ADDI a1,x0,6       N=6
    imem[2] = 32'h00000293;  // ADDI t0,x0,0       i=0
    imem[3] = 32'h00b2c463;  // BLT  t0,a1,+8      if i<N goto obody
    imem[4] = 32'h0680006f;  // JAL  x0,+104       else done
    // ... (inner loop, swap, i++ omitted for brevity)
    imem[30] = 32'h0000006f; // JAL  x0,0          halt
 
    reset_and_run(700);
 
    check(1, "arr[0] == 1", dmem[128], 32'h00000001);
    check(1, "arr[1] == 2", dmem[129], 32'h00000002);
    check(1, "arr[5] == 9", dmem[133], 32'h00000009);
    end
endtask
```
 
**Test 2 — GCD** (word-array style)
 
```verilog
task run_test2;
    begin
    $display("\n[TEST 2] GCD(48,36) = 12  (Euclidean subtraction)");
    init_memory();
 
    imem[0] = 32'h03000513;  // ADDI a0,x0,48      a = 48
    imem[1] = 32'h02400593;  // ADDI a1,x0,36      b = 36
    imem[2] = 32'h00150463;  // BEQ  a0,a1,+8      if a==b goto done
    imem[3] = 32'h00b54463;  // BLT  a0,a1,+8      if a<b goto sub_a
    imem[4] = 32'h40b50533;  // SUB  a0,a0,a1      a = a-b
    imem[5] = 32'hff9ff06f;  // JAL  x0,-8         goto loop
    imem[6] = 32'h40a585b3;  // SUB  a1,a1,a0      b = b-a
    imem[7] = 32'hff5ff06f;  // JAL  x0,-12        goto loop
    imem[8] = 32'h00100337;  // LUI  t1,1           t1 = 0x1000
    imem[9] = 32'h00a32023;  // SW   a0,0(t1)       store result
    imem[10]= 32'h0000006f;  // JAL  x0,0           halt
 
    reset_and_run(100);
    // result stored at byte address 0x1000 = word index 1024
    check(2, "GCD(48,36)==12", dmem[1024], 32'h0000000C);
    end
endtask
```
 
#### Step 5 — Main block
 
```verilog
    initial begin
        passed = 0; total = 0;
        run_test1();
        run_test2();
        // add more tasks...
        $display("\nRESULTS: %0d/%0d passed", passed, total);
        $finish;
    end
 
    initial begin #100000; $display("[TIMEOUT]"); $finish; end
 
endmodule
```
 
> **Note:** `dmem` is indexed by word (`addr >> 2`), so byte address `0x200` = word index `128`, and `0x1000` = word index `1024`. Make sure your `dmem` array is declared large enough to cover the data region you use.
 
---
 
### Style B — `memory_chip` (Recommended)
 
Uses the `memory_chip` module — a 16 KB unified byte-addressed RAM that sits outside the CPU, exactly as in real hardware. Instructions and data share the same physical array. All memory accesses use **byte addresses**, making SB/SH/LBU/LHU fully correct without any extra effort.
 
```
┌─────────────────┐   imem_addr/imem_data   ┌──────────────────────┐
│                 │ ──────────────────────► │                      │
│  riscv_processor│                         │   memory_chip        │
│  (CPU chip)     │   dmem_addr/wdata/we    │   (RAM chip)         │
│                 │ ──────────────────────► │   16 KB unified      │
│                 │   dmem_rdata            │   Port A = imem      │
│                 │ ◄────────────────────── │   Port B = dmem      │
└─────────────────┘                         └──────────────────────┘
```
 
#### Step 1 — Module header and memory helpers
 
All reads and writes go through helper functions/tasks that directly access `mem_chip.mem[]`.
 
```verilog
`timescale 1ns/1ps
 
module riscv_testbench;
 
    // --- Read helpers (combinational, used in check()) ---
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
        begin read_byte = mem_chip.mem[addr]; end
    endfunction
 
    // --- Write helpers (used to seed data before reset) ---
    task store_word;
        input integer addr; input [31:0] value;
        begin
            mem_chip.mem[addr]   = value[7:0];
            mem_chip.mem[addr+1] = value[15:8];
            mem_chip.mem[addr+2] = value[23:16];
            mem_chip.mem[addr+3] = value[31:24];
        end
    endtask
 
    task store_half;
        input integer addr; input [15:0] value;
        begin
            mem_chip.mem[addr]   = value[7:0];
            mem_chip.mem[addr+1] = value[15:8];
        end
    endtask
 
    task store_byte;
        input integer addr; input [7:0] value;
        begin mem_chip.mem[addr] = value; end
    endtask
 
    // --- Instruction loader (little-endian, by byte address) ---
    task write_instr;
        input integer byte_addr; input [31:0] instr;
        begin
            mem_chip.mem[byte_addr]   = instr[7:0];
            mem_chip.mem[byte_addr+1] = instr[15:8];
            mem_chip.mem[byte_addr+2] = instr[23:16];
            mem_chip.mem[byte_addr+3] = instr[31:24];
        end
    endtask
```
 
#### Step 2 — Signals, DUT, and memory_chip
 
```verilog
    reg clk, rst;
    wire [31:0] imem_addr, imem_data, dmem_addr, dmem_wdata, dmem_rdata;
    wire        dmem_we;
    wire [31:0] pc_out, reg_write_data;
    integer passed, total, i;
 
    riscv_processor uut (
        .clk(clk), .rst(rst),
        .imem_addr(imem_addr), .imem_data(imem_data),
        .dmem_addr(dmem_addr), .dmem_wdata(dmem_wdata),
        .dmem_we(dmem_we),     .dmem_rdata(dmem_rdata),
        .pc_out(pc_out),       .reg_write_data(reg_write_data)
    );
 
    memory_chip mem_chip (
        .clk(clk),
        .addr_a(imem_addr), .data_a(imem_data),
        .addr_b(dmem_addr), .wdata_b(dmem_wdata),
        .we_b(dmem_we),     .rdata_b(dmem_rdata)
    );
 
    initial begin clk = 0; forever #5 clk = ~clk; end
```
 
#### Step 3 — Infrastructure tasks
 
```verilog
    task init_imem;
        begin
            // Fill the entire program area (0x0000–0x0FFF) with NOPs
            for (i = 0; i < 4096; i = i + 4)
                store_word(i, 32'h00000013);
        end
    endtask
 
    task reset_and_run;
        input integer cycles; integer j;
        begin
            rst = 1; #20; rst = 0;
            for (j = 0; j < cycles; j = j + 1) @(posedge clk);
        end
    endtask
 
    task check;
        input integer tid; input [255:0] name;
        input [31:0] got, expected;
        begin
            if (got === expected) begin
                $display("  [PASS] T%0d %s", tid, name);
                passed = passed + 1;
            end else begin
                $display("  [FAIL] T%0d %s  got=0x%08h exp=0x%08h", tid, name, got, expected);
            end
            total = total + 1;
        end
    endtask
```
 
#### Step 4 — Example test tasks
 
**Test 1 — Selection Sort** (memory_chip style)
 
```verilog
task run_test1;
    begin
    $display("\n[TEST 1] Selection Sort  {5,3,8,1,9,2} -> {1,2,3,5,8,9}");
    init_imem();
 
    // Seed data at byte address 0x200
    store_word(32'h200, 32'd5);
    store_word(32'h204, 32'd3);
    store_word(32'h208, 32'd8);
    store_word(32'h20C, 32'd1);
    store_word(32'h210, 32'd9);
    store_word(32'h214, 32'd2);
 
    write_instr(  0, 32'h20000513); // ADDI a0,x0,0x200   base address
    write_instr(  4, 32'h00600593); // ADDI a1,x0,6       N=6
    write_instr(  8, 32'h00000293); // ADDI t0,x0,0       i=0
    write_instr( 12, 32'h00b2c463); // BLT  t0,a1,+8      if i<N goto obody
    write_instr( 16, 32'h0680006f); // JAL  x0,+104       else done
    // ... (inner loop, swap, i++ omitted for brevity)
    write_instr(120, 32'h0000006f); // JAL  x0,0          halt
 
    reset_and_run(700);
 
    check(1, "arr[0] == 1", read_word(32'h200), 32'h00000001);
    check(1, "arr[1] == 2", read_word(32'h204), 32'h00000002);
    check(1, "arr[5] == 9", read_word(32'h214), 32'h00000009);
    end
endtask
```
 
**Test 2 — GCD** (memory_chip style)
 
```verilog
task run_test2;
    begin
    $display("\n[TEST 2] GCD(48,36) = 12  (Euclidean subtraction)");
    init_imem();
 
    write_instr(  0, 32'h03000513); // ADDI a0,x0,48      a = 48
    write_instr(  4, 32'h02400593); // ADDI a1,x0,36      b = 36
    write_instr(  8, 32'h00150463); // BEQ  a0,a1,+8      if a==b goto done
    write_instr( 12, 32'h00b54463); // BLT  a0,a1,+8      if a<b goto sub_a
    write_instr( 16, 32'h40b50533); // SUB  a0,a0,a1      a = a-b
    write_instr( 20, 32'hff9ff06f); // JAL  x0,-8         goto loop
    write_instr( 24, 32'h40a585b3); // SUB  a1,a1,a0      b = b-a
    write_instr( 28, 32'hff5ff06f); // JAL  x0,-12        goto loop
    write_instr( 32, 32'h00100337); // LUI  t1,1           t1 = 0x1000
    write_instr( 36, 32'h00a32023); // SW   a0,0(t1)       store result
    write_instr( 40, 32'h0000006f); // JAL  x0,0           halt
 
    reset_and_run(100);
    check(2, "GCD(48,36)==12", read_word(32'h1000), 32'h0000000C);
    end
endtask
```
 
#### Step 5 — Main block
 
```verilog
    initial begin
        passed = 0; total = 0;
        run_test1();
        run_test2();
        // add more tasks...
        $display("\nRESULTS: %0d/%0d passed", passed, total);
        $finish;
    end
 
    initial begin #100000; $display("[TIMEOUT]"); $finish; end
 
endmodule
```
 
> **Note:** All addresses are **byte addresses**. The memory map is `0x0000–0x0FFF` for instructions, `0x1000–0x1FFF` for data, and `0x2000–0x3FFF` for the stack. Use `init_imem()` at the start of each test to clear the program area back to NOPs so earlier tests don't bleed into the next.
 
---
## Encoder / Assembler

The `Encoder/` folder contains a Python-based **RV32I two-pass assembler**.

### Files

| File | Description |
|------|-------------|
| `rv32i_assembler.py` | Full RV32I assembler — encodes all 37 instructions |
| `example.asm` | Example assembly program (GCD of 48 and 36) |

### Usage

```bash
# Default output — address : hex // comment
python rv32i_assembler.py program.asm

# Verilog imem[] format (paste directly into testbench)
python rv32i_assembler.py program.asm --verilog

# Binary bit-field format (for debugging encoding)
python rv32i_assembler.py program.asm --binary

# Bare hex only (one 8-digit value per line)
python rv32i_assembler.py program.asm --hex-only

# Save output to file
python rv32i_assembler.py program.asm -o output.hex
```

### Supported Instructions

| Type | Instructions |
|------|-------------|
| R | `ADD` `SUB` `AND` `OR` `XOR` `SLL` `SRL` `SRA` `SLT` `SLTU` |
| I | `ADDI` `ANDI` `ORI` `XORI` `SLTI` `SLTIU` `SLLI` `SRLI` `SRAI` `LW` `LH` `LB` `LHU` `LBU` `JALR` |
| S | `SW` `SH` `SB` |
| B | `BEQ` `BNE` `BLT` `BGE` `BLTU` `BGEU` |
| U | `LUI` `AUIPC` |
| J | `JAL` |
| Pseudo | `NOP` `MV` `LI` `RET` `J` `CALL` `BEQZ` `BNEZ` `SEQZ` `SNEZ` `NOT` `NEG` `HALT` |

### Directives

| Directive | Description |
|-----------|-------------|
| `.equ NAME, VALUE` | Define a constant |
| `.text` / `.code` | Switch to instruction section (default) |
| `.data` | Switch to data section |
| `.org ADDR` | Set current address |
| `.align N` | Align to 2^N bytes |
| `.word VAL, ...` | Emit 32-bit word(s) |
| `.half VAL, ...` | Emit 16-bit halfword(s) |
| `.byte VAL, ...` | Emit 8-bit byte(s) |
| `.space N` | Emit N zero bytes |
| `.ascii "..."` | Emit ASCII string (no null terminator) |
| `.asciiz "..."` | Emit null-terminated ASCII string |

### Example (`example.asm`)

```asm
; GCD(48, 36) using Euclidean subtraction
ADDI x1, x0, 48     ; a = 48
ADDI x2, x0, 36     ; b = 36
BEQ  x1, x2, +20    ; if a==b goto done
BLT  x1, x2, +12    ; if a<b goto sub_a
SUB  x1, x1, x2     ; a = a-b
JAL  x0, -12         ; goto loop
SUB  x2, x2, x1     ; b = b-a
JAL  x0, -20         ; goto loop
LUI  x5, 1           ; x5 = 0x1000
SW   x1, 0(x5)       ; store result
JAL  x0, 0           ; halt
```

### Register Names

Both ABI names (`a0`, `sp`, `ra`, `t0`...) and numeric names (`x0`–`x31`) are accepted everywhere.

### Number Formats

Immediates accept decimal (`42`), hex (`0x2A`), and binary (`0b101010`).
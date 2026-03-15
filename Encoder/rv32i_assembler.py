"""
rv32i_assembler.py  —  RV32I Two-Pass Assembler
================================================
Reads a .asm / .txt file and outputs:
  hex encoding  (default)   address : XXXXXXXX  // original text
  --verilog                 imem[N] = 32'hXXXXXXXX;
  --binary                  32-bit binary fields
  --hex-only                bare 8-digit hex, one per line

Directives supported:
  .equ   NAME, VALUE        — constant definition
  .text / .code             — switch to instruction section (default)
  .data                     — switch to data section
  .main / .globl / .global  — ignored (treated as entry-point marker)
  .org   ADDR               — set current address
  .align N                  — align to 2^N bytes
  .word  VAL [, VAL ...]    — emit 32-bit words into data section
  .half  VAL [, VAL ...]    — emit 16-bit halfwords
  .byte  VAL [, VAL ...]    — emit 8-bit bytes
  .space N                  — emit N zero bytes
  .string / .ascii "..."    — emit ASCII bytes (no null)
  .asciiz / .asciz "..."    — emit null-terminated ASCII

Instructions (full RV32I):
  R : ADD SUB AND OR XOR SLL SRL SRA SLT SLTU
  I : ADDI ANDI ORI XORI SLTI SLTIU SLLI SRLI SRAI
      LW LH LB LHU LBU  JALR
  S : SW SH SB
  B : BEQ BNE BLT BGE BLTU BGEU
  U : LUI  AUIPC
  J : JAL
  Pseudo: NOP MV LI RET J CALL BEQZ BNEZ SEQZ SNEZ NOT NEG HALT

Usage:
  python rv32i_assembler.py input.asm
  python rv32i_assembler.py input.asm -o out.hex
  python rv32i_assembler.py input.asm --verilog
  python rv32i_assembler.py input.asm --binary
  python rv32i_assembler.py input.asm --hex-only
"""

import sys, re, argparse, struct

# ── Registers ─────────────────────────────────────────────────────────────────
REGS = {
    **{f"x{i}": i for i in range(32)},
    "zero":0,"ra":1,"sp":2,"gp":3,"tp":4,
    "t0":5,"t1":6,"t2":7,
    "s0":8,"fp":8,"s1":9,
    "a0":10,"a1":11,"a2":12,"a3":13,"a4":14,"a5":15,"a6":16,"a7":17,
    "s2":18,"s3":19,"s4":20,"s5":21,"s6":22,"s7":23,"s8":24,"s9":25,
    "s10":26,"s11":27,"t3":28,"t4":29,"t5":30,"t6":31,
}

R_OPS  = {"ADD":(0b0000000,0b000),"SUB":(0b0100000,0b000),
           "SLL":(0b0000000,0b001),"SLT":(0b0000000,0b010),
           "SLTU":(0b0000000,0b011),"XOR":(0b0000000,0b100),
           "SRL":(0b0000000,0b101),"SRA":(0b0100000,0b101),
           "OR":(0b0000000,0b110),"AND":(0b0000000,0b111)}
I_ALU  = {"ADDI":0,"SLTI":2,"SLTIU":3,"XORI":4,"ORI":6,"ANDI":7}
SH_OPS = {"SLLI":(0b0000000,1),"SRLI":(0b0000000,5),"SRAI":(0b0100000,5)}
LOADS  = {"LB":0,"LH":1,"LW":2,"LBU":4,"LHU":5}
STORES = {"SB":0,"SH":1,"SW":2}
BRANCH = {"BEQ":0,"BNE":1,"BLT":4,"BGE":5,"BLTU":6,"BGEU":7}

# ── Encoders ──────────────────────────────────────────────────────────────────
def enc_r(f7,rs2,rs1,f3,rd,op): return (f7<<25)|(rs2<<20)|(rs1<<15)|(f3<<12)|(rd<<7)|op
def enc_i(imm,rs1,f3,rd,op):    return ((imm&0xFFF)<<20)|(rs1<<15)|(f3<<12)|(rd<<7)|op
def enc_s(imm,rs2,rs1,f3,op):
    i=imm&0xFFF; return ((i>>5)<<25)|(rs2<<20)|(rs1<<15)|(f3<<12)|((i&0x1F)<<7)|op
def enc_b(imm,rs2,rs1,f3,op):
    i=imm&0x1FFF
    return ((i>>12)<<31)|((i>>5&0x3F)<<25)|(rs2<<20)|(rs1<<15)|(f3<<12)|((i>>1&0xF)<<8)|((i>>11&1)<<7)|op
def enc_u(imm,rd,op):  return (((imm>>12)&0xFFFFF)<<12)|(rd<<7)|op
def enc_j(imm,rd,op):
    i=imm&0x1FFFFF
    return ((i>>20)<<31)|((i>>1&0x3FF)<<21)|((i>>11&1)<<20)|((i>>12&0xFF)<<12)|(rd<<7)|op

# ── Helpers ───────────────────────────────────────────────────────────────────
def parse_int(s):
    s=s.strip()
    if s.startswith(("0x","0X")): return int(s,16)
    if s.startswith(("0b","0B")): return int(s,2)
    return int(s,10)

def reg(s,ln):
    s=s.strip().lower()
    if s not in REGS: raise ValueError(f"Line {ln}: unknown register '{s}'")
    return REGS[s]

def chk(v,lo,hi,name,ln):
    if not (lo<=v<=hi): raise ValueError(f"Line {ln}: {name} immediate {v} out of range [{lo},{hi}]")

def parse_mem(s,ln):
    s=s.strip()
    m=re.match(r'^(-?\w+)\s*\(\s*(\w+)\s*\)$',s)
    if m: return parse_int(m.group(1)),reg(m.group(2),ln)
    m=re.match(r'^\(\s*(\w+)\s*\)$',s)
    if m: return 0,reg(m.group(1),ln)
    raise ValueError(f"Line {ln}: bad mem operand '{s}'")

def parse_string_literal(s):
    """Parse a quoted string, handle \\n \\t \\\\ etc."""
    s=s.strip()
    if s.startswith('"') and s.endswith('"'):
        s=s[1:-1]
    # Handle escape sequences
    s=s.replace('\\n','\n').replace('\\t','\t').replace('\\r','\r')
    s=s.replace('\\0','\0').replace('\\\\','\\').replace('\\"','"')
    return s.encode('ascii','replace')

# ── Preprocessor ──────────────────────────────────────────────────────────────
def preprocess(raw_lines):
    """
    Strip comments, handle .equ, replace constants.
    Returns list of (line_no, text).
    """
    equs, out = {}, []
    for ln, line in enumerate(raw_lines, 1):
        # Remove ; # // style comments
        text = re.split(r'(?<!\\)[#;]|//', line)[0].strip()
        if not text:
            continue
        # .equ directive
        m = re.match(r'\.equ\s+(\w+)\s*,\s*(.+)', text, re.I)
        if m:
            equs[m.group(1).upper()] = parse_int(m.group(2).strip())
            continue
        # Replace constants (whole-word only, not inside strings)
        for k, v in equs.items():
            text = re.sub(r'\b' + k + r'\b', str(v), text)
        out.append((ln, text))
    return out

# ── Section / directive aware Pass 1 ─────────────────────────────────────────

# Directives we silently ignore (entry-point markers, ABI hints etc.)
IGNORE_DIRECTIVES = {
    '.main', '.globl', '.global', '.text', '.code',
    '.section', '.arch', '.file', '.type', '.size',
    '.set', '.option', '.attribute',
}

def pass1(prep):
    """
    Two things done here:
      1. Track current section (.text vs .data)
      2. Collect labels -> address
      3. Lay out instructions (4 bytes each) and data items (variable size)
    Returns:
      labels  : dict  NAME -> byte_addr
      text_stmts : list (addr, line_no, text)   — instructions only
      data_items : list (addr, line_no, kind, values) — data section
    """
    labels      = {}
    text_stmts  = {}   # addr -> (ln, text)
    data_items  = []   # (addr, ln, kind, raw_text)

    section     = 'text'   # default
    text_addr   = 0
    data_addr   = 0x1000   # default data section base

    for ln, text in prep:
        # ── Section switches ───────────────────────────────────────────────
        tl = text.lower().strip()

        if tl in ('.text', '.code'):
            section = 'text'; continue
        if tl == '.data':
            section = 'data'; continue

        # .org ADDR
        m = re.match(r'\.org\s+(.+)', text, re.I)
        if m:
            addr = parse_int(m.group(1).strip())
            if section == 'text': text_addr = addr
            else:                 data_addr = addr
            continue

        # .align N  — align to 2^N bytes
        m = re.match(r'\.align\s+(\d+)', text, re.I)
        if m:
            n = int(m.group(1)); align = 1 << n
            if section == 'text':
                text_addr = (text_addr + align - 1) & ~(align - 1)
            else:
                data_addr = (data_addr + align - 1) & ~(align - 1)
            continue

        # Ignore known non-instruction directives
        if any(tl.startswith(d) for d in IGNORE_DIRECTIVES):
            continue

        # ── Data directives ────────────────────────────────────────────────
        m = re.match(r'\.(word|half|byte|space|string|ascii|asciiz|asciz)\s*(.*)', text, re.I)
        if m:
            kind  = m.group(1).lower()
            rest  = m.group(2).strip()
            data_items.append((data_addr, ln, kind, rest))
            # Advance data_addr by size
            if kind == 'word':
                vals = [v.strip() for v in rest.split(',') if v.strip()]
                data_addr += 4 * len(vals)
            elif kind == 'half':
                vals = [v.strip() for v in rest.split(',') if v.strip()]
                data_addr += 2 * len(vals)
            elif kind == 'byte':
                vals = [v.strip() for v in rest.split(',') if v.strip()]
                data_addr += len(vals)
            elif kind == 'space':
                data_addr += parse_int(rest)
            elif kind in ('string', 'ascii'):
                data_addr += len(parse_string_literal(rest))
            elif kind in ('asciiz', 'asciz'):
                data_addr += len(parse_string_literal(rest)) + 1
            continue

        # ── Labels ────────────────────────────────────────────────────────
        cur_addr = text_addr if section == 'text' else data_addr
        while True:
            m = re.match(r'^(\w+)\s*:(.*)', text)
            if not m: break
            labels[m.group(1).upper()] = cur_addr
            text = m.group(2).strip()
            if not text: break

        if not text:
            continue

        # ── Instruction (must be in .text) ────────────────────────────────
        if section == 'text':
            text_stmts[text_addr] = (ln, text)
            text_addr += 4
        # (data section instructions are unusual — skip silently)

    stmts = [(a, ln, t) for a, (ln, t) in sorted(text_stmts.items())]
    return labels, stmts, data_items

# ── Pass 2: encode instructions ───────────────────────────────────────────────
def encode(tokens, pc, labels, ln):
    mn  = tokens[0].upper()
    ops = [t.strip() for t in tokens[1:] if t.strip()]

    def loi(s):
        if s.upper() in labels: return labels[s.upper()]
        return parse_int(s)
    def off(s):
        if s.upper() in labels: return labels[s.upper()] - pc
        return parse_int(s)

    if mn in R_OPS:
        f7,f3=R_OPS[mn]
        return enc_r(f7,reg(ops[2],ln),reg(ops[1],ln),f3,reg(ops[0],ln),0x33)
    if mn in I_ALU:
        imm=loi(ops[2]); chk(imm,-2048,2047,mn,ln)
        return enc_i(imm,reg(ops[1],ln),I_ALU[mn],reg(ops[0],ln),0x13)
    if mn in SH_OPS:
        f7,f3=SH_OPS[mn]
        shamt=loi(ops[2])&0x1F
        return enc_i((f7<<5)|shamt,reg(ops[1],ln),f3,reg(ops[0],ln),0x13)
    if mn in LOADS:
        imm,rs1=parse_mem(ops[1],ln); chk(imm,-2048,2047,mn,ln)
        return enc_i(imm,rs1,LOADS[mn],reg(ops[0],ln),0x03)
    if mn in STORES:
        imm,rs1=parse_mem(ops[1],ln); chk(imm,-2048,2047,mn,ln)
        return enc_s(imm,reg(ops[0],ln),rs1,STORES[mn],0x23)
    if mn in BRANCH:
        o=off(ops[2]); chk(o,-4096,4095,mn,ln)
        return enc_b(o,reg(ops[1],ln),reg(ops[0],ln),BRANCH[mn],0x63)
    if mn=="LUI":
        imm=loi(ops[1])
        imm20=(imm&0xFFFFF) if abs(imm)<(1<<20) else ((imm>>12)&0xFFFFF)
        return enc_u(imm20<<12,reg(ops[0],ln),0x37)
    if mn=="AUIPC":
        imm=loi(ops[1])
        imm20=(imm&0xFFFFF) if abs(imm)<(1<<20) else ((imm>>12)&0xFFFFF)
        return enc_u(imm20<<12,reg(ops[0],ln),0x17)
    if mn=="JAL":
        o=off(ops[1]); chk(o,-(1<<20),(1<<20)-1,mn,ln)
        return enc_j(o,reg(ops[0],ln),0x6F)
    if mn=="JALR":
        if len(ops)==3: rs1,imm=reg(ops[1],ln),loi(ops[2])
        else:           imm,rs1=parse_mem(ops[1],ln)
        chk(imm,-2048,2047,mn,ln)
        return enc_i(imm,rs1,0,reg(ops[0],ln),0x67)
    # Pseudos
    if mn=="NOP":  return enc_i(0,0,0,0,0x13)
    if mn=="MV":   return enc_i(0,reg(ops[1],ln),0,reg(ops[0],ln),0x13)
    if mn=="LI":
        imm=loi(ops[1]); chk(imm,-2048,2047,mn,ln)
        return enc_i(imm,0,0,reg(ops[0],ln),0x13)
    if mn=="RET":  return enc_i(0,1,0,0,0x67)
    if mn=="J":    return enc_j(off(ops[0]),0,0x6F)
    if mn=="CALL": return enc_j(off(ops[0]),1,0x6F)
    if mn=="BEQZ":
        o=off(ops[1]); return enc_b(o,0,reg(ops[0],ln),0,0x63)
    if mn=="BNEZ":
        o=off(ops[1]); return enc_b(o,0,reg(ops[0],ln),1,0x63)
    if mn=="SEQZ": return enc_i(1,reg(ops[1],ln),3,reg(ops[0],ln),0x13)
    if mn=="SNEZ": return enc_r(0,reg(ops[1],ln),0,3,reg(ops[0],ln),0x33)
    if mn=="NOT":  return enc_i(-1,reg(ops[1],ln),4,reg(ops[0],ln),0x13)
    if mn=="NEG":  return enc_r(0b0100000,reg(ops[1],ln),0,0,reg(ops[0],ln),0x33)
    if mn in ("HALT","LOOP","STOP"): return enc_j(0,0,0x6F)

    raise ValueError(f"Line {ln}: unknown mnemonic '{mn}'")

def tokenize(text):
    parts=text.strip().split(None,1)
    if len(parts)==1: return [parts[0]]
    return [parts[0]]+[o.strip() for o in parts[1].split(',')]

# ── Encode data items ─────────────────────────────────────────────────────────
def encode_data(data_items, labels):
    """Returns list of (addr, bytes_object, description)."""
    result = []
    for addr, ln, kind, rest in data_items:
        try:
            if kind == 'word':
                vals = [v.strip() for v in rest.split(',') if v.strip()]
                bs = b''.join(struct.pack('<I', v & 0xFFFFFFFF)
                              for v in [int(v) if v.lstrip('-').isdigit()
                                        else labels.get(v.upper(), parse_int(v))
                                        for v in vals])
                result.append((addr, bs, f".word {rest}"))
            elif kind == 'half':
                vals = [v.strip() for v in rest.split(',') if v.strip()]
                bs = b''.join(struct.pack('<H', parse_int(v) & 0xFFFF) for v in vals)
                result.append((addr, bs, f".half {rest}"))
            elif kind == 'byte':
                vals = [v.strip() for v in rest.split(',') if v.strip()]
                bs = bytes(parse_int(v) & 0xFF for v in vals)
                result.append((addr, bs, f".byte {rest}"))
            elif kind == 'space':
                bs = bytes(parse_int(rest))
                result.append((addr, bs, f".space {rest}"))
            elif kind in ('string', 'ascii'):
                bs = parse_string_literal(rest)
                result.append((addr, bs, f".{kind} {rest}"))
            elif kind in ('asciiz', 'asciz'):
                bs = parse_string_literal(rest) + b'\x00'
                result.append((addr, bs, f".{kind} {rest}"))
        except Exception as e:
            raise ValueError(f"Line {ln}: data directive error — {e}")
    return result

# ── Full assembly ─────────────────────────────────────────────────────────────
def assemble(source_lines):
    prep = preprocess(source_lines)
    labels, stmts, data_items = pass1(prep)

    # Encode instructions
    encoded = []
    for pc, ln, text in stmts:
        word = encode(tokenize(text), pc, labels, ln)
        encoded.append((pc, ln, text, word))

    # Encode data
    data_encoded = encode_data(data_items, labels)

    return encoded, data_encoded, labels

# ── Formatters ────────────────────────────────────────────────────────────────
def fmt_hex(enc, data_enc):
    lines = []
    if enc:
        lines.append("; ── .text ──────────────────────────")
        for pc, _, t, w in enc:
            lines.append(f"0x{pc:04X} : {w:08X}   // {t}")
    if data_enc:
        lines.append("; ── .data ──────────────────────────")
        for addr, bs, desc in data_enc:
            hex_bytes = ' '.join(f'{b:02X}' for b in bs)
            lines.append(f"0x{addr:04X} : {hex_bytes:<32s}  // {desc}")
    return "\n".join(lines)

def fmt_verilog(enc):
    lines = ["// Verilog imem[] initialisation"]
    for pc, _, t, w in enc:
        lines.append(f"imem[{pc>>2:3d}] = 32'h{w:08X};  // {t}")
    return "\n".join(lines)

def fmt_binary(enc):
    lines = []
    for pc, _, t, w in enc:
        b = f"{w:032b}"
        lines.append(
            f"0x{pc:04X} : {b[:7]} {b[7:12]} {b[12:17]} {b[17:20]} {b[20:25]} {b[25:]}   // {t}")
    return "\n".join(lines)

def fmt_hex_only(enc):
    return "\n".join(f"{w:08X}" for _, _, _, w in enc)

def fmt_labels(labels):
    if not labels: return ""
    lines = ["\n// Labels:"]
    for n, a in sorted(labels.items(), key=lambda x: x[1]):
        lines.append(f"//   {n:<20s} -> 0x{a:04X}  (word {a>>2})")
    return "\n".join(lines)

# ── Main ──────────────────────────────────────────────────────────────────────
def main():
    p = argparse.ArgumentParser(description="RV32I Assembler")
    p.add_argument("input")
    p.add_argument("-o", "--output", default=None)
    p.add_argument("--verilog",   action="store_true", help="Verilog imem[] format")
    p.add_argument("--binary",    action="store_true", help="Binary bit-field format")
    p.add_argument("--hex-only",  action="store_true", help="Bare hex only")
    args = p.parse_args()

    try:
        with open(args.input) as f: src = f.readlines()
    except FileNotFoundError:
        print(f"Error: '{args.input}' not found.", file=sys.stderr); sys.exit(1)

    try:
        enc, data_enc, labels = assemble(src)
    except ValueError as e:
        print(f"Assembly error: {e}", file=sys.stderr); sys.exit(1)

    if   args.verilog:  body = fmt_verilog(enc)
    elif args.binary:   body = fmt_binary(enc)
    elif args.hex_only: body = fmt_hex_only(enc)
    else:               body = fmt_hex(enc, data_enc)

    out = body + fmt_labels(labels) + "\n"

    if args.output:
        with open(args.output, "w") as f: f.write(out)
        print(f"Written to {args.output}")
    else:
        print(out)

if __name__ == "__main__":
    main()
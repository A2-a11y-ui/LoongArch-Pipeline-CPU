"""B25 V1.1 programs and an independent mnemonic-level LA32 reference."""

from b25_v0 import Case, Event, MEM_WIDTHS, PC_BASE, V0_OPCODES


U32 = 0xFFFFFFFF
OPCODE = {"AND": 0x00148000, **{name: word for name, _, word in V0_OPCODES}}
SHIFT = {"SLLI.W", "SRLI.W", "SRAI.W"}
LOGICAL_I = {"ANDI", "ORI", "XORI"}
MDU = {"MULH.WU", "DIV.WU", "MOD.WU"}
LOAD = {name for name in OPCODE if name.startswith("LD.")}
STORE = {name for name in OPCODE if name.startswith("ST.")}


def li(rd, value):
    """Load a constant using only the native LA32 subset under test."""
    value &= U32
    signed = signed_word(value)
    if -2048 <= signed <= 2047:
        return [("ADDI.W", rd, 0, signed)]
    return [("LU12I.W", rd, value >> 12), ("ORI", rd, rd, value & 0xFFF)]


def signed_word(word):
    return word if word < 0x80000000 else word - 0x100000000


def immediate(value, width, signed=False):
    limit = 1 << (width - int(signed))
    if not (-limit if signed else 0) <= value < limit:
        raise ValueError(f"Immediate {value} does not fit {width} bits")
    return value & ((1 << width) - 1)


def boundary_program(name):
    if name in {"AND", "OR", "NOR", "XOR"}:
        return li(1, 0x80000001) + li(2, 0x7FFFFFFE) + [
            "target", (name, 3, 1, 2), (name, 4, 1, 1), (name, 0, 1, 2), (name, 5, 2, 0),
        ]
    if name in LOGICAL_I:
        return li(1, 0x80000801) + ["target", (name, 2, 1, 0), (name, 3, 1, 0xFFF)]
    if name in SHIFT:
        return li(1, 0x80000001) + ["target", (name, 2, 1, 0), (name, 3, 1, 31)]
    if name == "LU12I.W":
        return ["target", (name, 1, 0x80000), (name, 2, 0x7FFFF), (name, 3, 0xFFFFF), (name, 0, 0)]
    if name == "ADD.W":
        return li(1, 0x7FFFFFFF) + li(2, 0x80000000) + [
            ("ADDI.W", 3, 0, 1), ("ADDI.W", 4, 0, -1), "target", (name, 5, 1, 3), (name, 6, 2, 4),
        ]
    if name == "ADDI.W":
        return li(1, 0x7FFFFFFF) + ["target", (name, 2, 1, 2047), (name, 3, 2, -2048)]
    if name in MDU:
        return li(1, 0xFFFFFFFF) + li(2, 0x80000001) + [
            ("ADDI.W", 3, 0, 1), "target", (name, 4, 1, 2), (name, 5, 1, 3), (name, 6, 0, 2),
        ]
    if name == "BEQ":
        return li(1, 0x80000000) + li(2, 0x7FFFFFFF) + [
            "target", (name, 1, 2, "wrong"), (name, 1, 1, "end"),
            "wrong", ("ST.W", 1, 0, 0), "end", ("ADD.W", 3, 1, 2),
        ]
    size = MEM_WIDTHS[OPCODE[name]]
    limit = 1024 - size
    misaligned = (name, 3 if name in LOAD else 2, 0, 1 if size > 1 else 1024)
    setup = li(1, 0x80FFA701) + li(2, 0xFFFF8BFF) + [
        ("ST.W", 1, 0, 0), ("ST.W", 1, 0, 1020),
    ]
    if name in LOAD:
        return setup + [
            "target", (name, 3, 0, limit), misaligned, (name, 3, 0, -size),
            ("ADDI.W", 4, 3, 0), (name, 5, 0, size if size < 4 else 0),
        ]
    return setup + [
        "target", (name, 2, 0, limit), misaligned, (name, 2, 0, -size),
        ("LD.W", 4, 0, 1020), ("LD.W", 5, 0, 0),
    ]


def dependent_program(name):
    if name == "BEQ":
        return [
            ("ADDI.W", 1, 0, 3), ("ADDI.W", 2, 0, 0), ("ADDI.W", 3, 0, 9),
            "target", (name, 3, 3, "body"), ("ST.W", 3, 0, 0),
            "body", ("ADDI.W", 2, 2, 1), (name, 2, 1, "exit"), (name, 0, 0, "body"),
            ("ST.W", 3, 0, 4), "exit", ("ADD.W", 4, 2, 3), ("ADDI.W", 5, 4, 1),
        ]
    if name == "LU12I.W":
        return [
            ("ADDI.W", 1, 0, 16), "target", (name, 2, 0x80001), ("ORI", 2, 2, 0x871),
            ("ST.W", 2, 1, 0), ("LD.W", 3, 1, 0), ("XOR", 4, 3, 2),
            ("ADD.W", 5, 3, 4), ("ST.W", 5, 1, 4), ("LD.W", 6, 1, 4), ("ADDI.W", 7, 6, 1),
        ]
    setup = [("ADDI.W", 1, 0, 16), ("ADDI.W", 2, 0, -769),
             ("ST.W", 2, 1, 0), ("ADDI.W", 6, 2, 3)]
    if name in STORE:
        offset = 4 - MEM_WIDTHS[OPCODE[name]]
        return setup + [
            "target", (name, 6, 1, offset), ("LD.W", 3, 1, 0), ("ADD.W", 4, 3, 6),
            ("ST.W", 4, 1, 4), ("LD.W", 7, 1, 4), ("ADDI.W", 8, 7, 1),
        ]
    if name in LOAD:
        offset = 4 - MEM_WIDTHS[OPCODE[name]]
        return setup + [
            "target", (name, 3, 1, offset), ("ADD.W", 4, 3, 6), ("ST.W", 4, 1, 4),
            ("LD.W", 7, 1, 4), ("XOR", 8, 7, 3),
        ]
    if name in SHIFT:
        ops = [(name, 4, 3, 8), (name, 5, 4, 1)]
    elif name in LOGICAL_I or name == "ADDI.W":
        ops = [(name, 4, 3, 0x371), (name, 5, 4, 0x083)]
    else:
        ops = [(name, 4, 3, 6), (name, 5, 4, 2)]
    return setup + [("LD.W", 3, 1, 0), "target", *ops, ("ST.W", 5, 1, 4),
                    ("LD.W", 7, 1, 4), ("ADDI.W", 8, 7, 1)]


def assemble(program):
    labels, instructions = {}, []
    for item in program:
        if isinstance(item, str):
            if item in labels:
                raise ValueError(f"Duplicate label {item}")
            labels[item] = len(instructions)
        else:
            instructions.append(item)
    words = []
    for pc, (op, rd, *args) in enumerate(instructions):
        if op == "LU12I.W":
            bits = immediate(args[0], 20)
            word = OPCODE[op] | (bits << 5) | rd
        else:
            rj, operand = args
            if op == "BEQ":
                bits = immediate(labels[operand] - pc, 16, signed=True)
            elif op in LOAD | STORE | {"ADDI.W"}:
                bits = immediate(operand, 12, signed=True)
            elif op in LOGICAL_I:
                bits = immediate(operand, 12)
            else:
                bits = immediate(operand, 5)
            word = OPCODE[op] | (bits << 10) | (rj << 5) | rd
        words.append(word)
    return instructions, labels, words


def interpret(instructions, labels, words):
    """Execute the assembly operands, independently of binary decode and pipeline."""
    regs = [0] * 32
    ram = {}
    trace = []
    pc = 0
    while pc != len(words):
        if not 0 <= pc < len(words) or len(trace) >= 256:
            raise ValueError("Program does not terminate at the declared endpoint")
        op, rd, *args = instructions[pc]
        next_pc = pc + 1
        kind, value, address = "WB", 0, 0
        if op == "LU12I.W":
            value = args[0] << 12
        else:
            rj, operand = args
            a = regs[rj]
            if op == "BEQ":
                kind = "BR"
                if a == regs[rd]:
                    next_pc = labels[operand]
                    address = PC_BASE + next_pc * 4
                rd = 0
            elif op in LOAD | STORE:
                width = MEM_WIDTHS[OPCODE[op]]
                address = (a + operand) & U32
                if address % width or address >= 1024:
                    kind, rd = ("LF" if op in LOAD else "SF"), 0
                else:
                    lane = address & 3
                    word_address = address - lane
                    if op in STORE and width == 4:
                        ram[word_address] = [0] * 4
                    if word_address not in ram:
                        raise ValueError("The program depends on data from a previous run")
                    word = ram[word_address]
                    if op in STORE:
                        kind, value, rd = "ST", regs[rd], 0
                        word[lane:lane + width] = [(value >> (8 * n)) & 255 for n in range(width)]
                    else:
                        kind = "LD"
                        value = int.from_bytes(bytes(word[lane:lane + width]), "little",
                                               signed=op in {"LD.B", "LD.H"})
            elif op == "ADDI.W":
                value = a + operand
            elif op in LOGICAL_I:
                value = {"ANDI": a & operand, "ORI": a | operand, "XORI": a ^ operand}[op]
            elif op in SHIFT:
                value = {"SLLI.W": a << operand, "SRLI.W": a >> operand,
                         "SRAI.W": signed_word(a) >> operand}[op]
            else:
                b = regs[operand]
                if op in MDU:
                    kind = "MDU"
                    if op == "MULH.WU":
                        value = (a * b) >> 32
                    elif op == "DIV.WU":
                        value = a // b
                    else:
                        value = a % b
                else:
                    value = {"AND": a & b, "OR": a | b, "NOR": ~(a | b),
                             "XOR": a ^ b, "ADD.W": a + b}[op]
        if rd and kind in {"WB", "LD", "MDU"}:
            regs[rd] = value & U32
        trace.append(Event(kind, PC_BASE + pc * 4, words[pc], rd, value & U32, address))
        pc = next_pc
    return trace


def variant_cases():
    names = ["AND", *(name for name, _, _ in V0_OPCODES)]
    for variant, build in ((1, boundary_program), (2, dependent_program)):
        for index, name in enumerate(names):
            code, labels, words = assemble(build(name))
            target = labels["target"]
            if code[target][0] != name:
                raise ValueError(f"Case target does not execute {name}")
            trace = interpret(code, labels, words)
            pc = PC_BASE + target * 4
            if not any(row.pc == pc for row in trace):
                raise ValueError(f"Case never reaches {name}")
            yield Case(75 + 3 * index + variant, name, words, trace, pc)

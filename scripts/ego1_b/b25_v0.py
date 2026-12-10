"""Project the frozen B25 ROMs and independent event references into V0 cases."""

from dataclasses import dataclass, replace


PC_BASE = 0x1000
WB_EVENTS = {"WB", "LD", "MDU"}
MEM_WIDTHS = {
    0x28000000: 1, 0x28400000: 2, 0x28800000: 4,
    0x29000000: 1, 0x29400000: 2, 0x29800000: 4,
    0x2A000000: 1, 0x2A400000: 2,
}
# V1.1 B opcode order after AND, with the LA32 fixed opcode fields.
V0_OPCODES = [
    ("OR", 0xFFFF8000, 0x00150000), ("NOR", 0xFFFF8000, 0x00140000),
    ("XOR", 0xFFFF8000, 0x00158000), ("ANDI", 0xFFC00000, 0x03400000),
    ("ORI", 0xFFC00000, 0x03800000), ("XORI", 0xFFC00000, 0x03C00000),
    ("SLLI.W", 0xFFFF8000, 0x00408000), ("SRLI.W", 0xFFFF8000, 0x00448000),
    ("SRAI.W", 0xFFFF8000, 0x00488000), ("LD.W", 0xFFC00000, 0x28800000),
    ("ST.W", 0xFFC00000, 0x29800000), ("LU12I.W", 0xFE000000, 0x14000000),
    ("LD.B", 0xFFC00000, 0x28000000), ("LD.H", 0xFFC00000, 0x28400000),
    ("LD.BU", 0xFFC00000, 0x2A000000), ("LD.HU", 0xFFC00000, 0x2A400000),
    ("ST.B", 0xFFC00000, 0x29000000), ("ST.H", 0xFFC00000, 0x29400000),
    ("MULH.WU", 0xFFFF8000, 0x001D0000), ("DIV.WU", 0xFFFF8000, 0x00210000),
    ("MOD.WU", 0xFFFF8000, 0x00218000), ("ADD.W", 0xFFFF8000, 0x00100000),
    ("ADDI.W", 0xFFC00000, 0x02800000), ("BEQ", 0xFC000000, 0x58000000),
]


@dataclass(frozen=True)
class Event:
    kind: str
    pc: int
    word: int
    rd: int
    data: int
    aux: int


@dataclass
class Case:
    case_id: int
    instruction: str
    words: list
    events: list
    target_pc: int


def frozen_program(folder, name):
    if name not in {"personal_b25", "ldb"}:
        raise ValueError(f"Unknown frozen B25 program {name}")
    lines = (folder / f"{name}.mem").read_text().splitlines()
    words = [int(word, 16) for line in lines for word in line.partition("//")[0].split()]
    events = {}
    for line in (folder / f"{name}.golden").read_text().splitlines():
        if not line.strip():
            continue
        kind, *fields = line.split()
        row = Event(kind, *(int(value, 16) for value in fields))
        if kind != "RAM":
            if row.pc in events or row.word != words[(row.pc - PC_BASE) // 4]:
                raise ValueError(f"Golden and machine word disagree at {row.pc:08X}")
            events[row.pc] = row
    return words, events


def adapt_logical_immediate(row, source, instruction):
    # Make the original tested immediate operation use the independently
    # verified student-ID value. Only the rj field changes.
    if instruction not in {"ANDI", "XORI"} or not source.rd or source.kind != "WB":
        raise ValueError("Invalid V0 operand adaptation")
    mask = (row.word >> 10) & 0xFFF
    value = source.data & mask if instruction == "ANDI" else source.data ^ mask
    return replace(row, word=(row.word & ~(31 << 5)) | (source.rd << 5), data=value)


def check_memory(row, memory, case_id):
    opcode = row.word & 0xFFC00000
    size = MEM_WIDTHS[opcode]
    if row.aux >= 1024 or row.aux % size:
        raise ValueError(f"Unexpected memory fault in B Case {case_id}")
    address = row.aux // 4
    shift = 8 * (row.aux % 4)
    mask = (1 << (8 * size)) - 1
    if row.kind == "ST" and size == 4:
        memory[address] = row.data
        return
    if address not in memory:
        raise ValueError(f"B Case {case_id} reads existing RAM or overwrites a partial word")
    if row.kind == "ST":
        memory[address] = (memory[address] & ~(mask << shift)) | ((row.data & mask) << shift)
    else:
        data = (memory[address] >> shift) & mask
        if opcode in {0x28000000, 0x28400000} and data & (1 << (8 * size - 1)):
            data |= 0xFFFFFFFF ^ mask
        if data != row.data:
            raise ValueError(f"B Case {case_id} reuses a Load Golden with different preceding Stores")


def v0_cases(folder, recipes):
    expected_ids = list(range(78, 150, 3))
    if [int(row["CaseId"]) for row in recipes] != expected_ids:
        raise ValueError("B V0 directory must follow the V1.1 IDs 78 through 147")
    programs = {name: frozen_program(folder, name) for name in ("personal_b25", "ldb")}
    for case_id, recipe, (instruction, opcode_mask, opcode) in zip(expected_ids, recipes, V0_OPCODES):
        words, golden = programs[recipe["Program"]]
        source_pcs = [int(pc, 16) for pc in recipe["SourcePCs"].split()]
        target = int(recipe["TargetPC"], 16)
        if source_pcs != sorted(set(source_pcs)) or recipe["Instruction"] != instruction:
            raise ValueError(f"Invalid instruction map for B Case {case_id}")
        relocation = {pc: PC_BASE + offset * 4 for offset, pc in enumerate(source_pcs)}
        image = [words[(pc - PC_BASE) // 4] for pc in source_pcs]
        if (golden[target].word & opcode_mask) != opcode or target not in relocation:
            raise ValueError(f"Expected {instruction} is missing from Case {case_id}")
        memory = {}
        registers = [0] * 32
        rows = []
        pc = PC_BASE
        end = PC_BASE + 4 * len(image)
        while pc < end:
            if len(rows) == len(image):
                raise ValueError(f"Unexpected loop in B Case {case_id}")
            index = (pc - PC_BASE) // 4
            old_pc = source_pcs[index]
            row = replace(golden[old_pc], pc=pc)
            if old_pc == target and recipe["RebindFrom"]:
                source_pc = int(recipe["RebindFrom"], 16)
                if not any(event.pc == relocation[source_pc] for event in rows):
                    raise ValueError(f"Unexecuted V0 operand source in Case {case_id}")
                row = adapt_logical_immediate(row, golden[source_pc], instruction)
            if row.kind in {"LD", "ST"}:
                base_reg = (row.word >> 5) & 31
                offset = (row.word >> 10) & 0xFFF
                offset -= (offset & 0x800) * 2
                if ((registers[base_reg] + offset) & 0xFFFFFFFF) != row.aux or (
                    row.kind == "ST" and registers[row.word & 31] != row.data
                ):
                    raise ValueError(f"Incorrect address or Store operand in B Case {case_id}")
                check_memory(row, memory, case_id)
            if row.kind == "MDU":
                left, right = registers[(row.word >> 5) & 31], registers[(row.word >> 10) & 31]
                opcode = row.word & 0xFFFF8000
                if opcode == 0x001D0000:
                    mdu_value = (left * right) >> 32
                elif opcode == 0x00210000:
                    mdu_value = left // right
                else:
                    mdu_value = left % right
                if mdu_value != row.data:
                    raise ValueError(f"B Case {case_id} MDU operands disagree with frozen Golden")
            if row.kind not in WB_EVENTS | {"ST", "BR"}:
                raise ValueError(f"Unexpected event {row.kind} in B Case {case_id}")
            next_pc = pc + 4
            if row.kind == "BR" and row.aux:
                next_pc = relocation[row.aux]
                displacement = (next_pc - pc) // 4
                word = (row.word & ~(0xFFFF << 10)) | ((displacement & 0xFFFF) << 10)
                row = replace(row, word=word, aux=next_pc)
            if row.kind == "BR":
                taken = registers[(row.word >> 5) & 31] == registers[row.word & 31]
                if taken != bool(row.aux):
                    raise ValueError(f"B Case {case_id} branch operands disagree with frozen Golden")
            if row.kind in WB_EVENTS and row.rd:
                registers[row.rd] = row.data
            image[index] = row.word
            rows.append(row)
            pc = next_pc
        if pc != end or not any(row.pc == relocation[target] for row in rows):
            raise ValueError(f"Incorrect termination or target in B Case {case_id}")
        if any(pc not in golden and (image[index] & 0xFFC00000) not in
               {0x29000000, 0x29400000, 0x29800000} for index, pc in enumerate(source_pcs)):
            raise ValueError(f"Unexpected wrong-path fixture in B Case {case_id}")
        yield Case(case_id, instruction, image, rows, relocation[target])

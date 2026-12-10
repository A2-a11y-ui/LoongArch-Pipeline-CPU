"""Verify and load the frozen A25 handoff without deriving Golden from the CPU."""

import csv
from dataclasses import dataclass
from hashlib import sha256
from pathlib import Path


SOURCE_HEAD = "4a53759fcea86f0a1bf7eef8fd5f83423c89978f"
HASH_MANIFEST_SHA256 = "e4707e05c66e5922633bd6aee76a7be56b5ff0d0415c6ea06e4da931643821f0"
PC_BASE = 0x1000
NOP = 0x02800000
HANDOFF = Path(__file__).resolve().parents[2] / "tb/personal_a/handoff_75"


def csv_rows(path):
    with path.open(newline="", encoding="utf-8-sig") as source:
        return list(csv.DictReader(source))


def require(condition, message):
    if not condition:
        raise ValueError(message)


@dataclass
class HandoffCase:
    case_id: int
    words: int
    image: list
    end: int
    rd: int
    value: int
    wb: list
    branch: list
    mdu: list
    trace: list
    gpr: list


def stream(filename, index, parse):
    cases = [[] for _ in range(75)]
    for row in csv_rows(HANDOFF / filename):
        case_id = int(row["CaseId"])
        require(0 <= case_id < len(cases), f"{filename} has unexpected case {case_id}")
        cases[case_id].append((int(row[index]), parse(row)))
    result = []
    for case_id, rows in enumerate(cases):
        rows.sort()
        require([i for i, _ in rows] == list(range(len(rows))),
                f"{filename} case {case_id} has missing or duplicate indices")
        result.append([payload for _, payload in rows])
    return result


def branch_row(row):
    target = int(row["Target"], 16)
    require(row["Taken"] in ("0", "1") and bool(int(row["Taken"])) == bool(target),
            f"Malformed branch record {row}")
    return int(row["PC"], 16), target


def load_handoff():
    manifest_path = HANDOFF / "sha256.csv"
    require(sha256(manifest_path.read_bytes()).hexdigest() == HASH_MANIFEST_SHA256,
            "A handoff hash manifest differs from the frozen archive")
    hashes = csv_rows(manifest_path)
    expected_files = {f"case{i:03d}.mem" for i in range(75)} | {
        "README.txt", "case_manifest.csv", "configurations.csv", "golden_wb.csv",
        "golden_branch.csv", "golden_mdu.csv", "golden_trace.csv", "golden_gpr.csv",
    }
    require({row["File"] for row in hashes} == expected_files and len(hashes) == len(expected_files),
            "Unexpected A handoff contents")
    for row in hashes:
        path = HANDOFF / row["File"]
        require(sha256(path.read_bytes()).hexdigest() == row["SHA256"].lower(),
                f"A handoff hash mismatch for {path.name}")
    wb = stream("golden_wb.csv", "Index",
                lambda row: (int(row["PC"], 16), int(row["Rd"]), int(row["Data"], 16)))
    branch = stream("golden_branch.csv", "Index", branch_row)
    mdu = stream("golden_mdu.csv", "Index",
                 lambda row: (int(row["PC"], 16), int(row["Op"]), int(row["A"], 16),
                              int(row["B"], 16), int(row["Result"], 16)))
    trace = stream("golden_trace.csv", "Index", lambda row: (int(row["PC"], 16), int(row["Word"], 16)))
    gpr = stream("golden_gpr.csv", "Rd", lambda row: int(row["Data"], 16))
    manifest = csv_rows(HANDOFF / "case_manifest.csv")
    require([int(row["CaseId"]) for row in manifest] == list(range(75)),
            "A Manifest must specify every ID 0 through 74 exactly once")
    instructions = [row["Instruction"] for row in manifest[::3]]
    require(len(set(instructions)) == 25, "A instruction groups must be unique")
    cases = {}
    for case_id, row in enumerate(manifest):
        def check(condition, message):
            require(condition, f"A handoff case {case_id} {message}")

        filename = f"case{case_id:03d}.mem"
        check(row["SourceHead"] == SOURCE_HEAD and row["Mem"] == filename, "has invalid provenance")
        check(row["Instruction"] == instructions[case_id // 3] and row["Variant"] == f"V{case_id % 3}",
              "has invalid instruction/variant mapping")
        check(row["Status"] == "PASS", "has no frozen PASS evidence")
        image = [int(value, 16) for value in (HANDOFF / filename).read_text().splitlines() if value]
        words, rom_words = int(row["ProgramWords"]), int(row["RomWords"])
        end = int(row["EndPC"], 16)
        check(int(row["PCBase"], 16) == PC_BASE and 0 < words <= 256 and end == PC_BASE + 4 * words,
              "has an inconsistent executable window")
        check(rom_words == len(image) == ((words + 3) & ~3) and image[words:] == [NOP] * (rom_words - words),
              "has invalid Cache Line padding")
        check(int(row["RetireCount"]) == len(trace[case_id]), "has an inconsistent retirement count")
        check(all(int(row[key]) == 0 for key in ("StoreCount", "DmemCount", "FaultCount")),
              "requires a Store, DMEM or Fault stream absent from the handoff")
        check(int(row["WBCount"]) == len(wb[case_id]) and int(row["BranchCount"]) == len(branch[case_id]) and
              int(row["MduStartCount"]) == int(row["MduResultCount"]) == len(mdu[case_id]),
              "has inconsistent event counts")
        check(int(row["RedirectCount"]) == sum(target != 0 for _, target in branch[case_id]),
              "has an inconsistent redirect count")
        if len(branch[case_id]) == 1:
            pc, target = branch[case_id][0]
            check(int(row["BranchPC"], 16) == pc and int(row["Taken"]) == int(bool(target)) and
                  int(row["BranchTarget"], 16) == target, "has inconsistent branch metadata")
        else:
            check(not any(row[key] for key in ("BranchPC", "Taken", "BranchTarget")),
                  "has unexpected single-branch metadata")
        pcs = {pc for pc, _ in trace[case_id]}
        check(all(PC_BASE <= pc < end and pc % 4 == 0 and image[(pc - PC_BASE) // 4] == inst
                  for pc, inst in trace[case_id]), "retirement differs from ROM")
        check(all(pc in pcs and 0 < rd < 32 for pc, rd, _ in wb[case_id]), "has invalid WB fields")
        check(all(pc in pcs and (not target or PC_BASE <= target <= end and target % 4 == 0)
                  for pc, target in branch[case_id]), "has invalid Branch fields")
        check(all(pc in pcs and op in (0, 1, 3, 5) for pc, op, *_ in mdu[case_id]), "has invalid MDU fields")
        rd, value = int(row["TargetRd"]), int(row["TargetData"], 16)
        check(len(gpr[case_id]) == 32 and gpr[case_id][0] == 0 and 0 < rd < 32 and gpr[case_id][rd] == value,
              "has inconsistent GPR or display Golden")
        cases[case_id] = HandoffCase(case_id, words, image, end, rd, value, wb[case_id],
                                     branch[case_id], mdu[case_id], trace[case_id], gpr[case_id])
    totals = tuple(sum(len(getattr(case, name)) for case in cases.values())
                   for name in ("wb", "branch", "mdu", "trace", "gpr"))
    require(totals == (320, 43, 16, 357, 2400), f"Unexpected A handoff totals {totals}")
    return cases

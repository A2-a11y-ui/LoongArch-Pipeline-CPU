"""Export unique formal A/B case verdicts and dynamic V2 measurements from XSim."""

import argparse
import csv
from pathlib import Path
import re


def read_log(path):
    data = path.read_bytes()
    return data.decode("utf-16" if data.startswith((b"\xff\xfe", b"\xfe\xff")) else "utf-8-sig")


def fields(line):
    return dict(re.findall(r"(\w+)=(\w+)", line))


def write_rows(path, rows):
    with path.open("w", encoding="ascii", newline="") as output:
        writer = csv.DictWriter(output, fieldnames=list(rows[0]), lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def summarize(run, output):
    counts = ("RETIRE", "WB", "BR", "MDU", "GPR")
    verdicts, performance = {}, {}
    for test, owner in (("a75_g31v", "A"), ("b25_v0", "B"), ("b25_v12", "B")):
        log = read_log(run / f"{test}.sim.txt")
        if not re.search(r"^ALL TESTS PASSED\b", log, re.M) or re.search(r"^(FAIL|FATAL|ERROR)\b", log, re.M):
            raise ValueError(f"{test} has no clean XSim verdict")
        for line in log.splitlines():
            if line.startswith(f"{owner} V2 PERF ID="):
                item = fields(line)
                case_id = int(item["ID"])
                if case_id in performance or case_id not in range(2, 75, 3):
                    raise ValueError(f"Unexpected V2 performance record {line}")
                performance[case_id] = {name: int(value) for name, value in item.items()}
            elif re.match(rf"^{owner} V[012] ID=\d+ PASS=", line):
                item = fields(line)
                case_id = int(item["ID"])
                if item["PASS"] != "1" or (case_id < 75) != (owner == "A"):
                    raise ValueError(f"Invalid case verdict {line}")
                data = {key: int(item[key]) for key in counts}
                data["STORE"] = int(item["STORE"]) if owner == "B" else 0
                verdict = dict(ID=case_id, Owner=owner, Variant=case_id % 3, Status="PASS",
                               Value=item["VALUE"], **data)
                if case_id in verdicts and verdicts[case_id] != verdict:
                    raise ValueError(f"Rerun changed case {case_id} verdict")
                verdicts[case_id] = verdict
    if set(verdicts) != set(range(150)) or set(performance) != set(range(2, 75, 3)):
        raise ValueError("Missing formal cases or A V2 performance rows")
    output.mkdir(parents=True, exist_ok=True)
    write_rows(output / "cases.csv", [verdicts[i] for i in sorted(verdicts)])
    write_rows(output / "a_v2_dynamic_cycles.csv", [performance[i] for i in sorted(performance)])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run", type=Path, help="isolated run.ps1 simulation directory")
    parser.add_argument("output", type=Path, help="directory for the two CSVs")
    args = parser.parse_args()
    summarize(args.run, args.output)


if __name__ == "__main__":
    main()

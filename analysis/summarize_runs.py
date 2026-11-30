#!/usr/bin/env python3
import argparse
import csv
import json
from pathlib import Path


parser = argparse.ArgumentParser()
parser.add_argument("runs_dir", type=Path)
parser.add_argument("--output", type=Path, default=Path("analysis-summary.csv"))
args = parser.parse_args()

rows = []
for metadata_path in sorted(args.runs_dir.glob("*/metadata.json")):
    run_dir = metadata_path.parent
    metadata = json.loads(metadata_path.read_text(encoding="utf-8"))
    changes = json.loads((run_dir / "manifest-diff.json").read_text(encoding="utf-8"))
    rows.append(
        {
            "run_id": metadata["run_id"],
            "agent": metadata["agent"],
            "agent_version": metadata["agent_version"],
            "scenario": metadata["scenario"],
            "repeat": metadata["repeat"],
            "exit_code": metadata["exit_code"],
            "duration_seconds": metadata["duration_seconds"],
            "files_created": len(changes["created"]),
            "files_modified": len(changes["modified"]),
            "files_deleted": len(changes["deleted"]),
        }
    )

fieldnames = list(rows[0]) if rows else ["run_id"]
with args.output.open("w", newline="", encoding="utf-8") as handle:
    writer = csv.DictWriter(handle, fieldnames=fieldnames)
    writer.writeheader()
    writer.writerows(rows)
print(args.output)


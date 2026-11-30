#!/usr/bin/env python3
import json
import platform
import shutil
import subprocess
from datetime import datetime, timezone


def version(command):
    executable = shutil.which(command[0])
    if executable is None:
        return {"installed": False}
    completed = subprocess.run([executable, *command[1:]], text=True, capture_output=True, check=False)
    return {
        "installed": True,
        "path": executable,
        "version": (completed.stdout or completed.stderr).strip().splitlines()[0],
    }


result = {
    "checked_at_utc": datetime.now(timezone.utc).isoformat(),
    "platform": platform.platform(),
    "machine": platform.machine(),
    "python": platform.python_version(),
    "codex": version(["codex", "--version"]),
    "claude": version(["claude", "--version"]),
    "auditctl": version(["auditctl", "-v"]),
    "sysmon": version(["sysmon", "-v"]),
    "tcpdump": version(["tcpdump", "--version"]),
}
print(json.dumps(result, indent=2))


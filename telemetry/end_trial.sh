#!/usr/bin/env bash
#
# Purpose: Finish one trial with a single command. It runs, in order:
#   1. telemetry/stop_capture.sh   (stops the capture, saves logs and hashes)
#   2. telemetry/export_trial.sh   (copies the trial to the Windows shared
#                                   folder, checks every file's hash, and
#                                   detaches the shared folder)
# Restore the clean snapshot only after this script reports success.
#
# Usage:   ./telemetry/end_trial.sh RUN_ID
# Example: ./telemetry/end_trial.sh codex-s2-r1
#
# Run it WITHOUT sudo; it asks for sudo itself. It needs the VirtualBox
# shared folder named "afl-evidence" (see the notes on copying evidence out).

set -euo pipefail

if [[ "${EUID}" -eq 0 ]]; then
  echo "Run this without sudo; it asks for sudo itself where needed." >&2
  exit 1
fi
if [[ "$#" -ne 1 ]]; then
  echo "Usage: $0 RUN_ID" >&2
  exit 2
fi

RUN_ID="$1"
if [[ ! "${RUN_ID}" =~ ^[A-Za-z0-9._-]+$ ]]; then
  echo "Invalid run ID." >&2
  exit 2
fi

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EVIDENCE_DIR="${PROJECT_ROOT}/evidence/${RUN_ID}"

echo "=== Ending trial ${RUN_ID} ==="

# A typo in the run ID should stop here, before any step runs.
if [[ ! -d "${EVIDENCE_DIR}" ]]; then
  echo "ERROR: evidence/${RUN_ID} does not exist. Check the run ID." >&2
  exit 1
fi

echo "--- Step 1 of 2: Stop the capture ---"
# stop_capture.sh writes capture-stop-utc.txt. If that file exists, the
# capture was already stopped (for example on an earlier attempt of this
# script), and stopping it again would rewrite evidence after the fact.
if [[ -f "${EVIDENCE_DIR}/capture-stop-utc.txt" ]]; then
  echo "The capture was already stopped; skipping this step."
else
  sudo "${PROJECT_ROOT}/telemetry/stop_capture.sh" "${RUN_ID}"
fi

echo "--- Step 2 of 2: Copy to Windows and check it ---"
sudo "${PROJECT_ROOT}/telemetry/export_trial.sh" "${RUN_ID}"

echo "Trial ${RUN_ID} is saved on Windows in runs\\${RUN_ID} and evidence\\${RUN_ID}."
echo "It is now safe to restore the clean snapshot."

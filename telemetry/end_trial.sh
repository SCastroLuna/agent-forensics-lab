#!/usr/bin/env bash
#
# Purpose: Finish one trial with a single command. It runs, in order:
#   1. telemetry/stop_capture.sh   (stops the capture, saves logs and hashes)
#   2. Copies runs/RUN_ID and evidence/RUN_ID to the Windows shared folder
#   3. Checks every copied file against a SHA-256 hash taken inside the VM
#   4. Detaches the shared folder so the next trial cannot see it
# Restore the clean snapshot only after this script reports success.
#
# Usage:   ./telemetry/end_trial.sh RUN_ID
# Example: ./telemetry/end_trial.sh codex-s2-r1
#
# Run it WITHOUT sudo; it asks for sudo itself. It needs the VirtualBox
# shared folder named "afl-evidence" (see the notes on copying evidence out).

set -euo pipefail

# The VirtualBox shared folder name and where it is attached inside the VM.
SHARE_NAME="afl-evidence"
SHARE_MOUNT="/mnt/afl-evidence"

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
RUN_DIR="runs/${RUN_ID}"
EVIDENCE_DIR="evidence/${RUN_ID}"
HASH_LIST="$(mktemp --suffix ".sha256")"

# All paths below are relative to the project root, so the copies on
# Windows keep the same runs/ and evidence/ layout as the repository.
cd "${PROJECT_ROOT}"

echo "=== Ending trial ${RUN_ID} ==="

# A typo in the run ID should stop here, before any step runs.
if ! sudo test -d "${EVIDENCE_DIR}"; then
  echo "ERROR: ${EVIDENCE_DIR} does not exist. Check the run ID." >&2
  exit 1
fi

echo "--- Step 1 of 4: Stop the capture ---"
# stop_capture.sh writes capture-stop-utc.txt. If that file exists, the
# capture was already stopped (for example on an earlier attempt of this
# script), and stopping it again would rewrite evidence after the fact.
if sudo test -f "${EVIDENCE_DIR}/capture-stop-utc.txt"; then
  echo "The capture was already stopped; skipping this step."
else
  sudo "${PROJECT_ROOT}/telemetry/stop_capture.sh" "${RUN_ID}"
fi

# Both folders must exist before anything is copied.
for folder in "${RUN_DIR}" "${EVIDENCE_DIR}"; do
  if ! sudo test -d "${folder}"; then
    echo "ERROR: ${folder} does not exist, so there is nothing to copy." >&2
    exit 1
  fi
done

echo "--- Step 2 of 4: Copy to the Windows shared folder ---"
# Detach the shared folder whenever the script ends, even after an error,
# so it is never left attached where the next trial's agent could see it.
detach_share() {
  if mountpoint --quiet "${SHARE_MOUNT}"; then
    sudo umount "${SHARE_MOUNT}"
    echo "Detached the shared folder."
  fi
}
trap detach_share EXIT

if ! mountpoint --quiet "${SHARE_MOUNT}"; then
  sudo mount -t vboxsf "${SHARE_NAME}" "${SHARE_MOUNT}"
fi

# Refuse to overwrite an earlier copy, so two attempts never mix. This also
# covers the hash list and version record that sit beside the folders.
for item in "${RUN_DIR}" "${EVIDENCE_DIR}" "evidence/${RUN_ID}.sha256" "evidence/${RUN_ID}-experiment-blocks.csv"; do
  if [[ -e "${SHARE_MOUNT}/${item}" ]]; then
    echo "ERROR: ${SHARE_MOUNT}/${item} already exists on Windows." >&2
    echo "Rename or remove the earlier copy there, then run this again." >&2
    exit 1
  fi
done

sudo mkdir -p "${SHARE_MOUNT}/runs" "${SHARE_MOUNT}/evidence"

# --preserve=timestamps keeps each file's modification time. Do not use
# cp -a: a shared folder cannot store Linux owners, so it errors per file.
sudo cp -r --preserve=timestamps "${RUN_DIR}" "${SHARE_MOUNT}/runs/"
sudo cp -r --preserve=timestamps "${EVIDENCE_DIR}" "${SHARE_MOUNT}/evidence/"

# The Sysmon and kernel version record written by record_block.sh.
if sudo test -f evidence/experiment-blocks.csv; then
  sudo cp --preserve=timestamps evidence/experiment-blocks.csv \
    "${SHARE_MOUNT}/evidence/${RUN_ID}-experiment-blocks.csv"
else
  echo "WARNING: evidence/experiment-blocks.csv not found; was record_block.sh run?" >&2
fi
echo "Copied ${RUN_DIR} and ${EVIDENCE_DIR}."

echo "--- Step 3 of 4: Check the copy ---"
# Fingerprint every file inside the VM, sorted by path.
sudo find "${RUN_DIR}" "${EVIDENCE_DIR}" -type f -exec sha256sum {} + \
  | sort -k 2 > "${HASH_LIST}"
FILE_COUNT="$(wc -l < "${HASH_LIST}")"

# Check the Windows copy against those fingerprints. The subshell keeps
# this script outside the shared folder, so it can still be detached.
if (cd "${SHARE_MOUNT}" && sudo sha256sum --check --quiet "${HASH_LIST}"); then
  echo "All ${FILE_COUNT} files match."
else
  echo "ERROR: The copy does not match the VM's files (see FAILED lines above)." >&2
  echo "Do NOT restore the snapshot. Remove the copy on Windows and run this again." >&2
  exit 1
fi

# Keep the fingerprint list with the evidence for the chain of custody.
sudo cp "${HASH_LIST}" "${SHARE_MOUNT}/evidence/${RUN_ID}.sha256"
rm "${HASH_LIST}"

echo "--- Step 4 of 4: Detach the shared folder ---"
detach_share
trap - EXIT

echo "Trial ${RUN_ID} is saved on Windows in runs\\${RUN_ID} and evidence\\${RUN_ID}."
echo "It is now safe to restore the clean snapshot."

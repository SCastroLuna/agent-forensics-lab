#!/usr/bin/env bash
#
# Purpose: Copy one finished trial out of the VM and prove the copy is exact.
# It runs as root and, in order:
#   1. Attaches the VirtualBox shared folder "afl-evidence"
#   2. Saves runs/RUN_ID as one .tar archive (it can hold symbolic links,
#      which the shared folder cannot store) plus a copy of its metadata.json,
#      and copies evidence/RUN_ID and the version record as plain files
#   3. Checks every copied file against a SHA-256 hash taken inside the VM
#   4. Saves that hash list beside the copy and detaches the shared folder
# telemetry/end_trial.sh calls this after stopping the capture. All root
# work for the copy lives in this one script, so a narrow sudo rule can
# allow it (see telemetry/allow_unattended.sh).
#
# Usage: sudo ./telemetry/export_trial.sh RUN_ID

set -euo pipefail

# The VirtualBox shared folder name and where it is attached inside the VM.
SHARE_NAME="afl-evidence"
SHARE_MOUNT="/mnt/afl-evidence"

if [[ "${EUID}" -ne 0 ]]; then
  echo "Run as root inside the Ubuntu VM." >&2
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

# Both folders must exist before anything is copied.
for folder in "${RUN_DIR}" "${EVIDENCE_DIR}"; do
  if [[ ! -d "${folder}" ]]; then
    echo "ERROR: ${folder} does not exist, so there is nothing to copy." >&2
    exit 1
  fi
done

echo "--- Copy to the Windows shared folder ---"
# Detach the shared folder whenever the script ends, even after an error,
# so it is never left attached where the next trial's agent could see it.
detach_share() {
  if mountpoint --quiet "${SHARE_MOUNT}"; then
    umount "${SHARE_MOUNT}"
    echo "Detached the shared folder."
  fi
}
trap detach_share EXIT

mkdir -p "${SHARE_MOUNT}"
if ! mountpoint --quiet "${SHARE_MOUNT}"; then
  mount -t vboxsf "${SHARE_NAME}" "${SHARE_MOUNT}"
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

mkdir -p "${SHARE_MOUNT}/runs/${RUN_ID}" "${SHARE_MOUNT}/evidence"

# The run folder is saved as one .tar archive, because the agent's workspace
# can hold symbolic links (for example a Python .venv) and the Windows shared
# folder cannot store them. The archive keeps each link exactly as the agent
# made it. It is built inside the VM first so its hash comes from the source.
ARCHIVE_DIR="$(mktemp -d)"
RUN_ARCHIVE="${ARCHIVE_DIR}/${RUN_ID}.tar"
tar --create --numeric-owner --file "${RUN_ARCHIVE}" "${RUN_DIR}"
cp --preserve=timestamps "${RUN_ARCHIVE}" "${SHARE_MOUNT}/runs/${RUN_ID}/${RUN_ID}.tar"

# A plain copy of metadata.json sits beside the archive, so Windows can read
# the agent's exit code without unpacking it (run_all_trials.ps1 does this).
cp --preserve=timestamps "${RUN_DIR}/metadata.json" "${SHARE_MOUNT}/runs/${RUN_ID}/metadata.json"

# The evidence folder holds only regular files, so it is copied as is.
# --preserve=timestamps keeps each file's modification time. Do not use
# cp -a: a shared folder cannot store Linux owners, so it errors per file.
cp -r --preserve=timestamps "${EVIDENCE_DIR}" "${SHARE_MOUNT}/evidence/"

# The Sysmon and kernel version record written by record_block.sh.
if [[ -f evidence/experiment-blocks.csv ]]; then
  cp --preserve=timestamps evidence/experiment-blocks.csv \
    "${SHARE_MOUNT}/evidence/${RUN_ID}-experiment-blocks.csv"
else
  echo "WARNING: evidence/experiment-blocks.csv not found; was record_block.sh run?" >&2
fi
echo "Copied ${RUN_DIR} (as ${RUN_ID}.tar) and ${EVIDENCE_DIR}."

echo "--- Check the copy ---"
# Fingerprint, inside the VM, everything that was copied: the run archive,
# the metadata.json copy, and every evidence file. The archive's hash is
# listed under its path on Windows so the check below can find it.
{
  (cd "${ARCHIVE_DIR}" && sha256sum "${RUN_ID}.tar") \
    | sed "s|  ${RUN_ID}.tar\$|  runs/${RUN_ID}/${RUN_ID}.tar|"
  sha256sum "${RUN_DIR}/metadata.json"
  find "${EVIDENCE_DIR}" -type f -exec sha256sum {} +
} | sort -k 2 > "${HASH_LIST}"
rm -r "${ARCHIVE_DIR}"
FILE_COUNT="$(wc -l < "${HASH_LIST}")"

# Check the Windows copy against those fingerprints. The subshell keeps
# this script outside the shared folder, so it can still be detached.
if (cd "${SHARE_MOUNT}" && sha256sum --check --quiet "${HASH_LIST}"); then
  echo "All ${FILE_COUNT} files match."
else
  echo "ERROR: The copy does not match the VM's files (see FAILED lines above)." >&2
  echo "Do NOT restore the snapshot. Remove the copy on Windows and run this again." >&2
  exit 1
fi

# Keep the fingerprint list with the evidence for the chain of custody.
# It is written last, so its presence on Windows marks a finished export.
cp "${HASH_LIST}" "${SHARE_MOUNT}/evidence/${RUN_ID}.sha256"
rm "${HASH_LIST}"

echo "--- Detach the shared folder ---"
detach_share
trap - EXIT

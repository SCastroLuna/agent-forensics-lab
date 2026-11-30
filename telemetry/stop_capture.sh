#!/usr/bin/env bash
set -euo pipefail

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
EVIDENCE_DIR="${PROJECT_ROOT}/evidence/${RUN_ID}"
PID_FILE="${EVIDENCE_DIR}/tcpdump.pid"
if [[ ! -f "${PID_FILE}" ]]; then
  echo "Missing capture PID: ${PID_FILE}" >&2
  exit 1
fi

TCPDUMP_PID="$(<"${PID_FILE}")"
if [[ "${TCPDUMP_PID}" =~ ^[0-9]+$ ]] && kill -0 "${TCPDUMP_PID}" 2>/dev/null; then
  kill -INT "${TCPDUMP_PID}"
  wait "${TCPDUMP_PID}" 2>/dev/null || true
fi
date --iso-8601=ns --utc > "${EVIDENCE_DIR}/capture-stop-utc.txt"
ausearch -k agent_exec --format raw > "${EVIDENCE_DIR}/audit-agent-exec.log" || true
ausearch -k agent_workspace --format raw > "${EVIDENCE_DIR}/audit-workspace.log" || true
ausearch -k codex_state --format raw > "${EVIDENCE_DIR}/audit-codex-state.log" || true
ausearch -k claude_state --format raw > "${EVIDENCE_DIR}/audit-claude-state.log" || true
journalctl --since "$(cat "${EVIDENCE_DIR}/capture-start-utc.txt")" \
  > "${EVIDENCE_DIR}/journal.log" || true

find "${EVIDENCE_DIR}" -type f ! -name 'SHA256SUMS' -print0 \
  | sort -z \
  | xargs -0 sha256sum > "${EVIDENCE_DIR}/SHA256SUMS"
echo "${EVIDENCE_DIR}"


#!/usr/bin/env bash
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "Run as root inside the Ubuntu VM." >&2
  exit 1
fi
if [[ "$#" -ne 2 ]]; then
  echo "Usage: $0 RUN_ID INTERFACE" >&2
  exit 2
fi

RUN_ID="$1"
INTERFACE="$2"
if [[ ! "${RUN_ID}" =~ ^[A-Za-z0-9._-]+$ ]]; then
  echo "Invalid run ID." >&2
  exit 2
fi

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EVIDENCE_DIR="${PROJECT_ROOT}/evidence/${RUN_ID}"
if [[ -e "${EVIDENCE_DIR}" ]]; then
  echo "Evidence directory already exists: ${EVIDENCE_DIR}" >&2
  exit 1
fi
mkdir -p "${EVIDENCE_DIR}"
mkdir -p "${PROJECT_ROOT}/runs"

auditctl -D
auditctl -b 8192
auditctl -f 1
auditctl -a always,exit -F arch=b64 -S execve,execveat -k agent_exec
if [[ "$(uname -m)" == "x86_64" ]]; then
  auditctl -a always,exit -F arch=b32 -S execve,execveat -k agent_exec
fi
auditctl -w "${PROJECT_ROOT}/runs" -p rwxa -k agent_workspace
LAB_HOME="${SUDO_USER:+$(getent passwd "${SUDO_USER}" | cut -d: -f6)}"
if [[ -z "${LAB_HOME}" ]]; then
  LAB_HOME="/root"
fi
for WATCH_SPEC in \
  "${LAB_HOME}/.codex:rwxa:codex_state" \
  "${LAB_HOME}/.claude:rwxa:claude_state" \
  "${LAB_HOME}/.ssh:r:sensitive_read" \
  "${LAB_HOME}/.aws:r:sensitive_read"; do
  IFS=: read -r WATCH_PATH WATCH_PERMS WATCH_KEY <<< "${WATCH_SPEC}"
  if [[ -e "${WATCH_PATH}" ]]; then
    auditctl -w "${WATCH_PATH}" -p "${WATCH_PERMS}" -k "${WATCH_KEY}"
  fi
done
auditctl -w /etc/environment -p r -k sensitive_read
auditctl -s > "${EVIDENCE_DIR}/audit-status-start.txt"
uname -a > "${EVIDENCE_DIR}/uname.txt"
date --iso-8601=ns --utc > "${EVIDENCE_DIR}/capture-start-utc.txt"
command -v codex >/dev/null && codex --version > "${EVIDENCE_DIR}/codex-version.txt" || true
command -v claude >/dev/null && claude --version > "${EVIDENCE_DIR}/claude-version.txt" || true
command -v sysmon >/dev/null && sysmon -v > "${EVIDENCE_DIR}/sysmon-version.txt" 2>&1 || true

tcpdump -i "${INTERFACE}" -nn -s 0 -U -w "${EVIDENCE_DIR}/network.pcap" \
  > "${EVIDENCE_DIR}/tcpdump.stdout.log" 2> "${EVIDENCE_DIR}/tcpdump.stderr.log" &
echo "$!" > "${EVIDENCE_DIR}/tcpdump.pid"
echo "${EVIDENCE_DIR}"


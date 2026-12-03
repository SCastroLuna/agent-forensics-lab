#!/usr/bin/env bash
#
# Purpose: Let the lab user run the four trial scripts that need root
# without typing a password, so windows/run_all_trials.ps1 can run every
# trial unattended through VirtualBox. Only these scripts are allowed:
#   record_block.sh, start_capture.sh, stop_capture.sh, export_trial.sh
# Every other sudo command still asks for the password.
#
# Usage: sudo ./telemetry/allow_unattended.sh
# Undo:  sudo rm /etc/sudoers.d/afl-trials
#
# Run it once, then take a new clean snapshot so every trial has the rule.
# Note: anything running as the lab user, including an agent during a trial,
# can also run these four scripts as root. Codex's sandbox cannot write to
# telemetry/, so it cannot change what those scripts do.

set -euo pipefail

if [[ "${EUID}" -ne 0 || -z "${SUDO_USER:-}" ]]; then
  echo "Run this with sudo from the lab user's account." >&2
  exit 1
fi

TELEMETRY="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RULE_FILE="/etc/sudoers.d/afl-trials"
DRAFT="$(mktemp)"

# One rule, full paths only, for the user who ran sudo.
cat > "${DRAFT}" <<EOF
# Written by telemetry/allow_unattended.sh for unattended lab trials.
${SUDO_USER} ALL=(root) NOPASSWD: ${TELEMETRY}/record_block.sh, ${TELEMETRY}/start_capture.sh, ${TELEMETRY}/stop_capture.sh, ${TELEMETRY}/export_trial.sh
EOF

# A broken sudoers file can lock sudo out entirely, so check it first and
# only install it if visudo accepts it.
visudo --check --file "${DRAFT}"
install --mode 0440 --owner root --group root "${DRAFT}" "${RULE_FILE}"
rm "${DRAFT}"

echo "Installed ${RULE_FILE}:"
cat "${RULE_FILE}"
echo "Check it with: sudo -l   (as ${SUDO_USER})"
echo "Now shut down and take a new clean snapshot."

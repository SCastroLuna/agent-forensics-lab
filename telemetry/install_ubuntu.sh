#!/usr/bin/env bash
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "Run this script as root inside the Ubuntu VM." >&2
  exit 1
fi

if [[ ! -f /etc/os-release ]] || ! grep -q '^ID=ubuntu' /etc/os-release; then
  echo "This installer supports Ubuntu only." >&2
  exit 1
fi

apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y \
  auditd audispd-plugins jq python3 python3-venv python3-pip tcpdump rsyslog git

systemctl enable --now auditd rsyslog
echo "Base collectors installed. Install Sysmon for Linux separately from Microsoft's official repository."


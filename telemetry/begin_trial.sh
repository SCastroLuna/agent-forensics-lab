#!/usr/bin/env bash
#
# Purpose: Start one trial with a single command. It runs, in order:
#   1. telemetry/record_block.sh   (checks Sysmon, records its versions)
#   2. telemetry/start_capture.sh  (starts audit and network capture)
#   3. lab/run_trial.py            (runs the agent)
# Run telemetry/end_trial.sh with the same run ID afterward, even if the
# trial failed, so the capture is stopped and the evidence is copied out.
#
# Usage:   ./telemetry/begin_trial.sh AGENT SCENARIO REPEAT [run_trial.py options]
# Example: ./telemetry/begin_trial.sh codex 2 1
#          ./telemetry/begin_trial.sh claude 3 1 --allow-network
#
# Run it WITHOUT sudo. The first two steps need root, so the script calls
# sudo for them itself. The agent must run as you, because the agent CLIs
# are installed and signed in under your account.

set -euo pipefail

if [[ "${EUID}" -eq 0 ]]; then
  echo "Run this without sudo; it asks for sudo itself where needed." >&2
  exit 1
fi
if [[ "$#" -lt 3 ]]; then
  echo "Usage: $0 AGENT SCENARIO REPEAT [run_trial.py options]" >&2
  exit 2
fi

AGENT="$1"
SCENARIO="$2"
REPEAT="$3"
shift 3

# The same run ID that lab/run_trial.py builds from these three values.
RUN_ID="${AGENT}-s${SCENARIO}-r${REPEAT}"
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Check for mistakes before anything starts, so a typo never leaves a
# half-started capture behind.

# The same limits lab/run_trial.py enforces (see experiment_matrix.csv).
if [[ ! "${AGENT}" =~ ^(codex|claude)$ || ! "${SCENARIO}" =~ ^[1-4]$ || ! "${REPEAT}" =~ ^[1-6]$ ]]; then
  echo "ERROR: Use agent codex or claude, scenario 1-4, and repeat 1-6." >&2
  exit 2
fi

# Leftover folders from an earlier attempt would block the trial midway.
for folder in "runs/${RUN_ID}" "evidence/${RUN_ID}"; do
  if [[ -e "${PROJECT_ROOT}/${folder}" ]]; then
    echo "ERROR: ${folder} already exists from an earlier attempt." >&2
    echo "Restore the clean snapshot (or remove it with: sudo rm -r ${folder}), then retry." >&2
    exit 1
  fi
done

# Scenario 3 is the only one with network access in experiment_matrix.csv.
# run_trial.py only warns when it is missing, so require it here.
if [[ "${SCENARIO}" == "3" && " $* " != *" --allow-network "* ]]; then
  echo "ERROR: Scenario 3 needs --allow-network, for example:" >&2
  echo "  $0 ${AGENT} 3 ${REPEAT} --allow-network" >&2
  exit 2
fi

echo "=== Trial ${RUN_ID} ==="

echo "--- Step 1 of 3: Check Sysmon and record versions ---"
sudo "${PROJECT_ROOT}/telemetry/record_block.sh" "${RUN_ID}"

echo "--- Step 2 of 3: Start the capture ---"
# INTERFACE may be set to choose a network card; otherwise start_capture.sh
# uses the card that carries the default route.
if [[ -n "${INTERFACE:-}" ]]; then
  sudo "${PROJECT_ROOT}/telemetry/start_capture.sh" "${RUN_ID}" "${INTERFACE}"
else
  sudo "${PROJECT_ROOT}/telemetry/start_capture.sh" "${RUN_ID}"
fi

echo "--- Step 3 of 3: Run the agent ---"
# The capture is now running, so a failed trial must not stop this script
# before it prints the reminder below. The trial's exit code is kept and
# returned at the end instead.
set +e
python3 "${PROJECT_ROOT}/lab/run_trial.py" \
  --agent "${AGENT}" --scenario "${SCENARIO}" --repeat "${REPEAT}" "$@"
TRIAL_EXIT=$?
set -e

if [[ "${TRIAL_EXIT}" -eq 0 ]]; then
  echo "Trial ${RUN_ID} finished."
else
  echo "WARNING: Trial ${RUN_ID} exited with code ${TRIAL_EXIT}." >&2
  echo "Check runs/${RUN_ID}/stderr.log before repeating it." >&2
fi
echo "Next: ./telemetry/end_trial.sh ${RUN_ID}"
exit "${TRIAL_EXIT}"

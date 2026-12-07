#!/bin/bash
# Measures Mitty's CPU use in each behaviour: launches build/Mitty.app held in one scenario
# (-MittyScenario), lets him settle, samples his CPU once a second with `top`, and prints the
# average and peak. Relaunches him normally at the end.
#
#   tools/measure_cpu.sh                  all scenarios, 60 s each
#   tools/measure_cpu.sh -s 30 walk run   only these, 30 s each
#   tools/measure_cpu.sh --app PATH       measure another build (e.g. /Applications/Mitty.app)
#
# Don't touch the mouse while it runs: he reacts to it. Builds first? No: run ./build.sh first.
set -euo pipefail
cd "$(dirname "$0")/.."

SECONDS_EACH=60
WARMUP=12
APP=build/Mitty.app
SCENARIOS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    -s) SECONDS_EACH="$2"; shift 2 ;;
    --app) APP="$2"; shift 2 ;;
    -h|--help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    sleep|idle|walk|run) SCENARIOS+=("$1"); shift ;;
    *) echo "Unknown argument: $1 (try --help)" >&2; exit 2 ;;
  esac
done
[[ ${#SCENARIOS[@]} -gt 0 ]] || SCENARIOS=(idle walk run sleep)
[[ -d "$APP" ]] || { echo "No $APP: run ./build.sh first." >&2; exit 1; }

quit_mitty() {
  pkill -x Mitty 2>/dev/null || true
  for _ in $(seq 30); do pgrep -x Mitty >/dev/null || return 0; sleep 0.1; done
  pkill -9 -x Mitty 2>/dev/null || true; sleep 0.3
}

printf "%-7s %8s %8s   (%s s each, %s)\n" scenario "avg CPU" "peak" "$SECONDS_EACH" "$APP"
for s in "${SCENARIOS[@]}"; do
  quit_mitty
  open -n "$APP" --args -MittyScenario "$s"
  sleep 1
  PID="$(pgrep -nx Mitty)"
  warm=$WARMUP
  [[ $s == sleep ]] && warm=$((WARMUP + 20))       # he walks to the Dock and lies down first
  sleep "$warm"
  # top's first sample covers no interval; drop it
  top -l $((SECONDS_EACH + 1)) -s 1 -pid "$PID" -stats cpu \
    | awk '/^%CPU/ {getline; n++; if (n > 1) { sum += $1; if ($1 > max) max = $1; k++ } }
           END { printf "%8.1f%% %7.1f%%\n", sum / k, max }' \
    | { read -r line; printf "%-7s %s\n" "$s" "$line"; }
done
quit_mitty
open "$APP"

#!/usr/bin/env bash
# QuizRadar — Fast Parallel Pre-Commit Quality Gate
# Runs static gates and `flutter analyze` concurrently (~3s), then executes the
# sharded test suite with `--no-pub --concurrency=4` (~20-25s).
set -euo pipefail

export PATH="$HOME/flutter/bin:$HOME/.local/bin:$PATH"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

declare -a NAMES=()
declare -a PIDS=()

run_gate() {
  local name="$1"
  shift
  NAMES+=("$name")
  "$@" >"$TMP_DIR/$name.log" 2>&1 &
  PIDS+=("$!")
}

run_gate "check_loc" ./tool/check_loc.sh --strict
run_gate "check_shards" python3 tool/check_test_shards.py
run_gate "build_icons" python3 tool/build_icons.py --check
run_gate "verify_site" python3 tool/verify_site.py
if command -v agent-kit >/dev/null 2>&1; then
  run_gate "spec_check" agent-kit spec check
fi
run_gate "analyze" flutter analyze --fatal-infos

failed=0
for i in "${!NAMES[@]}"; do
  name="${NAMES[$i]}"
  if wait "${PIDS[$i]}"; then
    echo "[PASS] $name"
  else
    echo "[FAIL] $name"
    cat "$TMP_DIR/$name.log"
    failed=1
  fi
done

if (( failed != 0 )); then
  exit 1
fi

flutter test --no-pub --concurrency=4 "$@"

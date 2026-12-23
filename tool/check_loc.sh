#!/usr/bin/env bash
# QuizRadar v7.0 — LOC Guard (`QG-LOC`)
# Verifies every production Dart file under lib/ stays <= 300 lines.
# Usage:
#   ./tool/check_loc.sh            # report violations (exit 0 in audit mode)
#   ./tool/check_loc.sh --strict   # fail non-zero if any file > 300 lines
set -euo pipefail

MAX_LOC=300
STRICT=false
if [[ "${1:-}" == "--strict" ]]; then
  STRICT=true
fi

violations=0
while IFS= read -r -d '' file; do
  lines=$(wc -l < "$file")
  if (( lines > MAX_LOC )); then
    printf "%4d  %s\n" "$lines" "$file"
    violations=$((violations + 1))
  fi
done < <(find lib -type f -name '*.dart' -print0 | sort -z)

if (( violations == 0 )); then
  echo "OK: 100% of lib/**/*.dart files are <= ${MAX_LOC} LOC."
  exit 0
fi

echo "Found ${violations} file(s) exceeding ${MAX_LOC} LOC."
if [[ "$STRICT" == "true" ]]; then
  exit 1
fi
exit 0

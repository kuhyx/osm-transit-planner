#!/usr/bin/env bash
# Runs every test and fails unless each line of each lib/ file is covered.
set -euo pipefail
cd "$(dirname "$0")/.."

fvm flutter test --coverage "$@"

missing=0
while IFS= read -r file; do
    if ! grep -qxF "SF:$file" coverage/lcov.info; then
        echo "never loaded by a test: $file"
        missing=1
    fi
done < <(find lib -name '*.dart' | sort)

awk -F'[:,]' '
    /^SF:/ { file = $2 }
    /^DA:/ { total++; if ($3 == 0) { print "not covered: " file ":" $2; bad++ } }
    END { printf "%d of %d lines covered\n", total - bad, total; exit bad > 0 }
' coverage/lcov.info
exit "$missing"

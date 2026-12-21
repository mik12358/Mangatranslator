#!/bin/bash
# Runs a command in CI. On failure, compiler errors become GitHub annotations,
# so they can be read without access to the full logs.
set -o pipefail
"$@" 2>&1 | tee /tmp/ci.log
status=${PIPESTATUS[0]}
if [ "$status" -ne 0 ]; then
  grep -E "^/[^:]+:[0-9]+:([0-9]+:)? error: " /tmp/ci.log | sort -u > /tmp/ci-errors.txt
  head -9 /tmp/ci-errors.txt | while IFS= read -r line; do
    file=$(printf '%s' "$line" | cut -d: -f1)
    num=$(printf '%s' "$line" | cut -d: -f2)
    msg=$(printf '%s' "$line" | sed -E 's/^[^:]+:[0-9]+:([0-9]+:)? error: //')
    echo "::error file=${file#"$PWD"/},line=$num::$msg"
  done
  {
    echo "Errors ($(wc -l < /tmp/ci-errors.txt)):"
    sed "s#$PWD/##" /tmp/ci-errors.txt | head -60
    echo "--- end of log ---"
    tail -25 /tmp/ci.log
  } | python3 -c "import sys; print('::error title=Log::' + sys.stdin.read().replace('%','%25').replace('\r','').replace('\n','%0A'))"
fi
exit "$status"

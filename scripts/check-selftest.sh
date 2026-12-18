#!/usr/bin/env bash
# Only tolerate Vision's known OCR failure on the virtual macOS runner.
set -euo pipefail
log=$1
status=$2
result=$(tail -n 1 "$log")
failures=$(grep '^FAIL ' "$log" || true)

if [ "$status" = 0 ] && [ "$result" = "RESULT: all passed" ] && [ -z "$failures" ]; then
    exit 0
fi
if [ "$status" = 1 ] && [ "$result" = "RESULT: 1 failure(s)" ] &&
   [ "$(grep -c '^FAIL ' "$log")" = 1 ] &&
   grep -Eq '^FAIL  Portuguese OCR — .*CRImageReaderError error 9([^0-9]|$)' <<<"$failures"; then
    echo "::warning::Portuguese OCR is unavailable on this VM. Verify it locally."
    exit 0
fi

echo "::error::Self-test failed or returned an incomplete result."
exit 1

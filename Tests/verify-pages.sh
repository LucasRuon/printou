#!/usr/bin/env bash
# Compare the deployed site, including screenshots, with the exact Pages artifact.
set -euo pipefail
url=${1%/}/
cd "${2:-site}"
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
while IFS= read -r -d '' file; do
    path=${file#./}
    if [ "$path" = index.html ]; then path=; fi
    status=$(curl --max-time 10 -sS -w '%{http_code}' -o "$tmp" "$url$path?rev=$GITHUB_SHA")
    if [ "$status" != 200 ]; then
        echo "$url$path returned HTTP $status" >&2
        exit 1
    fi
    cmp "$file" "$tmp"
done < <(find . -type f ! -name '.*' -print0)

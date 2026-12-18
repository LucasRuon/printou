#!/usr/bin/env bash
# Decide whether a commit needs a new GitHub release.
#   scripts/release-plan.sh <ref>         publish on main if the version has no tag
#   scripts/release-plan.sh <ref> <base>  reject PRs changing a released DMG unless
#                                         the no-release label sets RELEASE_PLAN_NO_RELEASE=1
# Write version, tag and publish to stdout and GITHUB_OUTPUT when available.
set -euo pipefail
cd "$(dirname "$0")/.."

# Files that affect the DMG or the installer published with it.
APP_PATHS=(Sources Resources Package.swift Package.resolved scripts/build.sh scripts/make-dmg.sh
           scripts/make-icon.swift scripts/dmg scripts/install.sh)

fail() { echo "::error::$*" >&2; exit 1; }
emit() {
    echo "$1"
    if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "$1" >> "$GITHUB_OUTPUT"; fi
}
has_tag() { git rev-parse --verify --quiet "refs/tags/$1" >/dev/null; }
touches_app() { ! git diff --quiet "$1" "$2" -- "${APP_PATHS[@]}"; }

[ $# -ge 1 ] && [ $# -le 2 ] || fail "usage: scripts/release-plan.sh <ref> [<base>]"
head=$1
base=${2:-}

version=$(git show "$head:Resources/Info.plist" | plutil -extract CFBundleShortVersionString raw -o - - 2>/dev/null) \
    || fail "CFBundleShortVersionString missing from Resources/Info.plist."
[[ "$version" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || fail "Invalid version in Info.plist: $version"
tag="v$version"
emit "version=$version"
emit "tag=$tag"

if [ -n "$base" ]; then
    merge_base=$(git merge-base "$base" "$head")
    if touches_app "$merge_base" "$head" && has_tag "$tag"; then
        message="This PR changes the DMG, but version $version already has a release ($tag)."
        if [ "${RELEASE_PLAN_NO_RELEASE:-}" = 1 ]; then
            echo "::warning::$message Allowed by the no-release label."
        else
            fail "$message Bump CFBundleShortVersionString and CFBundleVersion in Resources/Info.plist, or add the no-release label if the DMG contents are unchanged."
        fi
    fi
    emit "publish=false"
elif has_tag "$tag"; then
    # The PR enforces version bumps. Only warn here, e.g. after a no-release merge.
    if touches_app "$tag" "$head"; then
        echo "::warning::App files changed after $tag without a version bump. Skipping publication."
    fi
    emit "publish=false"
else
    emit "publish=true"
fi

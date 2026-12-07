#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
temporary="$(mktemp -d "${TMPDIR:-/tmp}/foldershift-tests.XXXXXXXX")"
trap 'rm -rf "$temporary"' EXIT
export CLANG_MODULE_CACHE_PATH="$temporary/module-cache"

xcrun swiftc "$root/Sources/FolderShift/CutSession.swift" "$root/Tests/CutSessionTests.swift" \
    -o "$temporary/CutSessionTests"
"$temporary/CutSessionTests"

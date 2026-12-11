#!/bin/bash
# Compiles and runs the Core tests (Foundation only, no AppKit).
set -euo pipefail
cd "$(dirname "$0")"

# Safety rule (see the project rules): deletion only via Sources/App/OwnFiles.swift (checked against DeletionPolicy),
# never launch foreign programs. If anything like that shows up elsewhere, the test aborts.
FORBIDDEN='removeItem|trashItem|replaceItem|unlink\(|rmdir\(|removefile\(|deleteRecording|Process\(|NSTask|NSAppleScript|/bin/rm'
if HITS="$(grep -rnE "$FORBIDDEN" Sources --include='*.swift' | grep -v '^Sources/App/OwnFiles.swift:' || true)" && [ -n "$HITS" ]; then
  echo "❌ Forbidden call outside OwnFiles.swift (delete only via OwnFiles.remove, no foreign programs):"
  echo "$HITS"
  exit 1
fi
mkdir -p .build
swiftc -swift-version 5 Sources/Core/*.swift Tests/*.swift -o .build/tests
.build/tests

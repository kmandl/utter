#!/bin/bash
# Kompiliert und startet die Core-Tests (nur Foundation, kein AppKit).
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
swiftc -swift-version 5 Sources/Core/*.swift Tests/*.swift -o .build/tests
.build/tests

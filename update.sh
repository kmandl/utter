#!/bin/bash
# Holt die neueste Version und baut Utter neu.
set -euo pipefail
cd "$(dirname "$0")"

if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
  echo "❌ Local changes found. Commit or discard them first (git status), then run ./update.sh again."
  echo "❌ Lokale Änderungen gefunden. Sichere oder verwirf sie zuerst (git status), dann starte ./update.sh erneut."
  exit 1
fi

git pull --ff-only
./build.sh

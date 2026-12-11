#!/bin/bash
# Installs the newest release tag (not main HEAD) and rebuilds Utter.
set -euo pipefail
cd "$(dirname "$0")"

if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
  echo "❌ Local changes found. Commit or discard them first (git status), then run ./update.sh again."
  exit 1
fi

git fetch --tags --force origin
TAG="$(git tag --list 'v[0-9]*.[0-9]*.[0-9]*' --sort=-v:refname | head -n1)"
if [ -z "$TAG" ]; then
  echo "❌ No release tag found on origin."
  exit 1
fi
git -c advice.detachedHead=false checkout "$TAG"
echo "Updating to Utter ${TAG#v} ..."
./build.sh
echo "Utter ${TAG#v} installed."

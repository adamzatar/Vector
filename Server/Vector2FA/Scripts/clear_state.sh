#!/usr/bin/env bash
# clear_state.sh - Blow away build artifacts and cached state
# Usage:
#   ./Scripts/clear_state.sh

set -euo pipefail

ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
SRV="$ROOT/Server/Vector2FA"

echo "== Clearing Swift build + package state =="

cd "$SRV"

rm -rf .build .swiftpm

# nuking DerivedData if running under Xcode
if [[ -d ~/Library/Developer/Xcode/DerivedData ]]; then
  echo "-> Removing DerivedData caches"
  rm -rf ~/Library/Developer/Xcode/DerivedData/*
fi

echo "== Done. Project state is now clean =="

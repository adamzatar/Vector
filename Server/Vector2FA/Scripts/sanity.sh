#!/usr/bin/env bash
# Sanity checks for Vector2FA. Fail fast on common footguns.
# Usage: bash Scripts/sanity.sh

set -euo pipefail

ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
SRV="$ROOT/Server/Vector2FA"
APP="$SRV/Sources/App"

cd "$SRV"

echo "== Vector2FA sanity =="

# 1) Package manifest basics
test -f Package.swift || { echo "FAIL: Package.swift not found"; exit 1; }

# Dump manifest for quick greps
swift package dump-package > /tmp/vector2fa.pkg.json

# 2) Ensure we depend on the correct APNs product (VaporAPNS) and NOT legacy APNS
grep -q '"VaporAPNS"' /tmp/vector2fa.pkg.json || { echo "FAIL: VaporAPNS product missing in Package.swift"; exit 1; }
if grep -q '"APNS"[^"]*' /tmp/vector2fa.pkg.json; then
  # Allow APNSCore (lower-level types) only if VaporAPNS also present — but warn if plain APNS product is added
  if grep -q '"APNS",' /tmp/vector2fa.pkg.json; then
    echo "FAIL: Legacy APNS product detected. Use VaporAPNS from vapor/apns."
    exit 1
  fi
fi

# 3) No duplicate Swift basenames in App target (prevents .o collisions)
dups=$(find "$APP" -type f -name '*.swift' -exec basename {} \; | sort | uniq -d || true)
if [[ -n "$dups" ]]; then
  echo "FAIL: Duplicate Swift filenames in App target:"
  echo "$dups"
  exit 1
fi

# 4) Exactly one Base32 implementation
count_base32=$(grep -Rnw "$APP" -e 'func[[:space:]]\+base32DecodedData[[:space:]]*()' | wc -l | tr -d ' ')
if [[ "$count_base32" != "1" ]]; then
  echo "FAIL: Expected exactly one base32DecodedData() implementation, found $count_base32"
  grep -Rnw "$APP" -e 'func[[:space:]]\+base32DecodedData[[:space:]]*()' || true
  exit 1
fi

# 5) Ensure configure wires the route collections (basic smoke via symbol presence)
grep -q 'register(collection: AuthRoutes' "$APP/Application/routes.swift" || echo "WARN: AuthRoutes not registered yet."
grep -q 'register(collection: DeviceRoutes' "$APP/Application/routes.swift" || echo "WARN: DeviceRoutes not registered yet."
grep -q 'register(collection: TOTPRoutes' "$APP/Application/routes.swift" || echo "WARN: TOTPRoutes not registered yet."
grep -q 'register(collection: HealthRoutes' "$APP/Application/routes.swift" || echo "WARN: HealthRoutes not registered yet."

# 6) Build graph smoke check (resolve succeeds)
echo "-> swift package resolve"
swift package resolve > /dev/null

# 7) Optional: ensure Resources/APNs key placeholder exists so configure can read it (dev only)
if [[ ! -f "$SRV/Resources/Config/apns-auth-key.p8" ]]; then
  echo "WARN: Resources/Config/apns-auth-key.p8 missing (ok in CI if APNS disabled)."
fi

echo "Sanity OK."

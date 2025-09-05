#!/usr/bin/env bash
set -euo pipefail
export DATABASE_URL='postgres://vector:vector@localhost:5432/vector2fa?sslmode=disable'
echo "[migrate] DATABASE_URL=${DATABASE_URL}"
swift run Run migrate
echo "[migrate] done"

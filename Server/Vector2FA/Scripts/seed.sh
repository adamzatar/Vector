#!/usr/bin/env bash
set -euo pipefail
export DATABASE_URL='postgres://vector:vector@localhost:5432/vector2fa?sslmode=disable'
echo "[seed] DATABASE_URL=${DATABASE_URL}"
echo "[seed] no-op seed (placeholder)"
echo "[seed] done"

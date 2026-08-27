#!/bin/bash
# Builds and launches Clipy.app
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJECT_ROOT"

"$PROJECT_ROOT/scripts/build-app.sh" release
pkill -x Clipy 2>/dev/null || true
sleep 0.5
open "$PROJECT_ROOT/build/Clipy.app"
echo "Clipy launched."

#!/bin/bash
# Thin wrapper for backwards compatibility: delegates to release.sh
# Usage: ./scripts/build-dmg.sh [version]
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec "$SCRIPT_DIR/release.sh" "$@"

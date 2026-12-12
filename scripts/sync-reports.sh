#!/usr/bin/env bash
# Populate ./reports/pentaho from fineract-pentaho + your custom reports.
#
# Usage:
#   ./scripts/sync-reports.sh [--db postgresql|mariadb] [--pentaho-src ~/projects/fineract-pentaho] [--custom DIR]
#
# Result:
#   reports/pentaho/*.prpt                 <- shared defaults (upstream dialect + your custom files)
#   reports/pentaho/<tenantId>/*.prpt     <- per-tenant overwrites (you create these by hand)
#
# The Pentaho service resolves, in order:
#   1. $FINERACT_PENTAHO_REPORTS_PATH/<tenantId>/<report>.prpt
#   2. $FINERACT_PENTAHO_REPORTS_PATH/<report>.prpt
# So keep this directory FLAT: custom reports sit next to upstream ones,
# tenant overwrites go in a subfolder named after the tenant identifier.
set -euo pipefail

DEPLOY_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIALECT="postgresql"
PENTAHO_SRC="$HOME/projects/fineract-pentaho"
CUSTOM_DIR=""

while [ $# -gt 0 ]; do
  case "$1" in
    --db) DIALECT="$2"; shift 2 ;;
    --pentaho-src) PENTAHO_SRC="$2"; shift 2 ;;
    --custom) CUSTOM_DIR="$2"; shift 2 ;;
    *) echo "Unknown arg: $1" >&2; exit 1 ;;
  esac
done

case "$DIALECT" in
  postgresql) SRC_SUBDIR="Postgresql" ;;
  mariadb|mysql) SRC_SUBDIR="MariaDB" ;;
  *) echo "ERROR: --db must be postgresql or mariadb" >&2; exit 1 ;;
esac

SRC="$PENTAHO_SRC/pentahoReports/$SRC_SUBDIR"
if [ ! -d "$SRC" ]; then
  echo "ERROR: report source not found: $SRC" >&2
  exit 1
fi

DEST="$DEPLOY_ROOT/reports/pentaho"
mkdir -p "$DEST"

echo "==> Syncing upstream ($SRC_SUBDIR) -> $DEST ..."
# Copy without deleting tenant-overwrite subdirs or custom-only files:
# 1. copy/overwrite every upstream file, 2. never delete extras.
cp -f "$SRC"/*.prpt "$SRC"/*.properties "$DEST/" 2>/dev/null || true

if [ -n "$CUSTOM_DIR" ]; then
  echo "==> Overlaying custom reports from $CUSTOM_DIR ..."
  cp -f "$CUSTOM_DIR"/* "$DEST/" 2>/dev/null || true
fi

echo "==> $(ls "$DEST"/*.prpt 2>/dev/null | wc -l) reports in $DEST"
echo "    Per-tenant overwrites live in $DEST/<tenantId>/ (create by hand, e.g. $DEST/default/)."

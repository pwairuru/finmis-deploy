#!/usr/bin/env bash
# Build finmis-web (private Angular app) into ./webapps/finmis-web/.
# Web files live on the host and are bind-mounted into nginx: updating the
# app never requires touching the proxy container (at most a browser refresh;
# nginx serves whatever is in webapps/ right now).
#
# Usage: ./scripts/build-webapp.sh [--web-src ~/projects/finmis-web]
set -euo pipefail

DEPLOY_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WEB_SRC="$HOME/projects/finmis-web"

while [ $# -gt 0 ]; do
  case "$1" in
    --web-src) WEB_SRC="$2"; shift 2 ;;
    *) echo "Unknown arg: $1" >&2; exit 1 ;;
  esac
done

if [ ! -f "$WEB_SRC/angular.json" ]; then
  echo "ERROR: Angular app not found at $WEB_SRC" >&2
  exit 1
fi

echo "==> Installing + building finmis-web (production) ..."
cd "$WEB_SRC"
npm ci
npx ng build --output-path="$DEPLOY_ROOT/webapps/finmis-web" --configuration production

echo "==> Built: $DEPLOY_ROOT/webapps/finmis-web"
ls "$DEPLOY_ROOT/webapps/finmis-web" | head -n 10

#!/usr/bin/env bash
# The browser version for the public page: build/site. publish.py of
# utils/site_app sets SITE_BASE.
set -euo pipefail
cd "$(dirname "$0")/.."
base="${SITE_BASE:-/apps/osm-transit-planner/}"

fvm flutter pub get
fvm flutter build web --release --csp --no-web-resources-cdn --no-source-maps --no-wasm-dry-run \
	--base-href "$base" --dart-define=SITE_APP=true -o build/site
uv run --script scripts/site_data.py build/site/data

# --no-source-maps still ships flutter.js.map, and the publisher refuses maps.
find build/site -name '*.map' -delete

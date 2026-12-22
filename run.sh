#!/usr/bin/env bash
# Runs the app: ./run.sh opens it in Chrome, ./run.sh <device id> elsewhere.
set -euo pipefail
cd "$(dirname "$0")"
exec fvm flutter run --release -d "${1:-chrome}"

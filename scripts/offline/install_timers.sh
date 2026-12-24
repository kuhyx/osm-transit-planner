#!/bin/bash

# ============================================================================
# Links the timers in systemd/ into kuhy's user units and starts them. Safe to
# run again. The daily watchdog (claude-timer-audit) then tells him when one
# failed or did not run.
# ============================================================================

set -euo pipefail

UNITS="$(cd "$(dirname "${BASH_SOURCE[0]}")/systemd" && pwd)"
readonly UNITS
readonly WATCHED="$HOME/.config/claude-watchdog/units.conf"

for unit in "$UNITS"/*; do
    ln -sfn "$unit" "$HOME/.config/systemd/user/$(basename "$unit")"
done
systemctl --user daemon-reload
for timer in "$UNITS"/*.timer; do
    name="$(basename "$timer")"
    systemctl --user enable --now "$name"
    hours=30
    [[ "$name" != osm-offline-world.timer ]] || hours=175
    grep -q "|$name|" "$WATCHED" || echo "user|$name|$hours" >>"$WATCHED"
done

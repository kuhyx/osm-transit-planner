#!/bin/bash

# ============================================================================
# Packs the files for offline use on kuhy's PC and uploads them to the releases
# the app downloads from (publish.py). Run by the timers in systemd/.
#
# usage: build_on_pc.sh poland                 timetables of Poland (every night)
#        build_on_pc.sh timetables [ID...]     timetables of these, or of the world
#        build_on_pc.sh maps [ID...]           maps and places of these, or of all
#                                              that are due (due.py)
#
# One build at a time: the next one waits. The world's timetables are packed four
# batches at once. What fails is tried again, then keeps its old files, and the exit
# code is 1. Maps stop after MAP_HOURS; the next night goes on with the rest.
# ============================================================================

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly HERE
readonly KEPT="${XDG_CACHE_HOME:-$HOME/.cache}/osm-transit-planner-offline"
readonly PINS="osmium==4.4.0 tzfpy==2.2.0 tzdata"
readonly PMTILES="https://github.com/protomaps/go-pmtiles/releases/download/v1.31.2/go-pmtiles_1.31.2_Linux_x86_64.tar.gz"
readonly PMTILES_SUM=3ed7dbf4ec2e6dfe5e25b6f70d1ffc932729f93c86db353bf514dd71010a312f
readonly MAP_HOURS="${MAP_HOURS:-5}"
readonly TRIES=3
readonly AT_ONCE=4
readonly WAIT="${RETRY_WAIT:-600}"
# As many as the packers were measured with: each takes memory of its own.
export PYTHON_CPU_COUNT=4 PYTHONUNBUFFERED=1

tools() {
    if [[ "$(cat "$KEPT/venv/pins" 2>/dev/null)" != "$PINS" ]]; then
        rm -rf "$KEPT/venv"
        python3 -m venv "$KEPT/venv"
        # shellcheck disable=SC2086
        "$KEPT/venv/bin/pip" install --quiet $PINS
        echo "$PINS" >"$KEPT/venv/pins"
    fi
    if ! echo "$PMTILES_SUM  $KEPT/pmtiles.tar.gz" | sha256sum --check --status 2>/dev/null; then
        curl -fsSL --retry 3 -o "$KEPT/pmtiles.tar.gz" "$PMTILES"
        echo "$PMTILES_SUM  $KEPT/pmtiles.tar.gz" | sha256sum --check
    fi
    mkdir -p "$KEPT/bin"
    tar -xzf "$KEPT/pmtiles.tar.gz" -C "$KEPT/bin" pmtiles
    mv "$KEPT/bin/pmtiles" "$KEPT/bin/go-pmtiles"
    export PATH="$KEPT/venv/bin:$KEPT/bin:$PATH"
}

# Runs a command again when it fails: the servers of the data turn some away.
again() {
    local tried
    for ((tried = 1; tried <= TRIES; tried++)); do
        "$@" && return 0
        echo "failed ($tried of $TRIES): $*" >&2
        ((tried == TRIES)) || sleep "$WAIT"
    done
    return 1
}

batches() { python3 -c 'import json, sys; print(*json.load(sys.stdin), sep="\n")'; }

# usage: timetable FEEDS ID...
timetable() {
    local feeds="$1"
    shift
    rm -rf packed
    python3 "$HERE/fetch_feeds.py" "$feeds" "$@" || return 1
    local rc=0
    python3 "$HERE/build_timetable.py" "$feeds" packed "$@" || rc=1
    # Those that could be packed, when others could not.
    python3 "$HERE/publish.py" timetables packed || rc=1
    return $rc
}

# usage: batch NUMBER ID...
batch() {
    local folder="batch-$1" rc=0
    shift
    mkdir "$folder"
    cd "$folder"
    again timetable feeds "$@" || rc=1
    cd ..
    rm -rf "$folder"
    return $rc
}

# A country is packed on one core, and most batches are one country: one after the
# other they left three of the four cores idle.
timetables() {
    local list ids n=0 running=0 rc=0
    list="$(again python3 "$HERE/batches.py" timetable "$@" | batches)"
    export PYTHON_CPU_COUNT=1
    while read -r ids; do
        [[ -n "$ids" ]] || continue
        if ((running == AT_ONCE)); then
            wait -n || rc=1
            running=$((running - 1))
        fi
        n=$((n + 1))
        # shellcheck disable=SC2086
        batch "$n" $ids </dev/null &
        running=$((running + 1))
    done <<<"$list"
    for ((; running; running--)); do wait -n || rc=1; done
    return $rc
}

maps() {
    local list ids rc=0 end=$((SECONDS + MAP_HOURS * 3600))
    if (($#)); then
        list="$(again python3 "$HERE/batches.py" map "$@" | batches)"
    else
        list="$(again python3 "$HERE/due.py" | batches)"
        export ONLY_DUE=1
    fi
    [[ -n "$list" ]] || { echo "no map is due"; return 0; }
    while read -r ids; do
        if ((SECONDS > end)); then
            echo "the rest goes on the next night"
            break
        fi
        # shellcheck disable=SC2086
        python3 "$HERE/build_regions.py" $ids </dev/null || rc=1
    done <<<"$list"
    python3 "$HERE/publish.py" manifest || rc=1
    return $rc
}

main() {
    local what="${1:-}"
    [[ "$what" =~ ^(poland|timetables|maps)$ ]] || { sed -n '4,16p' "$0"; exit 2; }
    shift
    mkdir -p "$KEPT"
    exec 9>"$KEPT/lock"
    flock 9
    local disk=/var/disktmp
    [[ -w "$disk" ]] || disk="$KEPT"
    # Left by a build that was killed: this one has the lock.
    rm -rf "$disk"/osm-offline-build.*
    SCRATCH="$(mktemp -d "$disk/osm-offline-build.XXXXXX")"
    trap 'rm -rf "$SCRATCH"' EXIT
    cd "$SCRATCH"
    export TMPDIR="$SCRATCH"
    tools
    if [[ "$what" == poland ]]; then
        local rc=0
        again python3 "$HERE/publish.py" clean || rc=1
        # Only what changed since the night before is downloaded.
        again timetable "$KEPT/feeds" poland || rc=1
        return $rc
    else
        "$what" "$@"
    fi
}

main "$@"

#!/usr/bin/env bash
# Releases this checkout to kuhy's app store, from where the phone installs
# it; no phone has to be attached. phone_deploy.sh exits 0 only when the store
# serves the build, and any other exit is passed on. It refuses a worktree
# (exit 49), so CLAUDE.md's deploy line runs it from ~/src.
set -euo pipefail

readonly PHONE_DEPLOY="${PHONE_DEPLOY:-$HOME/.claude/scripts/phone_deploy.sh}"
readonly SHARED_KEY="${SHARED_KEY_PROPS:-$HOME/.android/release/key.properties}"
# A deploy unit gets only PATH and HOME, not the login environment.
export ANDROID_HOME="${ANDROID_HOME:-$HOME/sdk/foss-android-sdk}"

app_dir="$(cd "$(dirname "$0")/.." && pwd)"
props="$app_dir/android/key.properties"

if [[ ! -e "$props" ]]; then
    [[ -f "$SHARED_KEY" ]] || { echo "deploy: no signing key at $SHARED_KEY" >&2; exit 36; }
    ln -s "$SHARED_KEY" "$props"
fi

"$PHONE_DEPLOY" "$app_dir" --release
echo "deploy: ok, on the app store @ $(git -C "$app_dir" rev-parse --short HEAD)"

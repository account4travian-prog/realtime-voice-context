#!/usr/bin/env bash
# voice-context-repair: re-append the hand-maintained section to the s2s
# voice context file if a system regeneration clobbered it.
#
# Triggered by the systemd path unit (directory watch) and/or called from a
# polling hook or a cadence-locked scheduled job. Idempotent: exits as a
# no-op when the section is already present.
#
# Layout assumed:
#   $HOME/workspace/voice/s2s-context/context.md           (generated digest)
#   $HOME/workspace/voice/s2s-context/maintained-section.md (canonical section)
#   $HOME/workspace/voice/repair.log                        (log; OUTSIDE the
#                                                            watched dir)
set -euo pipefail

# systemd services may run with no HOME in the environment; default it
# explicitly or `set -u` kills the script (learned the hard way).
HOME="${HOME:-/home/REPLACE-ME-USERNAME}"
DIR="$HOME/workspace/voice/s2s-context"
CTX="$DIR/context.md"
SECTION="$DIR/maintained-section.md"
LOG="$HOME/workspace/voice/repair.log"

# The marker strings that prove the section is present: the section header
# and the canary word you put in it. Keep them in sync with your section.
SECTION_MARKER='Atlas-Maintained Section'
CANARY='CANARY-WORD'

ts() { date '+%Y-%m-%dT%H:%M:%S%z'; }
log() { echo "$(ts) $*" >> "$LOG"; echo "$*"; }

[ -f "$CTX" ] || { log "NOOP context.md missing"; exit 0; }
[ -f "$SECTION" ] || { log "ERROR maintained-section.md missing"; exit 0; }

# Let an in-progress write settle: wait until the size is stable across 1s,
# at most ~10 rounds.
prev=-1
for i in $(seq 1 10); do
  cur=$(stat -c %s "$CTX" 2>/dev/null || echo -1)
  if [ "$cur" = "$prev" ] && [ "$cur" != "-1" ]; then break; fi
  prev=$cur
  sleep 1
done

if grep -q "$SECTION_MARKER" "$CTX" && grep -q "$CANARY" "$CTX"; then
  log "NOOP section present size=$(stat -c %s "$CTX")"
  exit 0
fi

GEN=$(grep -E '^generated_at:' "$CTX" | awk '{print $2}' || true)
cat "$SECTION" >> "$CTX"

if grep -q "$SECTION_MARKER" "$CTX" && grep -q "$CANARY" "$CTX"; then
  FILE_SHA=$(sha256sum "$CTX" | cut -d' ' -f1)
  log "REPAIRED regenerated_at=${GEN:-unknown} new_size=$(stat -c %s "$CTX") sha=$FILE_SHA"
else
  log "ERROR repair verification failed"
fi

# OPTIONAL, installation-specific: if a polling hook keeps its own state
# file (last-seen hash / staleness / canary), re-baseline it here so the
# hook stays silent about repairs that were already handled. Remove or adapt
# to your own monitor.
#
# STATE="$HOME/hooks/state/voice-context-stale.state"
# MEM_NOW=$(sha256sum "$HOME/<MEMORY FILE>" | cut -d' ' -f1)
# USER_NOW=$(sha256sum "$HOME/<PROFILE FILE>" | cut -d' ' -f1)
# MEM_HDR=$(grep -E '^[[:space:]]+<MEMORY FILE>:' "$CTX" | awk '{print $2}')
# USER_HDR=$(grep -E '^[[:space:]]+<PROFILE FILE>:' "$CTX" | awk '{print $2}')
# STALE=0
# if [ "$MEM_NOW" != "$MEM_HDR" ] || [ "$USER_NOW" != "$USER_HDR" ]; then
#   STALE=1
# fi
# echo "file_sha=$FILE_SHA stale=$STALE canary=1" > "$STATE"

exit 0

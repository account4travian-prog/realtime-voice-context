# Hook and Cadence-Job Templates

Two reusable patterns from the playbook: the polling hook that repairs before
it reports (README Step 5b), and the cadence-locked maintenance job
(Step 5c / Step 6). Fill in the `<BLANKS>`.

## 1. Polling hook script pattern

The hook polls on an interval (we used hourly), tracks three signals in a
small state file, **runs the repair itself** when the maintained section is
missing, and only wakes an agent when something changed that it could not
handle silently.

```bash
#!/usr/bin/env bash
set -euo pipefail
source "$HATCH_HOOK_RUNTIME"   # provides log / silent / wake helpers
CTX="$HOME/workspace/voice/s2s-context/context.md"
STATE="$HOME/hooks/state/<HOOK-NAME>.state"
mkdir -p "$HOME/hooks/state"

if [ ! -f "$CTX" ]; then
  log "poll" "{\"error\":\"context_missing\"}"
  wake "voice s2s context file is missing" "{\"ctx\":\"$CTX\"}"
  exit 0
fi

# --- Repair BEFORE measuring, so a handled clobber is not news. ---
REPAIR="$HOME/workspace/voice/s2s-context/repair.sh"
if [ "${HATCH_HOOK_DRY_RUN:-0}" != "1" ] && [ -x "$REPAIR" ] \
   && ! grep -q 'Atlas-Maintained Section' "$CTX"; then
  "$REPAIR" >/dev/null 2>&1 || true
fi

FILE_SHA=$(sha256sum "$CTX" | cut -d' ' -f1)
MEM_NOW=$(sha256sum "$HOME/<MEMORY FILE>" | cut -d' ' -f1)
USER_NOW=$(sha256sum "$HOME/<PROFILE FILE>" | cut -d' ' -f1)
MEM_HDR=$(grep -E '^[[:space:]]+<MEMORY FILE>:' "$CTX" | awk '{print $2}' || true)
USER_HDR=$(grep -E '^[[:space:]]+<PROFILE FILE>:' "$CTX" | awk '{print $2}' || true)

STALE=0
if [ "$MEM_NOW" != "$MEM_HDR" ] || [ "$USER_NOW" != "$USER_HDR" ]; then
  STALE=1
fi
CANARY=0
if grep -q 'CANARY-WORD' "$CTX"; then CANARY=1; fi

CUR="file_sha=$FILE_SHA stale=$STALE canary=$CANARY"
log "poll" "{\"file_sha\":\"$FILE_SHA\",\"stale\":$STALE,\"canary\":$CANARY}"

PREV=""
if [ -f "$STATE" ]; then PREV=$(cat "$STATE"); fi
if [ "${HATCH_HOOK_DRY_RUN:-0}" != "1" ]; then echo "$CUR" > "$STATE"; fi

if [ -z "$PREV" ]; then
  silent "baseline recorded" "{\"stale\":$STALE,\"canary\":$CANARY}"
  exit 0
fi
if [ "$CUR" != "$PREV" ]; then
  wake "voice s2s context changed: hash, staleness, or canary differs" \
       "{\"file_sha\":\"$FILE_SHA\",\"stale\":$STALE,\"canary\":$CANARY}"
  exit 0
fi
silent "no change" "{\"stale\":$STALE,\"canary\":$CANARY}"
```

### Wake instruction for the agent the hook launches

> The s2s voice context file changed: its hash, staleness, or canary presence
> differs from the last poll. The hook script already attempted an automatic
> repair before waking you. Verify the CURRENT state yourself: read the file
> header (`generated_at`, `source_hashes`), compute its sha256, check whether
> the maintained section and the canary are present, compare header hashes
> against the current source files, and check the repair log for an entry
> covering this regeneration. Also check whether the systemd path unit
> survived (`systemctl is-active voice-context-repair.path`); if the unit
> files are missing from `/etc/systemd/system`, a VM replacement wipes
> `/etc`, reinstall them from the canonical copies kept in the home
> directory, reload, enable, and verify active. Report verified facts only:
> whether a regeneration happened and when, whether repair succeeded and by
> which layer, current staleness, and canary status. Do not hand-edit the
> context file; repairs go through the repair script and the canonical
> section file only.

## 2. Cadence-job instruction template

A scheduled job anchored a few minutes after each expected regeneration.
**Measure your own grid first** (README Step 6): the times below are blanks,
not suggestions. Create the job on an interval equal to your regeneration
interval, starting at `<FIRST SLOT + OFFSET>`.

> Cadence-locked maintenance for the s2s voice context. The user wants
> (a) the maintained section reliably restored after each system
> regeneration and (b) a firm, evidence-based confirmation of the
> regeneration cadence.
>
> Regeneration grid (local time): <SLOT TIMES, E.G. EVERY N HOURS AT :MM>.
> Confirmed points so far: <LIST, WITH DELTAS>. This run fires at
> <OFFSET, E.G. +3 MINUTES> after the expected regeneration for this cycle.
>
> Steps:
> 1. Read the header of `~/workspace/voice/s2s-context/context.md`
>    (`generated_at`). Convert to local time. Find the most recent grid slot
>    before now. If `generated_at` is within ±<TOLERANCE> of that slot, the
>    point is ON TIME; record the exact delta in seconds. If `generated_at`
>    still belongs to the previous cycle, that is a CADENCE BREAK.
> 2. Append one observation line to the cadence log: run time, expected slot,
>    actual `generated_at`, delta or CADENCE BREAK, and the repair state
>    found. Append only; never overwrite the log.
> 3. Ensure the maintained section is present (grep for the section marker
>    and the canary). If missing, run the repair script and re-verify.
> 4. Ensure the watcher layer exists: check the path unit is active. If its
>    unit files are missing from the system unit directory (a VM replacement
>    wipes it), reinstall from the canonical copies in the home directory,
>    reload, enable, and verify active. Note a reinstall in the log line.
> 5. Delivery rules, report to the user ONLY if: (a) CADENCE BREAK,
>    (b) repair failed or the section is still missing afterwards, or
>    (c) FIRM CONFIRMATION: this observation makes <N> consecutive on-time
>    points and the cadence log does not yet contain a FIRM-REPORTED marker
>   , then append the marker and report the confirmation once, listing the
>    points. In all routine cases, send no report; the log line is the whole
>    output. Do not edit the context file directly; repairs go through the
>    repair script only.

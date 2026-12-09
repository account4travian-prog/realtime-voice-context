# Improving RealTime Voice Context: A Field Playbook

How to give Muse's RealTime Voice mode a richer, more current context than the
one it ships with, and how to keep that improvement alive when the system
periodically regenerates the file it reads. Everything here was worked out
empirically on one installation; the methods are general, the specific numbers
are not (see `data.md`).

## The problem

Realtime voice receives exactly one context file:

```
~/workspace/voice/s2s-context/context.md
```

That file is a **generated digest** of only two sources, the long-term memory
file and the user profile file. Its header says so:

```
format_version: 3
source_hashes:
  <memory file>: <sha-256>
  <profile file>: <sha-256>
generated_at: <timestamp>
```

The `source_hashes` are plain SHA-256 of the source files, reproducible by
anyone with `sha256sum`. Text chat, by contrast, receives far more: standing
instruction files, invariants, people and group indexes, goal files, and daily
notes. Voice gets none of that.

Three properties of the digest drive everything in this playbook:

1. **It is a snapshot on a slow regeneration cadence.** Between regenerations
   it goes stale as the source files change.
2. **Regeneration replaces the file wholesale.** Anything you appended by hand
   is destroyed at the next regeneration.
3. **Nothing in the local environment announces regeneration.** On the
   installation studied, no cron job, hook, local script, or runtime database
   event accounted for the writes; the generator is runtime-managed and its
   schedule had to be discovered by observation (Step 6).

## Step 1: Prove the file is read live: the canary test

Before building anything on this file, prove three things: that voice reads it
at call start (not from a server-side cache), that hand edits survive the
header checks, and that a call does not itself trigger regeneration.

1. Back up the file.
2. Append a short section containing a unique, meaningless test word, a
   canary, that appears nowhere else. Leave the header untouched.
3. Place a voice call and ask for the test word.
4. After the call, hash the file again.

**Our result: passed.** Voice answered with the canary word minutes after the
edit. Conclusions:

- The file is read fresh at call start.
- The header hashes and `generated_at` are **not strictly validated**, a body
  edit with a stale header still takes effect.
- The call did **not** regenerate the file (post-call hash unchanged).

The only unproven risk after this test is regeneration clobbering, which the
rest of the playbook handles.

## Step 2: The Maintained Section pattern

Append a hand-maintained section **after** the digest. Do not edit the digest
itself; the next regeneration discards the whole file anyway, and a clean
separation makes re-application a single append.

The section opens with an explicit precedence line, in substance:

> This section is maintained by hand and is newer than the digest above.
> Where the two conflict, this section wins.

What belongs in it:

- **Identity**, who the agent is, its signature, any persona facts voice
  should not have to guess.
- **Voice behaviour rules**, the rules that matter most in a live call and
  are easiest to lose in a thin context. Ours included: plain, simple wording;
  "stop" means stop at once, with no appended paraphrase or acknowledgement;
  when the user asks a clarifying question, answer it and stop; do not claim
  to know how the user feels, ask.
- **Hard rules**, the small set of prohibitions voice must never violate
  mid-conversation (publishing holds, account-access boundaries, payment
  checks, credential secrecy). Keep it short; this is a guardrail list, not a
  policy manual.
- **A dated current-state snapshot**, a few lines of what is true *now*:
  priorities, upcoming dated commitments, active project state. Date it, and
  expect to refresh it by hand.
- **The canary line, retained.** The test word from Step 1 stays in the
  section permanently. Its absence is the cheapest possible tripwire: any
  watcher can detect a clobber with one `grep`.

A fill-in version is in `maintained-section-template.md`.

## Step 3: The directory layer

The maintained section cannot hold everything, and should not try. Add a
**directory layer** inside it: a topic → exact file path → fetch instruction
index, headed by an anti-improvisation rule in substance:

> If a question needs a specific number, date, status, or fact about a person
> that is NOT spelled out in this file, do not improvise it: delegate a read
> of the right file below and answer from it, or say you will check in text
> chat.

Each entry names a topic, the exact path where its detail lives, and any
handling note (for example: check an index file first, then the individual
record; or read a private file only when the user explicitly asks about that
topic). **Verify every path exists before listing it**, a pointer to a
missing file teaches the model to improvise around broken pointers.

### The pointer test, and what it changed

We tested whether voice can actually follow a pointer: a second test word was
placed in a separate detail file that appears nowhere in the context file,
with only a pointer line in the maintained section.

**Result: passed, via delegation.** Voice does not read files directly. On
being asked, it issued a delegation to a background agent, told the user it
needed to read the file first, waited, and then answered correctly from the
fetched content.

Design consequences:

- Pointer-following **works**, but costs a **visible pause** in the call.
- Therefore: keep anything needed *instantly* mid-conversation spelled out in
  the maintained section itself (the self-contained core), and use pointers
  only where a short wait is acceptable.
- Name the trigger per topic ("fetch before answering") rather than relying on
  a general instruction, the failure mode you are defending against is the
  model answering fluently from the thin digest instead of fetching.

## Step 4: Why the file cannot be protected from regeneration

Prevention would be better than repair, so we checked. It is not available,
for reasons worth recording because they will recur on similar systems:

- **Regeneration replaces the file by rename.** The inode changes across a
  regeneration. Replacement is governed by the *directory's* permissions, so
  making the file read-only does nothing.
- **The immutable flag is unavailable.** Setting it needs
  `CAP_LINUX_IMMUTABLE`; bind-mounting a protected copy over the file needs
  `CAP_SYS_ADMIN`. The VM's capability set had neither.
- **The writer appears to be host-side.** No in-VM process, cron job, hook, or
  database event accounts for the writes, and generations landed on a clean
  schedule. A writer outside the guest is not bound by guest-side permissions,
  flags, or mounts at all.
- **Blocking the directory is the one untested lever, and a bad trade.** It
  would also block the legitimate fresh digest, which is genuinely useful,
  since each regeneration absorbs the latest source files, and its effect on
  a host-side writer is doubtful while its error behaviour is unknown.

Conclusion: accept regeneration. Build repair instead.

## Step 5: Layered reactive repair

Three layers, fast to slow. Each layer assumes the one above it can fail.

### (a) Filesystem watcher + repair script (seconds)

A systemd **path unit watches the directory**, not the file, because the file
is replaced by rename and the directory is where that event is visible. Any
change triggers a one-shot service running a repair script that:

1. Waits for the write to settle (file size stable across checks).
2. Checks whether the maintained section is present (section marker + canary).
3. If missing, appends the canonical maintained section, kept in **its own
   file**, so repair is one append, never a rebuild, and verifies by
   re-reading.
4. Logs what it did, with the regeneration's `generated_at`, to a log
   **outside the watched directory** (a log inside the directory re-triggers
   the watcher).

In simulation (plain digest swapped in by rename) repair completed in about
2 seconds and restored the file to the exact expected hash. Two operational
lessons from testing:

- The service environment may have **no `HOME` variable**; the script must
  default it explicitly or die under `set -u`. The first trigger test caught
  exactly this.
- The repair's own append re-triggers the watcher once; the second run must
  find the section present and no-op. Idempotence is what prevents a loop.

Generic script and units: `repair.sh`, `systemd/voice-context-repair.service`,
`systemd/voice-context-repair.path`.

### (b) Polling hook that repairs, not just reports (minutes to an hour)

An hourly polling hook compares the file's hash, its staleness (header hashes
vs. current source files), and canary presence against the last poll. The
important design point: **the hook script itself runs the repair when it finds
the section missing**, before deciding whether to wake an agent. The wake is
then reserved for cases the script could not fix, and the woken agent's
instructions include reinstalling the watcher units (below) before reporting.

### (c) Cadence-locked maintenance job (guaranteed, per cycle)

A scheduled job anchored to the regeneration cadence (Step 6) that verifies
the cycle, re-applies the section if needed, and **reinstalls the systemd
units if they were wiped**.

The lesson that forced layer (c) into existence: **`/etc` does not survive VM
replacement; the home directory does.** Our fast layer died exactly this way, 
a VM replacement about an hour before a regeneration removed the units, the
regeneration landed unrepaired, and only the polling backstop caught it, about
7 minutes later. Therefore:

- Keep canonical copies of the units in the home directory, next to the
  repair script.
- Treat "reinstall the units" as a routine step in the slower layers, not as
  an incident.

## Step 6: Cadence discovery, then cadence-locked maintenance

**Do not copy our clock times.** On the installation studied, regeneration
happened every 4 hours at :49 past the hour, with drift of only a few seconds
per cycle. That grid is a property of *that installation at that time*. Yours
will differ. Measure it:

1. **Log every `generated_at` you observe.** The repair log and the polling
   hook already produce most of this record; keep a dedicated cadence log with
   one line per observed generation: expected slot, actual `generated_at`,
   delta in seconds.
2. **Compute the interval and drift** over several consecutive cycles. Two
   points make a line, not a law; we treated five consecutive on-time points
   as "firm".
3. **Only then anchor a maintenance job** a few minutes after each expected
   regeneration (we used +3 minutes). Each run:
   - verifies the expected regeneration actually landed (a miss is a cadence
     break and is worth reporting),
   - appends its observation to the cadence log,
   - re-applies the maintained section if missing,
   - reinstalls the watcher units if wiped,
   - **reports only on anomalies** (cadence break, failed repair) **or once**,
     when the firm-confirmation milestone is reached.

This converts maintenance from reaction to appointment: instead of depending
on event delivery and unit survival, a runtime-scheduled job simply shows up
after every expected regeneration and puts things right. The watcher remains
as a latency optimisation; the cadence job is the guarantor.

**What happened next on the installation studied (see `data.md`):** the grid
held for four consecutive generations, then stopped entirely. Three straight
expected slots passed with no generation, and the digest aged past 14 hours.
The cadence job reported each break and kept the maintained section in place
throughout. The honest summary is that the 4-hour rhythm was real but
temporary, most plausibly linked to the installation's activity level rather
than to a standing clock. Build the cadence machinery anyway: it is both the
repair guarantor while the grid holds and the instrument that tells you when
it stops holding. Generation later resumed off-grid, 14h 55m after the last
grid generation, ran three more exact 4-hour cycles on a phase shifted by
about 5 minutes, and stopped again. A third series then ran four cycles on
yet another phase and stopped the same way. The pattern across all three
series is bursts: 3 to 4 exact cycles, then silence, with each burst
setting its own phase and every burst sitting near a period of heavy
activity. The third burst's ending was predicted from the pattern before it
happened. The watcher layer repaired the off-grid generations in 1 to 2
seconds when it was alive, and the polling backstop repaired them within
about 15 minutes when it was not. The grid is a sometimes thing; the repair
layers are the constant, and the cadence job, kept on its original grid as
a fixed reference, is what turns the bursts and silences into measurements
instead of impressions.

Templates for both the hook and the cadence job are in
`hook-and-cron-templates.md`.

## Known limitations

- **Exposure window after a combined failure.** A regeneration that coincides
  with a VM replacement can leave the section missing until the next polling
  or cadence run, up to about an hour with only the polling layer, about one
  cadence interval in the worst case. A voice call inside that window gets
  the plain digest: thinner, and possibly stale, but not corrupt.
- **Voice context stays thin.** The maintained section and directory mitigate
  the digest's thinness; they do not give voice the text-side record. For
  multi-step or pipeline work, the section itself instructs voice to confirm
  the current step and anchor decisions in text chat.
- **Delegation pauses are user-visible.** Every directory fetch is a hold in
  the conversation. Anything latency-sensitive must live in the section, not
  behind a pointer.
- **The cadence is empirical, not contractual.** It can change without notice;
  that is why the maintenance job logs every cycle and reports breaks instead
  of assuming the grid forever. On the installation studied it did more than
  change: generation ran in bursts of three to four exact cycles separated
  by silences of 13-plus hours, leaving the maintained section as the only
  living layer in the file for long stretches. Plan for the digest to be
  arbitrarily stale; the section, not the digest, is what voice should rely
  on for anything time-sensitive.

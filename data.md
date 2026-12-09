# Measurements

All figures below come from **one installation**, observed on **2026-12-06**.
They are a worked example of what to measure, not constants. In particular,
the clock time of the regeneration grid is a property of that installation;
expect a different grid elsewhere (see README Step 6).

Times are given as relative intervals. Sizes are bytes of
`~/workspace/voice/s2s-context/context.md` unless stated otherwise.

## Digest size varies per regeneration

The generated digest is not a fixed size; it tracks the source files it
condenses.

| Observation | Digest size |
|---|---|
| First observed generation | 4,148 |
| Second observed generation | 3,827 |
| Third observed generation | 2,848 |

With the maintained section appended, the same files measured 8,061–8,382
bytes depending on whether the directory layer was included. The canonical
maintained section on its own was about 4,200 bytes.

## Regeneration interval

Consecutive generations, measured from the `generated_at` headers:

| Interval | Length |
|---|---|
| Generation 1 → Generation 2 | 4h 00m 06s |
| Generation 2 → Generation 3 | 4h 00m 03s |
| Generation 3 → Generation 4 | 4h 00m 03s |

- Generation 3 landed within seconds of the time predicted from
  Generations 1–2, and Generation 4 did the same.
- Drift is a few seconds per cycle, in the same direction, small enough that
  a maintenance job anchored 3 minutes after the expected slot has a wide
  safety margin.
- Three points were enough to anchor the job; the job's own log continues the
  series, with 5 consecutive on-time points set as the firm-confirmation
  milestone.

## The cadence stopped (the finding that revised the study)

The firm-confirmation milestone was never reached. After Generation 4, the
next **three consecutive expected slots produced no generation at all**,
and at the last check the digest in place was over 14 hours old, with the
maintenance job logging a cadence break at every slot.

Revised conclusions, stated plainly:

- Four consecutive generations at exact 4-hour intervals is not coincidence;
  a real 4-hour rhythm existed during the observation window.
- That rhythm did **not** persist. It ran across a period of heavy,
  continuous activity on the installation (build and test work, frequent
  source-file changes, voice calls, session compactions) and stopped when
  that activity stopped. The leading hypothesis is that generation is
  **activity-linked** rather than a standing clock, but the mechanism is
  unproven: nothing inside the installation ever showed the generator.
- A "regenerates when sources change" model was also weakened: source files
  changed during the silent period and slots still passed with no
  generation.
- Practical consequence: treat any measured grid as a local, temporary
  property. The cadence-locked job remains worth running even after the grid
  breaks, because it is also the instrument that detects the break, keeps
  logging, and guarantees repair whenever generation resumes. On this
  installation the job's most valuable output was disproving the cadence it
  was built on.

## Generation resumed, off-grid: the burst pattern

The silence did not last. **14h 55m after Generation 4**, a new generation
landed at a time matching **no grid slot**. It was followed by two more, at
intervals of 4h 00m 04s and 4h 00m 03s, forming a second series of three
generations on a **different phase** (about 5 minutes earlier in the hour
than the first series). Then generation stopped again: the next three
expected slots on the new phase all passed with no generation, and at the
last check the digest in place was over 13 hours old.

A third series has since run and completed. **Series C:** 4 generations on
a phase about 7 minutes earlier than Series A (intervals 4h 00m 06s,
4h 00m 04s, 4h 00m 05s), beginning after roughly a day and a half of silence
and ending when its fifth expected slot passed with no generation.

The full observed shape is therefore:

- **Series A:** 4 generations, exact 4-hour intervals, one phase.
- **Silence:** 14h 55m, spanning several source-file changes.
- **Series B:** 3 generations, exact 4-hour intervals, phase shifted by
  about 5 minutes.
- **Silence:** about 15 hours.
- **Series C:** 4 generations, exact 4-hour intervals, phase shifted again.
- **Silence:** ongoing at the time of writing.

Revised conclusions:

- Within a series, the 4-hour interval is exact to within seconds. Between
  series, neither the phase nor the timing carries over. There is no single
  grid to anchor to; each series sets its own.
- Series run **3 to 4 generations and stop**. All three observed series
  ended the same way: an expected slot simply passed with no generation.
  Series C's ending was called in advance from the pattern and then
  observed, which is the point where a description starts earning the name
  model.
- All three series ran during or near periods of heavy user activity on the
  installation (build and test work; questions, file work, and a publish
  run; an active afternoon and evening), and the silences covered quiet
  periods. An activity-linked trigger fits all observations so far. A timer
  that re-anchors under some condition also fits. The mechanism remains
  unproven, because nothing inside the installation ever shows the
  generator.
- The repair layers handled every off-grid generation without any schedule:
  the filesystem watcher restored the maintained section **1 to 2 seconds**
  after each write. The cadence job's role in these events was only to
  notice, log, and keep the watcher units installed.
- Monitoring continues. The cadence job stays anchored to the original
  series' grid on purpose: a fixed reference is what makes phase shifts and
  silences measurable instead of anecdotal.

## Staleness between regenerations

- The digest in place at the start of the study was already over 3 hours old
  and its source files had changed twice since generation, with no
  regeneration in between. Treat the digest as stale by default; only the
  header hashes tell you whether it is current.

## Repair latency

| Case | Latency |
|---|---|
| Simulated regeneration (plain digest renamed in), watcher active | ~2 s to a verified, hash-exact restore |
| Real regeneration with the watcher layer wiped by a VM replacement ~1 h earlier | 7m 13s from generation to repair, via the hourly polling backstop |

Notes:

- The simulated restore reproduced the pre-regeneration file hash exactly,
  because the digest underneath was byte-identical and the appended section
  is a fixed canonical file.
- The 7m 13s case is the backstop working as designed, not the watcher
  failing on its own terms: the watcher units no longer existed on that
  machine at all. It is the reason the cadence-locked job also reinstalls the
  watcher units every cycle.

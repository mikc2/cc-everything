---
name: verify-capture-handoff
description: Model-check the handoff of captured audio from the Core Audio IO thread to the captioner (TLA+/TLC). Use before and after changing SampleRing.swift or SystemAudioTap.swift, or anything about audio buffering, dropped-audio warnings, or stopping capture.
---

# Verify the capture handoff

A bug here means captions silently go missing or come out garbled, under timing that tests rarely hit.

## Run

From the repo root:

```sh
.claude/skills/verify-capture-handoff/check.sh
```

Needs Java (tested with 17) and, on first run, network access to fetch TLC v1.8.0 (checksum pinned). Takes a few seconds. `TRACE=1` prints TLC's full output. `mutants.sh` in the same folder proves the safety checks can still fail.

| Exit | Meaning |
| --- | --- |
| 0 | Covered code unchanged, safety promises hold, the three known findings are still there |
| 1 | A model result changed |
| 2 | Covered code changed since the model was last confirmed |

## What is checked

Holds (`safe.cfg`):
- `NoSharedSlot`: the IO thread never writes the slot being copied.
- `IntactAndInOrder`: buffers reach `onChunk` whole, with their own timestamp, in order.
- `NothingVanishes`: each captured buffer is delivered, waiting, or counted as dropped.
- `NoStranding`: while running, waiting audio always has a wakeup on the way.

Broken in the code today (one config each):
- `StopDrains`: audio still in the ring when `stop()` is called is never delivered. Shortest path: a buffer is captured and signalled, `stop()` returns before the handler runs.
- `DropsWarned`: a dropped buffer is never reported to `onWarning`. In the model's path the ring fills, the next buffer is dropped, and `stop()` returns before the handler runs. A warning suppressed by the once-a-second limit just before stopping does the same.
- `NothingAfterStop`: `onChunk` can run after `stop()` has returned, because `signal?.cancel()` does not wait for a running handler.

The usual loss is probably a few milliseconds of audio. That is an estimate, not a result of this check. None of the three has been reproduced on real hardware.

## Covered code

`coverage.txt` holds the Git blob hash of each covered file as last confirmed.
Sync commit: `29c93a4`. Move it only after confirming the model describes the code at the new commit.

| Model actions | Code |
| --- | --- |
| `Arrive`, `Signal` | the IO block in `SystemAudioTap.open` |
| `Check`, `Drop`, `WriteBegin`, `WriteEnd`, `Meta`, `Publish` | `SampleRing.push` |
| `Wake`, `Report`, `Deliver` | the event handler in `SystemAudioTap.open`, `LossReport.warning` |
| `Poll`, `CopyBegin`, `CopyEnd`, `Release` | `SampleRing.pop` |
| `DeviceStop`, `CancelAndReturn` | `SystemAudioTap.close` |

## When the check exits 2

1. Read the change: `git diff <sync commit> -- spike/Sources/CaptionKit`.
2. Make `CaptureHandoff.tla` match. One action is one locked block or one stretch of unlocked code. Splitting or merging a `withLock` changes the actions. TLC never reads Swift, so this step is the check.
3. Run again. Only when the model describes the code and results are understood, refresh the hashes (and move the sync commit after committing):

```sh
for f in $(cut -d' ' -f2 .claude/skills/verify-capture-handoff/coverage.txt); do echo "$(git hash-object "$f") $f"; done > coverage.new && mv coverage.new .claude/skills/verify-capture-handoff/coverage.txt
```

## Reading a failure

Read every result with the pstack `/statechart` skill, which shows each violation as its shortest path in plain words and charts the states when the check passes. If it cannot run here (it installs its tools with `mise`), use `TRACE=1` and follow the `State` lines.

- A safety invariant fails: replay the trace against the Swift code, one action at a time. If the code cannot take a step, the model is wrong; fix the model. If it can, it is a real bug. Do not weaken the invariant.
- A known finding no longer appears: confirm the code really fixes it, then move that invariant into `safe.cfg`, delete its config and its `run` line in `check.sh`.

## Assumptions and limits

- `AudioDeviceStop` waits for a callback in progress and lets no new one start. The SDK header does not say so.
- `dispatch_source_cancel` does not interrupt a running handler (documented in `dispatch/source.h`). The handler is serial.
- The ring's lock orders the unlocked memory accesses around it.
- Bounds: 2 slots, 5 buffers, one `stop()`. The code uses 512 slots.
- Not covered: Core Audio itself, the compiled Swift, `Downmix`, cut-short buffers, buffers with no channels, device changes, a second `start()`, and `Captioner`.

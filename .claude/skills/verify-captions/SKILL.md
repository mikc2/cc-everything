---
name: verify-captions
description: Drive the CC Everything captions command-line tool (spike/) and prove what it does when run - captioning a file, stopping, the summary, options, and (with the owner present) live system audio. Use after changing anything under spike/ that a user would notice. For audio buffering or stop ordering, also use verify-capture-handoff.
---

# Verify captions

This skill covers `captions`, a command-line tool in `spike/`. It does not cover the desktop app in `apps/desktop`.

**Do not start the desktop app to verify anything.** `bun run tauri dev`, or opening a built `.app`, starts capturing the system's audio at once and can make macOS ask for permission. Only the owner runs it. For the app's helper use `bun run test:helper`, which gives it sound files, and never pass `cc-helper` the `--system-audio` flag.

Read [features/README.md](features/README.md) and drive every entry point your change touches.

## Launch

From the repo root:

```sh
.claude/skills/verify-captions/verify.sh build
```

It runs `swift build -c release` and records a hash of the sources. There is no server: each drive starts its own process. It does not touch `spike/.build/CaptionSpike.app`. Do not run `make-app.sh` as a routine step: it re-signs the app and macOS asks the owner for permission again.

## Doctor

```sh
.claude/skills/verify-captions/verify.sh doctor
```

Writes only evidence. Checks that the binary matches the sources, that a bad option exits 64, and that a model is cached. It cannot check capture permission.

## Drive

```sh
export RUN_ID=$(date +%Y%m%d-%H%M%S)   # keeps one run's evidence together
V=.claude/skills/verify-captions/verify.sh
$V caption    # macOS `say` makes a WAV (no sound plays), the tool captions it
$V silent     # negative control: passes when the caption checks reject silence
$V stop       # end of file, --seconds, Ctrl-C
$V options    # bad arguments
$V translate  # --translate opus and --compare; needs spike/translator/setup-opus.sh run once
$V caption --model tiny   # extra arguments go to the tool; use a new RUN_ID per model
```

Exit 0 means every line is `ok`. Runs can go side by side only with different `RUN_ID`s and no build running. None of these capture system audio.

## Evidence

`docs/verification/<RUN_ID>/<drive>/` holds `command`, `stdout`, `stderr` and `exit`. `docs/` is ignored by Git. A proof is the command plus the captions and summary it produced.

- Exit 0 from the tool does not prove captions: transcription errors only reach stderr.
- Require the spoken words in `FINAL` lines, no `transcription error:`, and sound chunks above 0.
- With `--translate`, require a ` ZH ` line for every ` FINAL ` line and no `ZH-FAILED`.
- Report the lag lines. There is no lag limit.

## Cleanup

`verify.sh` kills only the process it started and removes its own temporary WAV, also on Ctrl-C. Evidence stays. Nothing else needs tearing down.

## Traps

- `--seconds` starts counting after the model loads, so it cannot stop a stuck download. The helper has a 600 s deadline (`DEADLINE=` to change).
- `run-app.sh` does not pass on the tool's exit code. Judge a run through it by its output.
- Live capture hears everything the Mac plays, including private calls, and the permission belongs to the app. Run it only when the owner agrees. Never click a permission prompt.

# Netflix check

`spike/netflix-check.sh` finds out whether Netflix audio can be captured.

## Sub-features

- `netflix-captured`: baseline quiet, control clip heard before and after, Netflix captioned.

## How to get to it (user POV)

- Open Netflix on a paused dialogue scene, then run `./netflix-check.sh` in `spike/`.

## Driving it with netflix-check.sh

Preconditions: the owner runs it. An agent must not answer its prompts.

- **Check.** Find the `RESULT:` line, just above the final `Full log:` line. Only `CONFIRMED`, answered by the owner after reading the captions, is a pass. The log is in a temporary folder: copy it into `docs/verification/<RUN_ID>/netflix/`.

## Gotchas

- It plays a clip aloud.
- Never run against real audio so far.

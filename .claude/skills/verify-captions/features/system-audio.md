# Caption system audio

With no `--file`, the tool captions whatever the Mac is playing.

## Sub-features

- `live-caption`, `live-zeros-warning`, `live-no-callbacks-warning`.

## How to get to it (user POV)

- `./make-app.sh && ./run-app.sh` in `spike/`.

## Driving it with run-app.sh

Preconditions: the owner agrees and is present, nothing private is playing, the app is built from the current sources, one run at a time.

- **Live.** While the owner plays audio they chose:
  `d=docs/verification/$RUN_ID/live; mkdir -p $d; spike/run-app.sh --seconds 20 >$d/stdout 2>$d/stderr`
  Expect `audio is arriving` on stderr and captions that match.
- **Permission refused or silence.** Expect `WARNING: audio is exactly zero`.

## Gotchas

- A rebuilt app must be granted permission again. Ask the owner; never click it.
- A bare binary started from a terminal hears zeros. Always go through the app.
- Stop a backgrounded run with TERM or `--seconds`; background jobs in a script can ignore INT.
- Not proven by this skill yet.

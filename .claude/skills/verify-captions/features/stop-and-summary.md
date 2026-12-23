# Stop and summary

A run ends at the end of the file, after `--seconds N`, or on Ctrl-C, and prints a lag and audio summary.

## Sub-features

- `stop-eof`, `stop-seconds`, `stop-interrupt`.

## How to get to it (user POV)

- Let a `--file` run finish, pass `--seconds N`, or press Ctrl-C.

## Driving it with verify.sh

Preconditions: baseline.

- **All three.** `verify.sh stop`. Each exits 0 with a summary in `stderr` and a `FINAL` line in `stdout`. The `--seconds` and Ctrl-C runs must count under half the audio chunks of the end-of-file run, which shows they stopped early.

## Gotchas

- A second Ctrl-C kills the tool without a summary, on purpose.
- With system audio, the tap is torn down on stop. File drives do not exercise that. See verify-capture-handoff.

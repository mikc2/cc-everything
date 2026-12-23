# Translation

`--translate apple|opus` prints Traditional Chinese under each finished English line.
`--compare transcript.txt` runs both translators over a saved transcript and prints a Markdown report.

## Sub-features

- `tr-live`: one `ZH` line per `FINAL` line, in order; delays in the summary.
- `tr-fail`: a line that cannot be translated prints `ZH-FAILED`, is counted, and the run exits 1.
- `tr-load`: a translator that cannot load stops the run before any audio, saying what to do.
- `tr-stop`: the Opus-MT helper is gone after a normal end, Ctrl-C, and `captions` being killed.
- `tr-compare`: load time, first line, median, p90, max and both outputs side by side.

## How to get to it (user POV)

- `spike/translator/setup-opus.sh` once, then `swift run -c release captions --file x.wav --translate opus`.
- `captions --compare saved-output.txt` (saved `stdout` of a run, or one sentence per line).

## Driving it with verify.sh

Preconditions: baseline, and `setup-opus.sh` has been run.

- **All.** `verify.sh translate`. `opus/stdout` shows the pairs. `dies/` uses `translator/stub_helper.py` to fail on purpose and passes only if the failure is reported. `group-interrupt/` signals the whole process group, as a terminal does.

## Gotchas

- Apple translation needs macOS 26 and an installed language pack (System Settings, General, Language & Region, Translation Languages). Only the owner installs it; never click a download prompt. Until then the drive prints `NOT RUN` for Apple and checks Opus-MT only.
- The drive does not show that the translations are good. Read them.

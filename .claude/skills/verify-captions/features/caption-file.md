# Caption a file

`captions --file x.wav` plays a PCM WAV at real time and prints captions with timestamps and lag.

## Sub-features

- `file-caption`: partial (`...`) and `FINAL` lines.
- `file-silence`: a silent file produces no captions.

## How to get to it (user POV)

- `swift run -c release captions --file /path/to/speech.wav` in `spike/`.
- `./run-app.sh --file x.wav` in `spike/` (through the app). Not driven yet.

## Driving it with verify.sh

Preconditions: baseline.

- **Speech.** `verify.sh caption`. At least 4 of 6 marker words appear in `FINAL` lines; `caption/stdout` shows the lines.
- **Silence.** `verify.sh silent`. Passes when the tool exits 0, reports `with sound: 0`, prints nothing, and the sound and word checks reject it.

## Gotchas

- The file must be PCM WAV. The helper uses 16 kHz mono from `say -v Samantha`.
- Synthetic speech is clean. It says nothing about accuracy on real dialogue.

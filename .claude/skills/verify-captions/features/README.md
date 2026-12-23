# Captions verification map

What a user of `captions` can do. Set up as in [../SKILL.md](../SKILL.md): build, then doctor.

## Baseline preconditions

- `verify.sh build` and `verify.sh doctor` pass.
- File drives need nothing else. Live drives need the owner present.

## Driving conventions

- Start each drive as a new process. Use generated audio, never someone's recording.
- Report a feature you could not drive as not verified, with the reason. A file run does not stand in for live capture.

## Features

- [Caption a file](./caption-file.md)
- [Stop and summary](./stop-and-summary.md)
- [Models and options](./models-and-options.md)
- [Translation](./translation.md)
- [Caption system audio](./system-audio.md) (needs the owner)
- [Netflix check](./netflix-check.md) (only the owner can run it)

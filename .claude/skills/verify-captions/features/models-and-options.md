# Models and options

`--model tiny|small|medium` (default `medium`), and a usage message for bad arguments, including bad `--translate` and `--compare` ones.

## Sub-features

- `opt-bad`: exit 64 with usage. `opt-model`: each model captions.

## How to get to it (user POV)

- Command-line arguments.

## Driving it with verify.sh

Preconditions: baseline.

- **Bad arguments.** `verify.sh options`. Each exits 64 and prints `usage:` to stderr.
- **Other models.** `RUN_ID=<new> verify.sh caption --model tiny`, then the same with `small`. Same checks as a default run; `caption/command` shows the model.

## Gotchas

- A model not yet cached is downloaded from the network first.

# Spike: system audio to English and Chinese captions

A command-line tool that taps what the Mac is playing and prints English captions with
timestamps, using [Moonshine](https://github.com/moonshine-ai/moonshine-swift). It can also translate
each finished line into Traditional Chinese. Needs macOS 14.2 or later.

## Run

    swift build -c release
    swift run -c release captions --file /path/to/speech.wav
    ./make-app.sh && ./run-app.sh

| Argument | Meaning |
| --- | --- |
| `--file x.wav` | Caption a PCM WAV file, played at real time, instead of system audio. |
| `--model tiny\|small\|medium` | Default `medium`. Downloaded to `~/Library/Caches` on first use. |
| `--seconds N` | Stop after N seconds. Ctrl-C also stops cleanly. |
| `--translate apple\|opus` | Also print Traditional Chinese for each `FINAL` line. |
| `--to <code>` | With `--translate`. `zh-Hant` (default), `zh-Hans`, `ja`, `ko`, `es`, `fr`, `de`, `it` or `pt`; all but `zh-Hant` work with `apple` only. |
| `--compare t.txt` | Run both translators over a saved transcript and print a report. No audio. |

Each line shows the start and end of the line in seconds since capture began, then `...` for
text that may still change or `FINAL`, then the lag: the time from capturing the end of that
audio to printing it. A final line can end after the last word, so its lag is not the whole wait
after someone stops speaking.

## Translation

A `ZH` line follows each `FINAL` line, with the same times, in order. `after` is the time from the
final line to the Chinese, including any lines still ahead of it. Translation never holds up
captions, and lines still waiting are translated before the summary. A line that cannot be
translated prints `ZH-FAILED` and the run exits 1.

**Opus-MT** ([Helsinki-NLP/opus-mt-en-zh](https://huggingface.co/Helsinki-NLP/opus-mt-en-zh), pinned
revision, run with CTranslate2). Set it up once; it needs [uv](https://docs.astral.sh/uv/):

    translator/setup-opus.sh

It puts a Python environment, the packages and the model in
`~/Library/Caches/cc-everything/translation`. With Homebrew's Python installed, that environment
links to it rather than carrying its own, so removing it there breaks the helper. The
converted model is 299 MB. The model translates one sentence at a time and drops the rest of a
longer line, so the helper splits each line at sentence ends first. It also still writes some
Simplified characters, so the helper passes its output through OpenCC (`s2tw`). `captions` starts one Python helper (`translator/opus_helper.py`) and
stops it when it ends. This is a spike: the helper is run from the source tree, and a shipped app
would need to carry the runtime and model some other way.

`--translate apple --to ja` translates into Japanese instead, to try it out. Those lines are
labelled `JA`. It needs the English and Japanese packs, and Opus-MT cannot do it.

**Apple** (Translation framework) needs macOS 26 and the language pack: System Settings, General,
Language & Region, Translation Languages. Without it, `--translate apple` stops before any audio.

`--compare` accepts saved `captions` output (it takes the `FINAL` lines) or one sentence per line.

## Permission

Capturing system audio needs the user's permission (System Settings, Privacy & Security, Screen &
System Audio Recording). Without it there is **no error**: the audio is all zeros.

A bare binary started from a terminal can be charged to the terminal, and then hears only zeros
without ever asking. So capture system audio through the app: `./make-app.sh` builds
`.build/CaptionSpike.app` (bundle id `com.cceverything.spike`, ad-hoc signed), and `./run-app.sh`
launches it with `open` and shows its output. It takes the same arguments. Run `./make-app.sh`
again after changing code; macOS then asks for permission again.

The warnings on stderr:

- `audio is exactly zero`: buffers arrive but hold nothing. Normal when nothing is playing; a
  problem only if something is.
- `no audio callbacks at all`: nothing is arriving from the tap.

## Netflix check

Open Netflix on a scene with dialogue, leave it paused, then in this folder run:

    ./netflix-check.sh

Keep everything else on the Mac quiet. The script checks for a silent baseline, plays a control
clip, asks you to play Netflix for 30 seconds, then plays the clip again. The control phases count
only if the clip's words are captioned. Netflix is reported as confirmed only if you answer, at the
end, that the captions shown match the dialogue.

## Tests

    swift test
    CAPTIONS_MODEL_TESTS=1 swift test

The second also runs the tests that need the model (downloaded on first use) and macOS `say`.

## Layout

- `Sources/CaptionKit`: `AudioSource` with two adapters (`SystemAudioTap`, `WavFileSource`),
  `Captioner` (audio in, `CaptionEvent` out), `SignalMonitor` and `AudioTimeline`.
  `Translator` is implemented by `AppleTranslator` here; `TranslationQueue` runs a translator over
  final lines in order.
- `Sources/cc-helper`: what the desktop app runs. It takes `--system-audio` or `--file x.wav`
  (there is no default), writes one JSON line per event and stops when its stdin closes.
  `build-helper.sh` builds it and puts it where Tauri looks for it.
- `Sources/OpusKit`: the Opus-MT adapter and the options of `captions`. The app does not link it.
- `Sources/captions`: the command-line tool.
- `translator`: the Opus-MT helper, its setup script, pinned dependencies and a stub for tests.

If audio stops arriving (not just falls silent), `Captioner` feeds silence so that the open line
still finishes.

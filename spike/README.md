# Spike: system audio to English captions

A command-line tool that taps what the Mac is playing and prints English captions with
timestamps, using [Moonshine](https://github.com/moonshine-ai/moonshine-swift). Needs macOS 14.2
or later.

## Run

    swift build -c release
    swift run -c release captions --file /path/to/speech.wav
    ./make-app.sh && ./run-app.sh

| Argument | Meaning |
| --- | --- |
| `--file x.wav` | Caption a PCM WAV file, played at real time, instead of system audio. |
| `--model tiny\|small\|medium` | Default `medium`. Downloaded to `~/Library/Caches` on first use. |
| `--seconds N` | Stop after N seconds. Ctrl-C also stops cleanly. |

Each line shows the start and end of the line in seconds since capture began, then `...` for
text that may still change or `FINAL`, then the lag: the time from capturing the end of that
audio to printing it. A final line can end after the last word, so its lag is not the whole wait
after someone stops speaking.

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
- `Sources/captions`: the command-line tool.

If audio stops arriving (not just falls silent), `Captioner` feeds silence so that the open line
still finishes.

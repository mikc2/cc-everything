# CC Everything

Live captions in a strip at the bottom of the screen for anything playing on the computer, for people who can't keep up with fast speech.

> Early stage: there is no packaged release yet. The app captions whatever the Mac is playing, calls included, and translates each finished line into Traditional Chinese. Sound and text stay on the Mac.

Start or stop, show or hide, Settings and Quit are in the "CC" menu bar menu. Shortcuts: Option-Command-C (start or stop), Option-Command-H (show or hide), Option-Command-Up (scroll back), Option-Command-Down (return to live).

macOS asks for permission to record system audio the first time captions start. Without it the strip says it hears nothing.

Chinese needs Apple's language pack: System Settings, General, Language & Region, Translation Languages, then download English and Chinese (Mandarin, Traditional). Captions work in English without it.

## Requirements

- macOS 26 or later on Apple silicon
- Xcode (the speech helper is Swift)
- [bun](https://bun.sh)
- Rust

## Start the app

```
bun install
bun run tauri dev
```

The first start takes longer while Rust compiles. Press Ctrl+C to stop. The app uses port 1430, so run only one copy. Started this way, macOS may count the audio permission as the terminal's. To give it to the app itself, build it with `bun run tauri build --bundles app` and open the app from Finder.

## Other commands

| Command | What it does |
| --- | --- |
| `bun run dev` | The page only, at http://localhost:1430 |
| `bun run typecheck` | TypeScript check |
| `bun run test` | TypeScript and Rust tests |
| `bun run build` | Frontend build |
| `bun run build:helper` | Build the speech helper for the app (dev, build, test and lint do this) |
| `bun run test:helper` | Run the real helper on a sound file; needs the medium model (downloaded on first use) and the language pack |
| `bun run lint` | Rust and Swift checks (run `bun run build` first on a fresh clone) |

# CC Everything

Live captions in a strip at the bottom of the screen for anything playing on the computer, for people who can't keep up with fast speech.

> Early stage: the app lives in the menu bar and shows a caption strip with made-up sample captions. It does not capture audio yet.

Start or stop, show or hide, Settings and Quit are in the "CC" menu bar menu. Shortcuts: Option-Command-C (start or stop), Option-Command-H (show or hide), Option-Command-Up (scroll back), Option-Command-Down (return to live).

## Requirements

- macOS with the Xcode command line tools
- [bun](https://bun.sh)
- Rust

## Start the app

```
bun install
bun run tauri dev
```

The first start takes longer while Rust compiles. Press Ctrl+C to stop. The app uses port 1430, so run only one copy.

## Other commands

| Command | What it does |
| --- | --- |
| `bun run dev` | The page only, at http://localhost:1430 |
| `bun run typecheck` | TypeScript check |
| `bun run test` | TypeScript and Rust tests |
| `bun run build` | Frontend build |
| `bun run lint` | Rust and Swift checks (run `bun run build` first on a fresh clone) |

# CC Everything

English | [繁體中文](README.zh-Hant.md)

Live captions in a strip at the bottom of the screen for anything playing on the computer, for people who can't keep up with fast speech.

> Early stage: there is no packaged release yet. The app captions whatever the Mac is playing, calls included, and translates each finished line into your language (Traditional Chinese unless you choose another). Sound and text stay on the Mac.

![The caption strip, showing three lines of English with Traditional Chinese under each](images/strip.png)

## What it looks like

The strip keeps the last 3 lines on screen (you can choose 2 to 6), so you have longer to read each one. Scroll back to reread; new captions keep arriving underneath. If you want, old captions can clear, or the whole strip hide, after 5 to 60 seconds of quiet. Both are off at first, and the next speech brings the strip back.

![The strip scrolled back one line, with a count of new lines below and how to return to live](images/scroll-back.png)

Settings cover the number of lines, text size, caption alignment (left, center or right, centered at first), the spoken language, your language, translation on or off, where the strip sits, how strong its background is, whether clicks pass through it, clearing old captions or hiding the strip after a quiet spell, and the shortcuts.

<img src="images/settings.png" alt="The Settings window with Languages, Captions, Caption strip and Shortcuts sections" width="480">

The pictures are the app's own interface drawn in a browser, with made-up captions and translations. Controls look slightly different in the app.

## Install

There is no ready-made download yet, so you build the app once on your own Mac. You type a few commands into Terminal (in Applications, Utilities).

**You need:** a Mac with Apple silicon, macOS 26 or later, an internet connection, and free disk space for Xcode plus about 2 GB.

1. Install **Xcode** from the App Store. Open it once and let it finish setting up.
2. Install **Homebrew** by following the instructions at [brew.sh](https://brew.sh).
3. Install the two tools the build uses:

   ```
   brew install oven-sh/bun/bun rust
   ```

4. Download the source and build the app. This takes several minutes.

   ```
   git clone https://github.com/mikc2/cc-everything.git
   cd cc-everything
   bun install
   bun run tauri build --bundles app
   ```

5. Open the folder with the finished app, then drag **CC Everything** into your Applications folder.

   ```
   open apps/desktop/src-tauri/target/release/bundle/macos
   ```

## What you need to download

The app does not come with its models. You need an internet connection the first time; after that, captions work without one.

| What | Size | Who downloads it |
| --- | --- | --- |
| English speech model | about 270 MB | The app, by itself, the first time captions start. The strip says so while it does. |
| Japanese speech model, only if you choose Japanese | about 120 MB | The app, by itself, the first time you choose Japanese |
| Apple's translation languages | set by macOS | **You.** In System Settings, go to General, Language & Region, Translation Languages, and download both the spoken language and yours (Chinese is listed as Chinese (Mandarin, Traditional) or (Mandarin, Simplified)). Without them you get captions but no translation. |

The speech models come from [Moonshine](https://github.com/moonshine-ai/moonshine) and are kept in `~/Library/Caches/MoonshineModels`. If macOS or a cleaning tool removes them, the app downloads them again.

## The first time you open it

1. Open **CC Everything** from Applications. It has no Dock icon: look for **CC** in the menu bar at the top of the screen. Captions start by themselves.
2. When macOS asks to let it record system audio, allow it. If you missed the question, or the strip says it hears nothing, go to System Settings, Privacy & Security, Screen & System Audio Recording, and turn on CC Everything under **System Audio Recording Only**. Then choose Stop captions and Start captions in the CC menu.
3. Wait while the speech model downloads. The strip says so, and it happens only once.
4. For translation, download Apple's translation languages (the table above says where). Choose your own language in CC, Settings.
5. Play a video.

## Using it

Start or stop, show or hide, Settings and Quit are in the "CC" menu bar menu. Shortcuts: Option-Command-C (start or stop), Option-Command-H (show or hide), Option-Command-Up (scroll back), Option-Command-Down (return to live).

The app's own menus and Settings can be in English, Traditional Chinese or Simplified Chinese.

Fast speech can make very long lines. **Caption style** in Settings has a trial choice, short pieces, which cuts long English lines while they are being spoken and keeps the English only on the newest finished piece. Whole lines is the default.

The spoken language is English by default. Japanese is on trial, so the setting is greyed out until you open developer mode: hold Option while you choose Settings in the CC menu. Japanese then stays on until you quit the app, and each start is in English. Japanese captions use a smaller model.

Your language can be Traditional Chinese, Simplified Chinese, Japanese, Korean, Spanish, French, German, Italian, Portuguese, or English. If it is the spoken one, the captions show alone. Translation needs Apple's translation languages, which you download yourself (see [What you need to download](#what-you-need-to-download)).

## Update

In the `cc-everything` folder, run:

```
git pull
bun install
bun run tauri build --bundles app
```

Quit CC Everything, then drag the new app into Applications and choose Replace. macOS may ask for the audio permission again.

## Remove it

1. Choose Quit in the CC menu.
2. Drag **CC Everything** from Applications to the Trash, and delete the `cc-everything` folder you built it in.
3. To delete its data too: in Finder, choose Go, then Go to Folder, paste each of these, and move what opens to the Trash.

| Folder | What is in it |
| --- | --- |
| `~/Library/Caches/MoonshineModels` | The speech models (other apps that use Moonshine may share this folder) |
| `~/Library/Application Support/com.cceverything.desktop` | Your settings |
| `~/Library/Caches/com.cceverything.desktop` | Temporary files |
| `~/Library/WebKit/com.cceverything.desktop` | Temporary files of the app's windows |

Apple's translation languages can be removed where you downloaded them.

## For developers

Run the app from source, after installing the tools above:

```
bun install
bun run tauri dev
```

The first start takes longer while Rust compiles. Press Ctrl+C to stop. The app uses port 1430, so run only one copy. Started this way, macOS may count the audio permission as the terminal's. To give it to the app itself, build it with `bun run tauri build --bundles app` and open the app from Finder.

### Other commands

| Command | What it does |
| --- | --- |
| `bun run dev` | The page only, at http://localhost:1430 |
| `bun run typecheck` | TypeScript check |
| `bun run test` | TypeScript and Rust tests |
| `bun run build` | Frontend build |
| `bun run build:helper` | Build the speech helper for the app (dev, build, test and lint do this) |
| `bun run test:helper` | Run the real helper on a sound file; needs the medium English and small Japanese models (downloaded on first use) and the language packs |
| `bun run lint` | Rust and Swift checks (run `bun run build` first on a fresh clone) |
| `swift test --package-path spike` | Swift tests |
| `bun run clean` | Delete the debug build files (`clean:all` deletes the release ones too) |

### How it is laid out

| Folder | What is in it |
| --- | --- |
| `apps/desktop` | The Tauri app: the strip, the menu bar menu and Settings, with the Rust host in `src-tauri` |
| `packages/text-strip` | The caption lines and scroll-back, as a React component |
| `packages/overlay-shell` | The see-through, always-on-top window, in Rust |
| `spike` | The Swift helper that hears the Mac's audio, captions and translates it, and command-line tools for trying those |

## License

The code in this repository is under the [MIT License](LICENSE).

The license does not cover what the app uses but this repository does not contain:

- Speech models are downloaded on first use from [Moonshine](https://github.com/moonshine-ai/moonshine), which releases the streaming English and Japanese models used here under the MIT License.
- Translation in the app is Apple's, part of macOS.
- `spike/translator` can fetch an Opus-MT model for command-line trials. The app does not use it, and the model has its own terms.

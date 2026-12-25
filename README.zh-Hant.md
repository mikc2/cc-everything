# CC Everything

[English](README.md) | 繁體中文

為電腦正在播放的任何內容即時上字幕，顯示在螢幕底部的字幕列，給跟不上快速語音的人使用。

> 目前仍在早期階段，還沒有打包好的發行版本。App 會為 Mac 正在播放的任何聲音上字幕（包括通話），並把每一行完成的字幕翻譯成你的語言（沒有另外選擇時是繁體中文）。聲音和文字都只留在這台 Mac 上。

![字幕列顯示三行英文，每行下面有繁體中文](images/strip.png)

## 需要下載的模型

App 本身不包含模型。第一次使用需要連上網路；下載完成後，字幕不需要網路也能運作。

| 項目 | 大小 | 由誰下載 |
| --- | --- | --- |
| 英文語音模型 | 約 270 MB | App 在第一次開始字幕時自動下載，下載期間字幕列會顯示提示 |
| 日文語音模型（只有選擇日文時需要） | 約 120 MB | App 在第一次選擇日文時自動下載 |
| Apple 翻譯語言 | 由 macOS 決定 | **需要你自己下載。** 前往「系統設定」>「一般」>「語言與地區」>「翻譯語言」，下載影片語言和你的母語（中文列為「中文（國語，繁體）」或「中文（國語，簡體）」）。沒有下載的話只有字幕，沒有翻譯。 |

語音模型來自 [Moonshine](https://github.com/moonshine-ai/moonshine)，存放在 `~/Library/Caches/MoonshineModels`。如果被 macOS 或清理工具刪除，App 會重新下載。

## 畫面

字幕列會保留最後 3 行（可選 2 至 6 行），讓你有更多時間閱讀每一行。可以回看重讀，新字幕會繼續在下方累積。你也可以設定安靜 5 至 60 秒後清除舊字幕，或隱藏整個字幕列。兩項預設都是關閉的，下一次有人說話時字幕列會回來。

![字幕列往回一行，顯示下方的新字幕行數，以及如何回到最新字幕](images/scroll-back.png)

設定項目包括：畫面上的行數、文字大小、字幕對齊（靠左、置中或靠右，預設置中）、影片語言、我的母語、是否顯示翻譯、字幕列的位置、背景深淺、是否讓點按穿透字幕列、安靜時清除舊字幕或隱藏字幕列，以及快速鍵。

<img src="images/settings.png" alt="設定視窗，包括語言、字幕、字幕列和快速鍵四個部分" width="480">

圖片是在瀏覽器裡畫出的 App 介面（英文版），字幕和翻譯是虛構的。App 裡的控制項外觀略有不同。

## 使用方法

開始或停止字幕、顯示或隱藏字幕列、設定和結束，都在選單列的「CC」選單裡。快速鍵：Option-Command-C（開始或停止字幕）、Option-Command-H（顯示或隱藏字幕列）、Option-Command-向上鍵（回看）、Option-Command-向下鍵（回到最新字幕）。

App 本身的選單和設定可使用英文、繁體中文或簡體中文。

語速快的時候，一行字幕可能很長。設定裡的「字幕樣式」有一個試用選項「短句」：英文長句會在說話時切成短句，只有最新完成的短句保留英文。預設是「整句」。

第一次開始字幕時，macOS 會要求錄製系統音訊的權限。沒有這個權限，字幕列會顯示沒有聽到聲音。

影片語言預設是英文。日文仍在試驗中，所以這個設定是灰色的，要開啟開發者模式才能選擇：在 CC 選單中選擇「設定」時按住 Option 鍵。選擇日文後會一直使用到結束 App，每次啟動都回到英文。日文字幕使用較小的模型。

你的母語可以是繁體中文、簡體中文、日文、韓文、西班牙文、法文、德文、義大利文、葡萄牙文或英文。如果和影片語言相同，就只顯示一行字幕。翻譯需要你自己下載 Apple 翻譯語言（見[需要下載的模型](#需要下載的模型)）。

## 系統需求

- 配備 Apple 晶片的 Mac，macOS 26 或以上版本
- Xcode（語音輔助程式以 Swift 編寫）
- [bun](https://bun.sh)
- Rust

## 啟動 App

```
git clone https://github.com/mikc2/cc-everything.git
cd cc-everything
bun install
bun run tauri dev
```

第一次啟動需要編譯 Rust，時間會較長。按 Ctrl+C 停止。App 使用連接埠 1430，所以同一時間只能執行一個。用這種方式啟動時，macOS 可能把音訊權限算在終端機上。要把權限授予 App 本身，請執行 `bun run tauri build --bundles app`，然後從 Finder 打開 App。

## 其他指令

| 指令 | 用途 |
| --- | --- |
| `bun run dev` | 只啟動網頁部分，網址是 http://localhost:1430 |
| `bun run typecheck` | TypeScript 型別檢查 |
| `bun run test` | TypeScript 和 Rust 測試 |
| `bun run build` | 建置前端 |
| `bun run build:helper` | 建置 App 使用的語音輔助程式（dev、build、test 和 lint 會自動執行） |
| `bun run test:helper` | 用聲音檔執行真正的輔助程式；需要 medium 英文模型、small 日文模型（第一次使用時下載）和翻譯語言 |
| `bun run lint` | Rust 和 Swift 檢查（剛複製的專案要先執行 `bun run build`） |
| `swift test --package-path spike` | Swift 測試 |
| `bun run clean` | 刪除除錯版的建置檔案（`clean:all` 連發行版一併刪除） |

## 資料夾結構

| 資料夾 | 內容 |
| --- | --- |
| `apps/desktop` | Tauri App：字幕列、選單列選單和設定，Rust 主程式在 `src-tauri` |
| `packages/text-strip` | 字幕行和回看功能，以 React 元件實作 |
| `packages/overlay-shell` | 透明、保持在最上層的視窗，以 Rust 實作 |
| `spike` | 收聽 Mac 聲音、產生字幕和翻譯的 Swift 輔助程式，以及用來試驗它們的命令列工具 |

## 授權

本儲存庫的程式碼採用 [MIT 授權](LICENSE)。

授權不包括 App 有使用、但不在本儲存庫內的東西：

- 語音模型在第一次使用時從 [Moonshine](https://github.com/moonshine-ai/moonshine) 下載。這裡使用的英文和日文串流模型，Moonshine 以 MIT 授權發布。
- App 裡的翻譯功能由 Apple 提供，是 macOS 的一部分。
- `spike/translator` 可以下載 Opus-MT 模型在命令列試用。App 不使用它，該模型有自己的授權條款。

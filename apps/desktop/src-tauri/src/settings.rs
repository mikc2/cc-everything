//! The saved settings: their shape, their rules and the file they live in.

use crate::i18n::{AppLanguage, Key, Text};
use crate::shortcuts::Shortcuts;
use serde::de::DeserializeOwned;
use serde::{Deserialize, Deserializer, Serialize};
use std::ops::RangeInclusive;
use std::path::{Path, PathBuf};
use std::{fs, io};

pub const FILE_NAME: &str = "settings.json";
pub const CORRUPT_FILE_NAME: &str = "settings.corrupt.json";

const LINES_HELD: RangeInclusive<u8> = 2..=6;
const TEXT_SIZE: RangeInclusive<u8> = 16..=30;
/// Strip background opacity in percent.
const BACKGROUND: RangeInclusive<u8> = 0..=100;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Position {
    Bottom,
    Top,
}

/// How the caption lines sit across the strip.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum TextAlign {
    Left,
    #[default]
    Center,
    Right,
}

/// Whether captions are the engine's own lines, or short pieces with the language
/// heard kept on the newest one only. Pieces are on trial.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum CaptionStyle {
    #[default]
    Lines,
    Pieces,
}

impl CaptionStyle {
    /// What the helper calls it.
    pub fn code(self) -> &'static str {
        match self {
            CaptionStyle::Lines => "lines",
            CaptionStyle::Pieces => "pieces",
        }
    }
}

/// How many seconds without a new caption before the strip tidies itself away.
/// Off unless chosen: captions that go too soon are what the app is against.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum QuietSpell {
    #[default]
    #[serde(rename = "off")]
    Off,
    #[serde(rename = "5")]
    Five,
    #[serde(rename = "10")]
    Ten,
    #[serde(rename = "30")]
    Thirty,
    #[serde(rename = "60")]
    Sixty,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum SpeechModel {
    Tiny,
    Small,
    Medium,
}

impl SpeechModel {
    /// What the helper calls it.
    pub fn name(self) -> &'static str {
        match self {
            SpeechModel::Tiny => "tiny",
            SpeechModel::Small => "small",
            SpeechModel::Medium => "medium",
        }
    }
}

/// The language heard, chosen by hand: what the captions are in.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum SpokenLanguage {
    #[default]
    #[serde(rename = "en")]
    English,
    #[serde(rename = "ja")]
    Japanese,
}

impl SpokenLanguage {
    /// What the helper calls it.
    pub fn code(self) -> &'static str {
        match self {
            SpokenLanguage::English => "en",
            SpokenLanguage::Japanese => "ja",
        }
    }
}

/// The reader's own language: what the second caption line is in. When it is the
/// language heard, there is no second line.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum NativeLanguage {
    #[default]
    #[serde(rename = "zh-Hant")]
    TraditionalChinese,
    #[serde(rename = "zh-Hans")]
    SimplifiedChinese,
    #[serde(rename = "en")]
    English,
    #[serde(rename = "ja")]
    Japanese,
    #[serde(rename = "ko")]
    Korean,
    #[serde(rename = "es")]
    Spanish,
    #[serde(rename = "fr")]
    French,
    #[serde(rename = "de")]
    German,
    #[serde(rename = "it")]
    Italian,
    #[serde(rename = "pt")]
    Portuguese,
}

impl NativeLanguage {
    /// What the helper calls it.
    pub fn code(self) -> &'static str {
        match self {
            NativeLanguage::TraditionalChinese => "zh-Hant",
            NativeLanguage::SimplifiedChinese => "zh-Hans",
            NativeLanguage::English => "en",
            NativeLanguage::Japanese => "ja",
            NativeLanguage::Korean => "ko",
            NativeLanguage::Spanish => "es",
            NativeLanguage::French => "fr",
            NativeLanguage::German => "de",
            NativeLanguage::Italian => "it",
            NativeLanguage::Portuguese => "pt",
        }
    }
}

/// A missing field takes its default, so an older file still loads.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct Settings {
    pub translation: bool,
    pub lines_held: u8,
    pub text_size: u8,
    #[serde(deserialize_with = "or_default")]
    pub text_align: TextAlign,
    #[serde(deserialize_with = "or_default")]
    pub caption_style: CaptionStyle,
    /// The quiet spell after which old captions clear.
    #[serde(deserialize_with = "or_default")]
    pub auto_clear: QuietSpell,
    /// The quiet spell after which the whole strip hides.
    #[serde(deserialize_with = "or_default")]
    pub auto_hide: QuietSpell,
    pub position: Position,
    pub background: u8,
    pub click_through: bool,
    pub shortcuts: Shortcuts,
    pub speech_model: SpeechModel,
    pub show_lag: bool,
    #[serde(deserialize_with = "or_default")]
    pub app_language: AppLanguage,
    #[serde(deserialize_with = "or_default")]
    pub native_language: NativeLanguage,
    #[serde(deserialize_with = "or_default")]
    pub spoken_language: SpokenLanguage,
}

impl Default for Settings {
    fn default() -> Self {
        Settings {
            translation: true,
            lines_held: 3,
            text_size: 23,
            text_align: TextAlign::Center,
            caption_style: CaptionStyle::Lines,
            auto_clear: QuietSpell::Off,
            auto_hide: QuietSpell::Off,
            position: Position::Bottom,
            background: 55,
            click_through: true,
            shortcuts: Shortcuts::default(),
            speech_model: SpeechModel::Medium,
            show_lag: false,
            app_language: AppLanguage::System,
            native_language: NativeLanguage::TraditionalChinese,
            spoken_language: SpokenLanguage::English,
        }
    }
}

impl Settings {
    /// Whether captions need a second line: not when what is heard is already
    /// in the reader's language.
    pub fn translates(&self) -> bool {
        self.native_language.code() != self.spoken_language.code()
    }

    pub fn validate(&self) -> Result<(), Text> {
        check(Key::LinesHeld, self.lines_held, LINES_HELD)?;
        check(Key::TextSize, self.text_size, TEXT_SIZE)?;
        check(Key::Background, self.background, BACKGROUND)?;
        self.shortcuts.validate()
    }
}

/// A value this version doesn't know, perhaps from a newer one, takes the
/// default instead of spoiling every other setting.
fn or_default<'de, D, T>(deserializer: D) -> Result<T, D::Error>
where
    D: Deserializer<'de>,
    T: DeserializeOwned + Default,
{
    let value = serde_json::Value::deserialize(deserializer)?;
    Ok(T::deserialize(value).unwrap_or_default())
}

fn check(name: Key, value: u8, range: RangeInclusive<u8>) -> Result<(), Text> {
    if range.contains(&value) {
        return Ok(());
    }
    Err(Text::from(Key::Range)
        .with("name", name)
        .with("min", Text::raw(range.start()))
        .with("max", Text::raw(range.end()))
        .with("value", Text::raw(value)))
}

fn parse(bytes: &[u8]) -> Result<Settings, Text> {
    let value: serde_json::Value = serde_json::from_slice(bytes).map_err(Text::raw)?;
    // serde would also read a struct from a list, taking `[]` for all defaults.
    if !value.is_object() {
        return Err(Key::NotSettings.into());
    }
    let mut settings: Settings = serde_json::from_value(value).map_err(Text::raw)?;
    settings.shortcuts = settings.shortcuts.canonical()?;
    settings.validate()?;
    Ok(settings)
}

/// Where changes are saved.
#[derive(Debug, PartialEq)]
pub enum Store {
    /// The settings file in this directory.
    File(PathBuf),
    /// There is a file that couldn't be read or moved aside. It may be the
    /// user's good settings, so nothing is written over it.
    LeftAlone { why: Text },
}

impl Store {
    /// Writes beside the file and renames over it, so a crash leaves the old
    /// one whole. A file being left alone is not written, which is not an error:
    /// the change then lasts until the app quits.
    pub fn save(&self, settings: &Settings) -> Result<(), Text> {
        match self {
            Store::File(dir) => write(dir, settings)
                .map_err(|e| Text::from(Key::SaveFailed).with("error", Text::raw(e))),
            Store::LeftAlone { .. } => Ok(()),
        }
    }

    /// Something that stays true for as long as this store is in use.
    pub fn standing_notice(&self) -> Option<&Text> {
        match self {
            Store::File(_) => None,
            Store::LeftAlone { why } => Some(why),
        }
    }
}

fn write(dir: &Path, settings: &Settings) -> io::Result<()> {
    fs::create_dir_all(dir)?;
    let temporary = dir.join(format!("{FILE_NAME}.tmp"));
    fs::write(&temporary, serde_json::to_vec_pretty(settings)?)?;
    fs::rename(temporary, dir.join(FILE_NAME))
}

/// Renames the settings file to the first free "corrupt" name, so an earlier
/// kept copy is never replaced. Returns that name.
fn set_aside(dir: &Path) -> io::Result<String> {
    let name = (1..=1000)
        .map(|n| match n {
            1 => CORRUPT_FILE_NAME.to_owned(),
            n => format!("settings.corrupt-{n}.json"),
        })
        .find(|name| dir.join(name).try_exists().is_ok_and(|taken| !taken))
        .ok_or_else(|| io::Error::other("no free name for a copy"))?;
    fs::rename(dir.join(FILE_NAME), dir.join(&name))?;
    Ok(name)
}

pub struct Loaded {
    pub settings: Settings,
    pub store: Store,
    /// News about this load, stale once something has been saved.
    pub notice: Option<Text>,
}

/// The saved settings, or the defaults with a sentence saying why. A corrupt
/// file is renamed, so the next save doesn't destroy it.
pub fn load(dir: &Path) -> Loaded {
    let defaults = |store, notice| Loaded {
        settings: Settings::default(),
        store,
        notice,
    };
    let file = || Store::File(dir.to_owned());
    let bytes = match fs::read(dir.join(FILE_NAME)) {
        Ok(bytes) => bytes,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return defaults(file(), None),
        Err(e) => {
            let why = Text::from(Key::Unopenable).with("error", Text::raw(e));
            return defaults(Store::LeftAlone { why }, None);
        }
    };
    let problem = match parse(&bytes) {
        Ok(settings) => {
            return Loaded {
                settings,
                store: file(),
                notice: None,
            };
        }
        Err(problem) => problem,
    };
    match set_aside(dir) {
        Ok(name) => defaults(
            file(),
            Some(
                Text::from(Key::UnreadableKept)
                    .with("problem", problem)
                    .with("name", Text::raw(name)),
            ),
        ),
        Err(e) => {
            let why = Text::from(Key::UnreadableLeft)
                .with("problem", problem)
                .with("error", Text::raw(e));
            defaults(Store::LeftAlone { why }, None)
        }
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;
    use crate::i18n::Language;
    use std::sync::atomic::{AtomicU32, Ordering};

    fn english(text: &Text) -> String {
        text.render(Language::English)
    }

    /// A fresh directory per test, removed when it goes out of scope.
    pub struct TempDir(pub PathBuf);

    impl TempDir {
        pub fn new() -> Self {
            static NEXT: AtomicU32 = AtomicU32::new(0);
            let n = NEXT.fetch_add(1, Ordering::Relaxed);
            let path = std::env::temp_dir().join(format!("cc-settings-{}-{n}", std::process::id()));
            let _ = fs::remove_dir_all(&path);
            fs::create_dir_all(&path).unwrap();
            TempDir(path)
        }
    }

    impl Drop for TempDir {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    #[cfg(unix)]
    pub fn set_mode(path: &Path, mode: u32) {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(path, fs::Permissions::from_mode(mode)).unwrap();
    }

    #[test]
    fn saved_settings_load_again() {
        let dir = TempDir::new();
        let first = load(&dir.0);
        assert_eq!((first.settings, first.notice), (Settings::default(), None));
        let changed = Settings {
            lines_held: 5,
            position: Position::Top,
            ..Settings::default()
        };
        first.store.save(&changed).unwrap();
        let again = load(&dir.0);
        assert_eq!((again.settings, again.notice), (changed, None));
    }

    #[test]
    fn corrupt_files_give_defaults_and_are_kept() {
        let duplicate = br#"{"shortcuts":{"toggleCaptions":"alt+super+KeyH"}}"#;
        let one_modifier = br#"{"shortcuts":{"scrollBack":"super+KeyV"}}"#;
        for bad in [
            &b""[..],
            b"{not json",
            b"[]",
            br#"{"linesHeld":99}"#,
            br#"{"textSize":"big"}"#,
            duplicate,
            one_modifier,
            // Not UTF-8: corruption, though reading it as text is an I/O error.
            &[0xff, 0xfe, 0x00],
        ] {
            let dir = TempDir::new();
            fs::write(dir.0.join(FILE_NAME), bad).unwrap();
            let loaded = load(&dir.0);
            assert_eq!(loaded.settings, Settings::default(), "{bad:?}");
            assert_eq!(loaded.store, Store::File(dir.0.clone()), "{bad:?}");
            assert!(english(&loaded.notice.unwrap()).contains(CORRUPT_FILE_NAME));
            assert_eq!(fs::read(dir.0.join(CORRUPT_FILE_NAME)).unwrap(), bad);
        }
    }

    #[test]
    fn a_later_corrupt_file_does_not_replace_an_earlier_copy() {
        let dir = TempDir::new();
        for bad in ["first", "second", "third"] {
            fs::write(dir.0.join(FILE_NAME), bad).unwrap();
            load(&dir.0);
        }
        let kept = |name: &str| fs::read_to_string(dir.0.join(name)).unwrap();
        assert_eq!(kept(CORRUPT_FILE_NAME), "first");
        assert_eq!(kept("settings.corrupt-2.json"), "second");
        assert_eq!(kept("settings.corrupt-3.json"), "third");
    }

    #[cfg(unix)]
    #[test]
    fn a_file_that_cannot_be_opened_is_neither_moved_nor_overwritten() {
        let dir = TempDir::new();
        let path = dir.0.join(FILE_NAME);
        fs::write(&path, r#"{"linesHeld":5}"#).unwrap();
        set_mode(&path, 0o000);
        let loaded = load(&dir.0);
        loaded.store.save(&Settings::default()).unwrap();
        set_mode(&path, 0o600);

        assert!(english(loaded.store.standing_notice().unwrap()).contains("opened"));
        assert_eq!(fs::read_to_string(&path).unwrap(), r#"{"linesHeld":5}"#);
        assert!(!dir.0.join(CORRUPT_FILE_NAME).exists());
    }

    #[cfg(unix)]
    #[test]
    fn a_corrupt_file_that_cannot_be_moved_is_not_overwritten() {
        let dir = TempDir::new();
        fs::write(dir.0.join(FILE_NAME), "{not json").unwrap();
        set_mode(&dir.0, 0o500);
        let loaded = load(&dir.0);
        set_mode(&dir.0, 0o700);
        loaded.store.save(&Settings::default()).unwrap();

        assert!(loaded.store.standing_notice().is_some());
        assert_eq!(
            fs::read_to_string(dir.0.join(FILE_NAME)).unwrap(),
            "{not json"
        );
    }

    #[test]
    fn missing_and_unknown_fields_are_fine() {
        let settings = parse(br#"{"linesHeld":4,"fromTheFuture":true}"#).unwrap();
        assert_eq!(
            settings,
            Settings {
                lines_held: 4,
                ..Settings::default()
            }
        );
    }

    #[test]
    fn loading_rewrites_shortcuts_in_the_one_spelling() {
        let saved = br#"{"shortcuts":{"scrollBack":"Ctrl+Alt+K","returnLive":"Command+Option+J"}}"#;
        let shortcuts = parse(saved).unwrap().shortcuts;
        assert_eq!(shortcuts.scroll_back, "control+alt+KeyK");
        assert_eq!(shortcuts.return_live, "alt+super+KeyJ");
    }

    /// Phase 4 saved a choice of translator. It must not spoil the rest.
    #[test]
    fn a_file_with_the_old_translator_choice_keeps_its_other_settings() {
        for translator in ["opusMt", "apple"] {
            let saved = format!(r#"{{"linesHeld":5,"translator":"{translator}"}}"#);
            let dir = TempDir::new();
            fs::write(dir.0.join(FILE_NAME), saved).unwrap();
            let loaded = load(&dir.0);
            assert_eq!(loaded.settings.lines_held, 5);
            assert_eq!(loaded.notice, None);
        }
    }

    #[test]
    fn an_app_language_it_does_not_know_means_the_systems_and_nothing_else_is_lost() {
        for unknown in [r#""fr""#, r#""""#, "3", "null", "[]"] {
            let saved = format!(r#"{{"linesHeld":5,"appLanguage":{unknown}}}"#);
            let settings = parse(saved.as_bytes()).unwrap();
            assert_eq!(settings.app_language, AppLanguage::System, "{unknown}");
            assert_eq!(settings.lines_held, 5, "{unknown}");
        }
        let chosen = parse(br#"{"appLanguage":"zh-Hans"}"#).unwrap();
        assert_eq!(chosen.app_language, AppLanguage::SimplifiedChinese);
    }

    #[test]
    fn a_native_language_it_does_not_know_means_traditional_chinese_and_nothing_else_is_lost() {
        for unknown in [r#""xx""#, "3", "null"] {
            let saved = format!(r#"{{"translation":false,"nativeLanguage":{unknown}}}"#);
            let settings = parse(saved.as_bytes()).unwrap();
            assert_eq!(
                settings.native_language,
                NativeLanguage::TraditionalChinese,
                "{unknown}"
            );
            assert!(!settings.translation, "{unknown}");
        }
    }

    #[test]
    fn every_native_language_is_saved_as_the_code_the_helper_takes() {
        for code in [
            "zh-Hant", "zh-Hans", "en", "ja", "ko", "es", "fr", "de", "it", "pt",
        ] {
            let saved = format!(r#"{{"nativeLanguage":"{code}"}}"#);
            let settings = parse(saved.as_bytes()).unwrap();
            assert_eq!(settings.native_language.code(), code);
        }
    }

    #[test]
    fn an_older_file_and_an_unknown_caption_style_both_mean_the_engines_lines() {
        let older = parse(br#"{"linesHeld":5}"#).unwrap();
        assert_eq!(older.caption_style, CaptionStyle::Lines);
        for unknown in [r#""words""#, "3", "null"] {
            let saved = format!(r#"{{"linesHeld":5,"captionStyle":{unknown}}}"#);
            let settings = parse(saved.as_bytes()).unwrap();
            assert_eq!(settings.caption_style, CaptionStyle::Lines, "{unknown}");
            assert_eq!(settings.lines_held, 5, "{unknown}");
        }
    }

    #[test]
    fn an_older_file_and_an_unknown_quiet_spell_both_mean_off() {
        let older = parse(br#"{"linesHeld":5}"#).unwrap();
        assert_eq!(older.auto_clear, QuietSpell::Off);
        assert_eq!(older.auto_hide, QuietSpell::Off);
        for unknown in [r#""7""#, "5", r#""""#, "null"] {
            let saved = format!(r#"{{"linesHeld":5,"autoClear":{unknown},"autoHide":{unknown}}}"#);
            let settings = parse(saved.as_bytes()).unwrap();
            assert_eq!(settings.auto_clear, QuietSpell::Off, "{unknown}");
            assert_eq!(settings.auto_hide, QuietSpell::Off, "{unknown}");
            assert_eq!(settings.lines_held, 5, "{unknown}");
        }
        for (name, expected) in [
            ("off", QuietSpell::Off),
            ("5", QuietSpell::Five),
            ("10", QuietSpell::Ten),
            ("30", QuietSpell::Thirty),
            ("60", QuietSpell::Sixty),
        ] {
            let saved = format!(r#"{{"autoClear":"{name}","autoHide":"{name}"}}"#);
            let settings = parse(saved.as_bytes()).unwrap();
            assert_eq!(settings.auto_clear, expected, "{name}");
            assert_eq!(settings.auto_hide, expected, "{name}");
        }
    }

    #[test]
    fn an_older_file_and_an_unknown_alignment_both_mean_center() {
        let older = parse(br#"{"linesHeld":5}"#).unwrap();
        assert_eq!(older.text_align, TextAlign::Center);
        assert_eq!(older.lines_held, 5);
        for unknown in [r#""justify""#, "3", "null"] {
            let saved = format!(r#"{{"linesHeld":5,"textAlign":{unknown}}}"#);
            let settings = parse(saved.as_bytes()).unwrap();
            assert_eq!(settings.text_align, TextAlign::Center, "{unknown}");
            assert_eq!(settings.lines_held, 5, "{unknown}");
        }
        for (name, expected) in [
            ("left", TextAlign::Left),
            ("center", TextAlign::Center),
            ("right", TextAlign::Right),
        ] {
            let saved = format!(r#"{{"textAlign":"{name}"}}"#);
            assert_eq!(parse(saved.as_bytes()).unwrap().text_align, expected);
        }
    }

    #[test]
    fn a_file_from_before_the_spoken_language_hears_english_and_keeps_the_rest() {
        let saved = br#"{"linesHeld":5,"translation":false,"nativeLanguage":"ja"}"#;
        let settings = parse(saved).unwrap();
        assert_eq!(settings.spoken_language, SpokenLanguage::English);
        assert_eq!(settings.native_language, NativeLanguage::Japanese);
        assert_eq!((settings.lines_held, settings.translation), (5, false));
    }

    #[test]
    fn a_spoken_language_it_does_not_know_means_english_and_nothing_else_is_lost() {
        for unknown in [r#""ko""#, r#""""#, "3", "null"] {
            let saved = format!(r#"{{"linesHeld":5,"spokenLanguage":{unknown}}}"#);
            let settings = parse(saved.as_bytes()).unwrap();
            assert_eq!(
                settings.spoken_language,
                SpokenLanguage::English,
                "{unknown}"
            );
            assert_eq!(settings.lines_held, 5, "{unknown}");
        }
        let chosen = parse(br#"{"spokenLanguage":"ja"}"#).unwrap();
        assert_eq!(chosen.spoken_language.code(), "ja");
    }

    #[test]
    fn a_second_line_is_wanted_unless_the_language_heard_is_the_readers() {
        for (spoken, native, expected) in [
            ("en", "en", false),
            ("ja", "ja", false),
            ("ja", "en", true),
            ("en", "ja", true),
            ("ja", "zh-Hant", true),
        ] {
            let saved = format!(r#"{{"spokenLanguage":"{spoken}","nativeLanguage":"{native}"}}"#);
            let settings = parse(saved.as_bytes()).unwrap();
            assert_eq!(settings.translates(), expected, "{spoken} to {native}");
        }
    }

    #[test]
    fn the_strip_starts_fairly_see_through() {
        assert_eq!(Settings::default().background, 55);
    }

    #[test]
    fn each_number_is_held_to_its_range() {
        let allows = |json: &str| parse(json.as_bytes()).is_ok();
        for (field, lowest, highest) in [
            ("linesHeld", 2, 6),
            ("textSize", 16, 30),
            ("background", 0, 100),
        ] {
            let with = |value: i32| format!(r#"{{"{field}":{value}}}"#);
            assert!(allows(&with(lowest)), "{field}");
            assert!(allows(&with(highest)), "{field}");
            assert!(!allows(&with(lowest - 1)), "{field}");
            assert!(!allows(&with(highest + 1)), "{field}");
        }
    }
}

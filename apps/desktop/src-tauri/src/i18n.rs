//! The app's own text in the user's language. The web views read the same files
//! (`src/locales`), with i18next; this is the small part of it the host needs.

use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::sync::OnceLock;

/// A language the app is written in.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
pub enum Language {
    #[serde(rename = "en")]
    English,
    #[serde(rename = "zh-Hant")]
    TraditionalChinese,
    #[serde(rename = "zh-Hans")]
    SimplifiedChinese,
}

/// The "App language" setting.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum AppLanguage {
    /// The first of the Mac's preferred languages that the app is written in.
    #[default]
    #[serde(rename = "system")]
    System,
    #[serde(rename = "en")]
    English,
    #[serde(rename = "zh-Hant")]
    TraditionalChinese,
    #[serde(rename = "zh-Hans")]
    SimplifiedChinese,
}

impl AppLanguage {
    /// `preferred` is the system's languages, most wanted first.
    pub fn resolve(self, preferred: &[String]) -> Language {
        match self {
            AppLanguage::System => preferred
                .iter()
                .find_map(|tag| written_in(tag))
                .unwrap_or(Language::English),
            AppLanguage::English => Language::English,
            AppLanguage::TraditionalChinese => Language::TraditionalChinese,
            AppLanguage::SimplifiedChinese => Language::SimplifiedChinese,
        }
    }
}

/// The app's language for a tag such as `zh-Hant-TW`, if it has one. The script
/// decides, then the region.
fn written_in(tag: &str) -> Option<Language> {
    let lower = tag.to_ascii_lowercase();
    let mut parts = lower.split(['-', '_', '.']);
    match parts.next()? {
        "en" => Some(Language::English),
        "zh" => {
            let rest: Vec<&str> = parts.collect();
            let has = |part: &str| rest.contains(&part);
            let traditional =
                has("hant") || (!has("hans") && (has("tw") || has("hk") || has("mo")));
            Some(if traditional {
                Language::TraditionalChinese
            } else {
                Language::SimplifiedChinese
            })
        }
        _ => None,
    }
}

/// Every key the host uses, so that a test can find each one in the files.
macro_rules! keys {
    ($($key:ident => $name:literal,)*) => {
        #[derive(Debug, Clone, Copy, PartialEq, Eq)]
        pub enum Key {
            $($key,)*
        }

        impl Key {
            #[cfg(test)]
            pub const ALL: &[Key] = &[$(Key::$key,)*];

            pub fn name(self) -> &'static str {
                match self {
                    $(Key::$key => $name,)*
                }
            }
        }
    };
}

keys! {
    MenuQuit => "menu.quit",
    MenuSettings => "menu.settings",
    MenuStart => "menu.start",
    MenuStop => "menu.stop",
    MenuShowStrip => "menu.showStrip",
    MenuHideStrip => "menu.hideStrip",
    MenuTranslation => "menu.translation",
    MenuAudioPermission => "menu.audioPermission",
    MenuLanguagePack => "menu.languagePack",
    MenuFile => "menu.file",
    MenuEdit => "menu.edit",
    MenuUndo => "menu.undo",
    MenuRedo => "menu.redo",
    MenuCut => "menu.cut",
    MenuCopy => "menu.copy",
    MenuPaste => "menu.paste",
    MenuSelectAll => "menu.selectAll",
    MenuCloseWindow => "menu.closeWindow",
    WindowStrip => "window.strip",
    WindowSettings => "window.settings",
    StatusStopped => "status.stopped",
    StatusStarting => "status.starting",
    StatusHearingNothing => "status.hearingNothing",
    StatusCaptioning => "status.captioning",
    StatusFailed => "status.failed",
    ActionToggleCaptions => "action.toggleCaptions",
    ActionToggleStrip => "action.toggleStrip",
    ActionScrollBack => "action.scrollBack",
    ActionReturnLive => "action.returnLive",
    LinesHeld => "settings.linesHeld",
    TextSize => "settings.textSize",
    Background => "settings.background",
    Range => "error.range",
    NotSettings => "error.notSettings",
    SaveFailed => "notice.saveFailed",
    Unopenable => "notice.unopenable",
    UnreadableKept => "notice.unreadableKept",
    UnreadableLeft => "notice.unreadableLeft",
    ShortcutUsed => "shortcut.used",
    ShortcutInvalid => "shortcut.invalid",
    ShortcutTooFewModifiers => "shortcut.tooFewModifiers",
    ShortcutKeyNotAllowed => "shortcut.badKey",
    ShortcutRegisterFailed => "shortcut.registerFailed",
    ShortcutRebindFailed => "shortcut.rebindFailed",
    HelperStopped => "captions.helperStopped",
    HelperNotStarted => "captions.helperNotStarted",
    ModelLoad => "helperError.modelLoad",
    ModelNoSpace => "helperError.modelNoSpace",
    ModelDownload => "helperError.modelDownload",
    ModelOffline => "helperError.modelOffline",
    ModelSave => "helperError.modelSave",
    ModelNetwork => "helperError.modelNetwork",
    SpeechFailing => "helperError.speechFailing",
}

/// Text for the user, kept as a key and its values until it is drawn, so that it
/// is in the language of that moment, not of when it happened.
#[derive(Debug, Clone, PartialEq)]
pub enum Text {
    /// Words from elsewhere, such as the system's own. Shown as they are.
    Raw(String),
    Key(Key, Vec<(&'static str, Text)>),
}

impl Text {
    pub fn raw(words: impl ToString) -> Text {
        Text::Raw(words.to_string())
    }

    /// Fills `{{name}}` with `value`.
    pub fn with(mut self, name: &'static str, value: impl Into<Text>) -> Text {
        if let Text::Key(_, values) = &mut self {
            values.push((name, value.into()));
        }
        self
    }

    pub fn render(&self, language: Language) -> String {
        match self {
            Text::Raw(words) => words.clone(),
            Text::Key(key, values) => fill(template(language, *key), |name| {
                values
                    .iter()
                    .find(|(of, _)| *of == name)
                    .map(|(_, value)| value.render(language))
            }),
        }
    }
}

impl From<Key> for Text {
    fn from(key: Key) -> Text {
        Text::Key(key, Vec::new())
    }
}

/// The text of a key that takes no values.
pub fn t(language: Language, key: Key) -> String {
    Text::from(key).render(language)
}

/// One pass over `template`, so that a value holding braces is left alone.
fn fill(template: &str, value: impl Fn(&str) -> Option<String>) -> String {
    let mut filled = String::with_capacity(template.len());
    let mut rest = template;
    while let Some(start) = rest.find("{{") {
        let Some(length) = rest[start + 2..].find("}}") else {
            break;
        };
        let end = start + 2 + length + 2;
        filled.push_str(&rest[..start]);
        match value(&rest[start + 2..start + 2 + length]) {
            Some(value) => filled.push_str(&value),
            None => filled.push_str(&rest[start..end]),
        }
        rest = &rest[end..];
    }
    filled.push_str(rest);
    filled
}

type Strings = HashMap<String, String>;

fn strings(language: Language) -> &'static Strings {
    static ENGLISH: OnceLock<Strings> = OnceLock::new();
    static TRADITIONAL: OnceLock<Strings> = OnceLock::new();
    static SIMPLIFIED: OnceLock<Strings> = OnceLock::new();
    let (cell, json) = match language {
        Language::English => (&ENGLISH, include_str!("../../src/locales/en.json")),
        Language::TraditionalChinese => {
            (&TRADITIONAL, include_str!("../../src/locales/zh-Hant.json"))
        }
        Language::SimplifiedChinese => {
            (&SIMPLIFIED, include_str!("../../src/locales/zh-Hans.json"))
        }
    };
    cell.get_or_init(|| serde_json::from_str(json).expect("a locale file is a flat JSON object"))
}

/// English stands in for a language that lacks the key, and the key for both.
fn template(language: Language, key: Key) -> &'static str {
    let found = |language| strings(language).get(key.name()).map(String::as_str);
    found(language)
        .or_else(|| found(Language::English))
        .unwrap_or(key.name())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn system(tags: &[&str]) -> Language {
        let tags: Vec<String> = tags.iter().map(|tag| (*tag).to_owned()).collect();
        AppLanguage::System.resolve(&tags)
    }

    #[test]
    fn the_macs_languages_choose_the_apps() {
        use Language::*;
        for (tag, expected) in [
            ("zh-TW", TraditionalChinese),
            ("zh-HK", TraditionalChinese),
            ("zh-MO", TraditionalChinese),
            ("zh-Hant", TraditionalChinese),
            ("zh-Hant-TW", TraditionalChinese),
            ("zh_Hant_HK", TraditionalChinese),
            ("zh-CN", SimplifiedChinese),
            ("zh-SG", SimplifiedChinese),
            ("zh-Hans", SimplifiedChinese),
            ("zh-Hans-HK", SimplifiedChinese),
            ("zh", SimplifiedChinese),
            ("en-US", English),
            ("ja-JP", English),
            ("", English),
        ] {
            assert_eq!(system(&[tag]), expected, "{tag}");
        }
        // The first one the app is written in, as macOS does it.
        assert_eq!(system(&["ja-JP", "zh-TW", "en-US"]), TraditionalChinese);
        assert_eq!(system(&["en-GB", "zh-TW"]), English);
        assert_eq!(system(&[]), English);
    }

    #[test]
    fn a_chosen_language_ignores_the_macs() {
        let mac = ["zh-TW".to_owned()];
        assert_eq!(AppLanguage::English.resolve(&mac), Language::English);
        assert_eq!(
            AppLanguage::SimplifiedChinese.resolve(&mac),
            Language::SimplifiedChinese
        );
    }

    #[test]
    fn every_key_the_host_uses_is_in_every_file() {
        for language in [
            Language::English,
            Language::TraditionalChinese,
            Language::SimplifiedChinese,
        ] {
            for key in Key::ALL {
                assert!(
                    strings(language).contains_key(key.name()),
                    "{language:?} {}",
                    key.name()
                );
            }
        }
    }

    #[test]
    fn values_fill_their_places_and_nothing_else() {
        let text = Text::from(Key::Range)
            .with("name", Key::TextSize)
            .with("min", Text::raw(16))
            .with("max", Text::raw(30))
            .with("value", Text::raw("{{min}}"));
        assert_eq!(
            text.render(Language::English),
            "Text size must be from 16 to 30, not {{min}}."
        );
        // The name inside is in the same language as the sentence around it.
        assert_eq!(
            text.render(Language::TraditionalChinese),
            "「文字大小」必須介於 16 到 30 之間，不能是 {{min}}。"
        );
        assert_eq!(fill("{{gone}} and {{", |_| None), "{{gone}} and {{");
    }
}

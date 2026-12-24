//! What the speech helper has said: the recent caption lines and how captioning
//! is going. The other end of the protocol is `HelperMessage.swift`.

use crate::i18n::{Key, Language, Text};
use crate::settings::{NativeLanguage, SpokenLanguage};
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, VecDeque};

/// Lines kept for a strip that opens after they were said.
pub const KEPT: usize = 100;

/// Speech errors in a row, with no caption between, before the user is told.
const ERRORS_ALLOWED: u32 = 3;

/// One line of the helper's output.
#[derive(Debug, Clone, PartialEq, Deserialize)]
#[serde(tag = "event", rename_all = "camelCase")]
pub enum Message {
    Status {
        state: HelperStatus,
    },
    Caption {
        id: String,
        text: String,
        #[serde(rename = "final")]
        is_final: bool,
        lag: f64,
    },
    /// Every final line gets one. Empty if it could not be translated.
    Translation {
        id: String,
        text: String,
    },
    Translator {
        state: TranslatorState,
    },
    Audio {
        state: Audio,
    },
    Error {
        /// Which error it is, for those the app has its own words for.
        #[serde(default)]
        code: Option<String>,
        message: String,
    },
}

/// The helper's error in the app's words, or else its own. The codes are
/// `ErrorCode` in `HelperMessage.swift`.
fn helper_error(code: Option<&str>, message: String) -> Text {
    let key = match code {
        Some("modelLoad") => Key::ModelLoad,
        Some("modelNoSpace") => Key::ModelNoSpace,
        Some("modelDownload") => Key::ModelDownload,
        Some("modelOffline") => Key::ModelOffline,
        Some("modelSave") => Key::ModelSave,
        Some("modelNetwork") => Key::ModelNetwork,
        Some("speechFailing") => Key::SpeechFailing,
        _ => return Text::Raw(message),
    };
    key.into()
}

#[derive(Debug, Clone, Copy, PartialEq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum HelperStatus {
    Loading,
    Downloading,
    Listening,
    Ended,
}

#[derive(Debug, Clone, Copy, PartialEq, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum TranslatorState {
    Ready,
    LanguagePackMissing,
    Unavailable,
}

#[derive(Debug, Clone, Copy, PartialEq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Audio {
    Sound,
    Silent,
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Phase {
    #[default]
    Off,
    Loading,
    Downloading,
    Listening,
    /// The helper ran out of audio, which only a file does.
    Ended,
    Failed,
}

#[derive(Debug, Clone, Default, PartialEq)]
pub struct Status {
    pub phase: Phase,
    /// Nothing at all has been heard since listening began.
    pub silent: bool,
    /// None until the helper says.
    pub translator: Option<TranslatorState>,
    /// What is going wrong. While listening, the next caption clears it.
    pub problem: Option<Text>,
}

/// `Status` as the windows are told it, with the problem in their language.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct StatusView {
    pub phase: Phase,
    pub silent: bool,
    pub translator: Option<TranslatorState>,
    pub problem: Option<String>,
}

impl Status {
    pub fn view(&self, language: Language) -> StatusView {
        StatusView {
            phase: self.phase,
            silent: self.silent,
            translator: self.translator,
            problem: self.problem.as_ref().map(|text| text.render(language)),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Line {
    /// Unique across every run of the helper.
    pub id: String,
    pub text: String,
    /// The language `text` is in: the one its run was started to hear.
    pub lang: SpokenLanguage,
    /// None while still to come, empty if there will be none.
    pub translation: Option<String>,
    /// The language `translation` is in: the one its run was started with.
    pub translation_lang: NativeLanguage,
    #[serde(rename = "final")]
    pub is_final: bool,
    /// Seconds from hearing the end of the text to having it.
    pub lag: f64,
}

/// What a message changed.
#[derive(Debug, Default, PartialEq)]
pub struct Update {
    /// Lines to send to the strip. An empty final one is to be removed.
    pub lines: Vec<Line>,
    pub status: bool,
}

#[derive(Default)]
pub struct Captions {
    /// Counts the helpers there have been.
    run: u64,
    /// What each run hears and translates into. A run still stopping may finish
    /// its lines.
    languages: HashMap<u64, (SpokenLanguage, NativeLanguage)>,
    /// Oldest first, each with the run that said it.
    lines: VecDeque<(u64, Line)>,
    status: Status,
    /// Since the last caption.
    errors: u32,
}

impl Captions {
    pub fn status(&self) -> &Status {
        &self.status
    }

    pub fn lines(&self) -> Vec<Line> {
        self.lines.iter().map(|(_, line)| line.clone()).collect()
    }

    /// A new helper is starting. Returns its run number.
    pub fn begin(&mut self) -> u64 {
        self.run += 1;
        self.errors = 0;
        self.status = Status {
            phase: Phase::Loading,
            ..Status::default()
        };
        self.run
    }

    pub fn speaking(&mut self, run: u64, spoken: SpokenLanguage, into: NativeLanguage) {
        self.languages.insert(run, (spoken, into));
    }

    /// Captions are not wanted. A helper still stopping can finish its lines,
    /// but says nothing more about how things are.
    pub fn off(&mut self) {
        self.run += 1;
        self.status = Status::default();
    }

    pub fn failed_to_start(&mut self, why: Text) {
        self.status.phase = Phase::Failed;
        self.status.problem = Some(why);
    }

    pub fn receive(&mut self, run: u64, message: Message) -> Update {
        match message {
            Message::Caption {
                id,
                text,
                is_final,
                lag,
            } => {
                let recovered = run == self.run && !text.is_empty() && self.recovered();
                let mut update = self.caption(run, format!("{run}-{id}"), text, is_final, lag);
                update.status |= recovered;
                update
            }
            Message::Translation { id, text } => self.translation(&format!("{run}-{id}"), text),
            // The rest is news about a helper, which only the current one has.
            _ if run != self.run => Update::default(),
            Message::Status { state } => self.change(|status| {
                status.phase = match state {
                    HelperStatus::Loading => Phase::Loading,
                    HelperStatus::Downloading => Phase::Downloading,
                    HelperStatus::Listening => Phase::Listening,
                    HelperStatus::Ended => Phase::Ended,
                }
            }),
            Message::Translator { state } => self.change(|status| status.translator = Some(state)),
            Message::Audio { state } => {
                self.change(|status| status.silent = state == Audio::Silent)
            }
            Message::Error { code, message } => {
                self.errors += 1;
                // Before listening, an error is why the helper is about to go.
                if self.status.phase == Phase::Listening && self.errors < ERRORS_ALLOWED {
                    return Update::default();
                }
                let problem = helper_error(code.as_deref(), message);
                self.change(|status| status.problem = Some(problem))
            }
        }
    }

    /// Speech is coming through. True if that ends a problem.
    fn recovered(&mut self) -> bool {
        self.errors = 0;
        self.status.problem.take().is_some()
    }

    /// The helper of `run` has gone. Its unfinished lines will get nothing more.
    pub fn ended(&mut self, run: u64) -> Update {
        let mut update = Update::default();
        for (_, line) in self.lines.iter_mut().filter(|(of, _)| *of == run) {
            if !line.is_final || line.translation.is_none() {
                line.is_final = true;
                line.translation.get_or_insert_default();
                update.lines.push(line.clone());
            }
        }
        if run == self.run && self.status.phase != Phase::Ended {
            self.status.phase = Phase::Failed;
            self.status
                .problem
                .get_or_insert_with(|| Key::HelperStopped.into());
            update.status = true;
        }
        update
    }

    fn change(&mut self, change: impl FnOnce(&mut Status)) -> Update {
        let mut next = self.status.clone();
        change(&mut next);
        let status = next != self.status;
        self.status = next;
        Update {
            lines: Vec::new(),
            status,
        }
    }

    fn caption(&mut self, run: u64, id: String, text: String, is_final: bool, lag: f64) -> Update {
        let found = self.lines.iter().position(|(_, line)| line.id == id);
        let (lang, translation_lang) = self.languages.get(&run).copied().unwrap_or_default();
        let line = Line {
            id,
            text,
            lang,
            translation: None,
            translation_lang,
            is_final,
            lag,
        };
        match found {
            Some(index) => {
                let held = &mut self.lines[index].1;
                // A late partial must not rewrite a finished line.
                if held.is_final && !is_final {
                    return Update::default();
                }
                held.text.clone_from(&line.text);
                held.is_final = is_final;
                held.lag = lag;
                let line = held.clone();
                // A line can end with no words left in it.
                if line.is_final && line.text.is_empty() {
                    self.lines.remove(index);
                }
                Update {
                    lines: vec![line],
                    status: false,
                }
            }
            None if line.text.is_empty() => Update::default(),
            None => {
                self.lines.push_back((run, line.clone()));
                while self.lines.len() > KEPT {
                    self.lines.pop_front();
                }
                Update {
                    lines: vec![line],
                    status: false,
                }
            }
        }
    }

    fn translation(&mut self, id: &str, text: String) -> Update {
        let Some((_, line)) = self.lines.iter_mut().find(|(_, line)| line.id == id) else {
            return Update::default();
        };
        line.translation = Some(text);
        Update {
            lines: vec![line.clone()],
            status: false,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn message(json: &str) -> Message {
        serde_json::from_str(json).unwrap()
    }

    fn caption(id: &str, text: &str, is_final: bool) -> Message {
        Message::Caption {
            id: id.into(),
            text: text.into(),
            is_final,
            lag: 0.2,
        }
    }

    fn translation(id: &str, text: &str) -> Message {
        Message::Translation {
            id: id.into(),
            text: text.into(),
        }
    }

    fn shown(captions: &Captions) -> Vec<(String, String, Option<String>, bool)> {
        captions
            .lines()
            .into_iter()
            .map(|line| (line.id, line.text, line.translation, line.is_final))
            .collect()
    }

    fn row(
        id: &str,
        text: &str,
        translation: Option<&str>,
        is_final: bool,
    ) -> (String, String, Option<String>, bool) {
        (
            id.into(),
            text.into(),
            translation.map(Into::into),
            is_final,
        )
    }

    #[test]
    fn the_helpers_lines_are_read() {
        // As `HelperMessage.encoded` writes them, with its keys in any order.
        assert_eq!(
            message(r#"{"final":true,"text":"Hi.","lag":0.5,"id":"9","event":"caption"}"#),
            Message::Caption {
                id: "9".into(),
                text: "Hi.".into(),
                is_final: true,
                lag: 0.5
            }
        );
        assert_eq!(
            message(r#"{"event":"translator","state":"languagePackMissing"}"#),
            Message::Translator {
                state: TranslatorState::LanguagePackMissing
            }
        );
        assert_eq!(
            message(r#"{"event":"audio","state":"silent"}"#),
            Message::Audio {
                state: Audio::Silent
            }
        );
        assert_eq!(
            message(r#"{"event":"status","state":"listening"}"#),
            Message::Status {
                state: HelperStatus::Listening
            }
        );
        assert!(serde_json::from_str::<Message>(r#"{"event":"other"}"#).is_err());
    }

    #[test]
    fn a_line_keeps_the_languages_of_its_own_run() {
        let mut captions = Captions::default();
        let first = captions.begin();
        captions.speaking(first, SpokenLanguage::English, NativeLanguage::Japanese);
        captions.receive(first, caption("1", "Hi.", true));
        let second = captions.begin();
        captions.speaking(second, SpokenLanguage::Japanese, NativeLanguage::Korean);
        // The first helper is still stopping and finishes a line of its own.
        captions.receive(first, caption("2", "Bye.", true));
        captions.receive(second, caption("1", "Hello.", true));
        let languages: Vec<_> = captions
            .lines()
            .iter()
            .map(|line| line.translation_lang.code())
            .collect();
        assert_eq!(languages, ["ja", "ja", "ko"]);
        let heard: Vec<_> = captions
            .lines()
            .iter()
            .map(|line| line.lang.code())
            .collect();
        assert_eq!(heard, ["en", "en", "ja"]);
    }

    /// The names `snapshot.ts` reads.
    #[test]
    fn what_the_windows_are_sent() {
        let mut captions = Captions::default();
        let run = captions.begin();
        captions.receive(run, caption("1", "Hi.", true));
        captions.receive(
            run,
            Message::Translator {
                state: TranslatorState::LanguagePackMissing,
            },
        );
        assert_eq!(
            serde_json::to_value(captions.status().view(Language::English)).unwrap(),
            serde_json::json!({
                "phase": "loading", "silent": false,
                "translator": "languagePackMissing", "problem": null
            })
        );
        assert_eq!(
            serde_json::to_value(&captions.lines()[0]).unwrap(),
            serde_json::json!({
                "id": "1-1", "text": "Hi.", "lang": "en", "translation": null,
                "translationLang": "zh-Hant",
                "final": true, "lag": 0.2
            })
        );
    }

    #[test]
    fn a_known_error_is_said_in_the_apps_words_and_an_unknown_one_as_it_came() {
        let problem = |json: &str| {
            let mut captions = Captions::default();
            let run = captions.begin();
            captions.receive(run, message(json));
            captions.status().problem.clone().unwrap()
        };
        let known = problem(r#"{"event":"error","code":"modelOffline","message":"log only"}"#);
        assert_eq!(known, Text::from(Key::ModelOffline));
        assert!(known.render(Language::English).contains("offline"));
        for unknown in [
            r#"{"event":"error","code":"newInALaterHelper","message":"As it came."}"#,
            r#"{"event":"error","message":"As it came."}"#,
        ] {
            assert_eq!(problem(unknown), Text::raw("As it came."), "{unknown}");
        }
    }

    #[test]
    fn a_line_grows_ends_and_gets_its_translation() {
        let mut captions = Captions::default();
        let run = captions.begin();
        captions.receive(run, caption("7", "Good", false));
        captions.receive(run, caption("7", "Good morning.", true));
        // Too late to change it.
        assert_eq!(
            captions.receive(run, caption("7", "Good mourning", false)),
            Update::default()
        );
        let update = captions.receive(run, translation("7", "早安。"));
        assert_eq!(update.lines[0].translation.as_deref(), Some("早安。"));
        assert_eq!(
            shown(&captions),
            [row("1-7", "Good morning.", Some("早安。"), true)]
        );
        assert_eq!(
            captions.receive(run, translation("8", "?")),
            Update::default()
        );
    }

    #[test]
    fn a_line_that_ends_empty_is_removed() {
        let mut captions = Captions::default();
        let run = captions.begin();
        captions.receive(run, caption("1", "Um", false));
        let update = captions.receive(run, caption("1", "", true));
        assert_eq!(update.lines[0].text, "");
        assert!(captions.lines().is_empty());
        assert_eq!(
            captions.receive(run, caption("2", "", true)),
            Update::default()
        );
    }

    #[test]
    fn an_old_helper_finishes_its_lines_but_says_nothing_about_the_new_one() {
        let mut captions = Captions::default();
        let old = captions.begin();
        captions.receive(old, caption("1", "one", false));
        let new = captions.begin();
        captions.receive(new, caption("1", "first", false));
        captions.receive(old, caption("1", "one.", true));
        captions.receive(
            old,
            Message::Audio {
                state: Audio::Silent,
            },
        );
        captions.receive(
            old,
            Message::Status {
                state: HelperStatus::Ended,
            },
        );
        assert!(!captions.status().silent);
        assert_eq!(captions.status().phase, Phase::Loading);
        assert_eq!(
            shown(&captions),
            [
                row("1-1", "one.", None, true),
                row("2-1", "first", None, false)
            ]
        );
        // Ending closes only its own lines, and is no failure.
        let update = captions.ended(old);
        assert!(!update.status);
        assert_eq!(update.lines.len(), 1);
        assert_eq!(captions.status().phase, Phase::Loading);
    }

    #[test]
    fn a_helper_that_dies_is_reported_and_leaves_no_line_waiting() {
        let mut captions = Captions::default();
        let run = captions.begin();
        captions.receive(run, caption("1", "done.", true));
        captions.receive(run, caption("2", "half", false));
        let update = captions.ended(run);
        assert!(update.status);
        assert_eq!(captions.status().phase, Phase::Failed);
        assert!(captions.status().problem.is_some());
        assert_eq!(
            shown(&captions),
            [
                row("1-1", "done.", Some(""), true),
                row("1-2", "half", Some(""), true)
            ]
        );
    }

    #[test]
    fn a_helper_that_says_why_keeps_its_words() {
        let mut captions = Captions::default();
        let run = captions.begin();
        captions.receive(
            run,
            Message::Error {
                code: None,
                message: "no tap".into(),
            },
        );
        captions.ended(run);
        assert_eq!(captions.status().problem, Some(Text::raw("no tap")));
    }

    #[test]
    fn repeated_speech_errors_are_told_until_the_next_good_caption() {
        let mut captions = Captions::default();
        let old = captions.begin();
        let run = captions.begin();
        let listening = Message::Status {
            state: HelperStatus::Listening,
        };
        captions.receive(run, listening);
        let error = Message::Error {
            code: None,
            message: "It keeps failing.".into(),
        };
        // Errors with captions between them are not worth a word.
        for n in ["1", "2", "3"] {
            assert!(!captions.receive(run, error.clone()).status);
            assert!(!captions.receive(run, error.clone()).status);
            assert!(!captions.receive(run, caption(n, "fine", true)).status);
        }
        captions.receive(run, error.clone());
        captions.receive(run, error.clone());
        assert_eq!(captions.status().problem, None);
        assert!(captions.receive(run, error.clone()).status);
        assert_eq!(
            captions.status().problem,
            Some(Text::raw("It keeps failing."))
        );
        assert_eq!(captions.status().phase, Phase::Listening);
        assert!(!captions.receive(run, error).status);

        // Neither the last helper's words nor a line that came to nothing mean it works.
        captions.receive(old, caption("9", "late", true));
        captions.receive(run, caption("4", "", true));
        assert!(captions.status().problem.is_some());
        assert!(captions.receive(run, caption("5", "back", false)).status);
        assert_eq!(captions.status().problem, None);
    }

    #[test]
    fn status_is_news_only_when_it_changes() {
        let mut captions = Captions::default();
        let run = captions.begin();
        let silent = Message::Audio {
            state: Audio::Silent,
        };
        assert!(captions.receive(run, silent.clone()).status);
        assert!(!captions.receive(run, silent).status);
        captions.off();
        assert_eq!(*captions.status(), Status::default());
    }

    #[test]
    fn only_the_latest_lines_are_kept() {
        let mut captions = Captions::default();
        let run = captions.begin();
        for n in 0..KEPT + 3 {
            captions.receive(run, caption(&n.to_string(), "x", true));
        }
        assert_eq!(captions.lines().len(), KEPT);
        assert_eq!(captions.lines()[0].id, "1-3");
    }
}

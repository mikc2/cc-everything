//! The one owner of settings and session state. Every change goes through here;
//! windows and the tray only ever receive a `Snapshot`.

use crate::captions::{Captions, StatusView};
use crate::helper::Wanted;
use crate::i18n::{AppLanguage, Language, Text};
use crate::settings::{
    self, CaptionStyle, NativeLanguage, Position, QuietSpell, Settings, SpeechModel,
    SpokenLanguage, Store, TextAlign,
};
use crate::shortcuts::{Action, Registrar, Registration};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::path::PathBuf;

/// One setting changed in the Settings window or the menu.
#[derive(Debug, Clone, Deserialize)]
#[serde(tag = "kind", content = "value", rename_all = "camelCase")]
pub enum Change {
    Translation(bool),
    LinesHeld(u8),
    TextSize(u8),
    TextAlign(TextAlign),
    CaptionStyle(CaptionStyle),
    AutoClear(QuietSpell),
    AutoHide(QuietSpell),
    Position(Position),
    Background(u8),
    ClickThrough(bool),
    Shortcut { action: Action, accelerator: String },
    SpeechModel(SpeechModel),
    NativeLanguage(NativeLanguage),
    SpokenLanguage(SpokenLanguage),
    ShowLag(bool),
    AppLanguage(AppLanguage),
}

/// State that isn't saved.
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Session {
    /// Captions are wanted, so the speech helper should be running.
    pub running: bool,
    pub strip_visible: bool,
    pub developer_open: bool,
    /// Something the user should know about the settings file.
    pub notice: Option<String>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Snapshot {
    /// Rises with every snapshot, so a window can drop one that arrives late.
    pub revision: u64,
    pub platform: &'static str,
    pub settings: Settings,
    pub session: Session,
    /// How captioning is going.
    pub captions: StatusView,
    pub shortcut_errors: BTreeMap<Action, String>,
    /// The language everything above is written in, and the windows use.
    pub ui_language: Language,
}

pub struct Host<R> {
    store: Store,
    settings: Settings,
    /// Without its notice, which is kept below and written out for each snapshot.
    session: Session,
    notice: Option<Text>,
    /// The Mac's preferred languages, as they were at launch.
    preferred_languages: Vec<String>,
    shortcuts: Registration<R>,
    recording: bool,
    /// The strip has hidden itself after a quiet spell, as it last reported.
    /// Not the user's choice, which is `strip_visible`.
    asleep: bool,
    revision: u64,
    captions: Captions,
}

impl<R: Registrar> Host<R> {
    /// Loads the settings and takes the shortcuts.
    pub fn start(dir: PathBuf, registrar: R, preferred_languages: Vec<String>) -> Self {
        let settings::Loaded {
            mut settings,
            store,
            notice,
        } = settings::load(&dir);
        // Japanese is on trial: chosen in developer mode, it lasts until the app quits.
        settings.spoken_language = SpokenLanguage::default();
        let mut shortcuts = Registration::new(registrar);
        shortcuts.resume(&settings.shortcuts);
        let session = Session {
            running: true,
            strip_visible: true,
            developer_open: false,
            notice: None,
        };
        Host {
            store,
            settings,
            session,
            notice,
            preferred_languages,
            shortcuts,
            recording: false,
            asleep: false,
            revision: 0,
            captions: Captions::default(),
        }
    }

    /// The language of the app's own text now.
    fn language(&self) -> Language {
        self.settings
            .app_language
            .resolve(&self.preferred_languages)
    }

    pub fn snapshot(&mut self) -> Snapshot {
        self.revision += 1;
        let language = self.language();
        let mut session = self.session.clone();
        session.notice = self
            .notice
            .as_ref()
            .or_else(|| self.store.standing_notice())
            .map(|text| text.render(language));
        Snapshot {
            revision: self.revision,
            platform: std::env::consts::OS,
            settings: self.settings.clone(),
            session,
            captions: self.captions.status().view(language),
            shortcut_errors: self
                .shortcuts
                .errors()
                .into_iter()
                .map(|(action, text)| (action, text.render(language)))
                .collect(),
            ui_language: language,
        }
    }

    pub fn settings(&self) -> &Settings {
        &self.settings
    }

    pub fn captions(&self) -> &Captions {
        &self.captions
    }

    pub fn captions_mut(&mut self) -> &mut Captions {
        &mut self.captions
    }

    /// What the helper is to be captioning with now, if at all.
    pub fn wanted(&self) -> Option<Wanted> {
        self.session.running.then_some(Wanted {
            model: self.settings.speech_model,
            language: self.settings.spoken_language,
            translate_to: self.settings.native_language,
            // The break rules are English ones.
            style: if self.settings.spoken_language == SpokenLanguage::English {
                self.settings.caption_style
            } else {
                CaptionStyle::Lines
            },
        })
    }

    /// The strip is on screen only while captions run and it isn't hidden.
    pub fn strip_shown(&self) -> bool {
        self.session.running && self.session.strip_visible
    }

    /// Applies and saves one change. A change that can't be kept is not applied;
    /// the reason shows up in the next snapshot.
    pub fn change(&mut self, change: Change) {
        let mut next = self.settings.clone();
        match change {
            // On trial, so the window greys it out too.
            Change::SpokenLanguage(_) if !self.session.developer_open => return,
            Change::Translation(on) => next.translation = on,
            Change::LinesHeld(lines) => next.lines_held = lines,
            Change::TextSize(size) => next.text_size = size,
            Change::TextAlign(align) => next.text_align = align,
            Change::CaptionStyle(style) => next.caption_style = style,
            Change::AutoClear(spell) => next.auto_clear = spell,
            Change::AutoHide(spell) => next.auto_hide = spell,
            Change::Position(position) => next.position = position,
            Change::Background(percent) => next.background = percent,
            Change::ClickThrough(on) => next.click_through = on,
            Change::SpeechModel(model) => next.speech_model = model,
            Change::NativeLanguage(language) => next.native_language = language,
            Change::SpokenLanguage(language) => next.spoken_language = language,
            Change::ShowLag(on) => next.show_lag = on,
            Change::AppLanguage(language) => next.app_language = language,
            Change::Shortcut {
                action,
                accelerator,
            } => return self.rebind(action, &accelerator),
        }
        let kept = next.validate().and_then(|()| self.store.save(&next));
        match kept {
            Ok(()) => {
                self.settings = next;
                self.notice = None;
            }
            Err(problem) => self.notice = Some(problem),
        }
    }

    fn rebind(&mut self, action: Action, accelerator: &str) {
        let Host {
            store,
            settings,
            notice,
            shortcuts,
            ..
        } = self;
        let current = settings.shortcuts.clone();
        shortcuts.rebind(&current, action, accelerator, |next| {
            let next = Settings {
                shortcuts: next,
                ..settings.clone()
            };
            store.save(&next)?;
            *settings = next;
            *notice = None;
            Ok(())
        });
    }

    pub fn toggle_captions(&mut self) {
        self.session.running = !self.session.running;
    }

    /// Shows or hides the strip. A strip asleep looks hidden, so the press
    /// only wakes it, and says so for the strip to be told.
    pub fn toggle_strip(&mut self) -> bool {
        if self.asleep && self.strip_shown() {
            self.asleep = false;
            return true;
        }
        self.session.strip_visible = !self.session.strip_visible;
        false
    }

    pub fn set_strip_asleep(&mut self, asleep: bool) {
        self.asleep = asleep;
    }

    /// Whether clicks go to what is under the strip. One drawing nothing must
    /// not block them, whatever the setting.
    pub fn strip_passes_clicks(&self) -> bool {
        self.settings.click_through || self.asleep
    }

    /// The Settings window is recording a shortcut, so ours must not fire.
    pub fn set_recording(&mut self, recording: bool) {
        self.recording = recording;
        if recording {
            self.shortcuts.clear_refusals();
            self.shortcuts.suspend();
        } else {
            self.shortcuts.resume(&self.settings.shortcuts);
        }
    }

    pub fn recording(&self) -> bool {
        self.recording
    }

    /// Developer mode is decided afresh each time Settings is opened.
    pub fn open_settings(&mut self, developer: bool) {
        self.shortcuts.clear_refusals();
        self.session.developer_open = developer;
    }

    pub fn close_settings(&mut self) {
        self.shortcuts.clear_refusals();
        self.session.developer_open = false;
        self.set_recording(false);
    }

    pub fn action_for(&self, shortcut: &tauri_plugin_global_shortcut::Shortcut) -> Option<Action> {
        self.shortcuts.action_for(shortcut)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::settings::tests::TempDir;
    use crate::shortcuts::tests::{Fake, taken};

    fn start(dir: &TempDir) -> Host<Fake> {
        Host::start(dir.0.clone(), Fake::default(), Vec::new())
    }

    fn change(json: &str) -> Change {
        serde_json::from_str(json).unwrap()
    }

    #[test]
    fn a_change_is_saved_and_survives_a_restart() {
        let dir = TempDir::new();
        let mut host = start(&dir);
        host.change(change(r#"{"kind":"linesHeld","value":5}"#));
        host.change(change(r#"{"kind":"shortcut","value":{"action":"scrollBack","accelerator":"control+alt+KeyK"}}"#));
        let again = start(&dir);
        assert_eq!(again.settings().lines_held, 5);
        assert_eq!(again.settings().shortcuts.scroll_back, "control+alt+KeyK");
    }

    #[test]
    fn a_bad_value_is_refused_with_a_reason() {
        let dir = TempDir::new();
        let mut host = start(&dir);
        host.change(Change::TextSize(200));
        let snapshot = host.snapshot();
        assert_eq!(snapshot.settings.text_size, Settings::default().text_size);
        assert!(snapshot.session.notice.unwrap().contains("Text size"));
    }

    #[test]
    fn a_taken_shortcut_is_reported_and_not_saved() {
        let dir = TempDir::new();
        let mut host = Host::start(dir.0.clone(), taken(&["control+alt+KeyK"]), Vec::new());
        host.change(Change::Shortcut {
            action: Action::ReturnLive,
            accelerator: "control+alt+KeyK".into(),
        });
        let snapshot = host.snapshot();
        assert!(snapshot.shortcut_errors.contains_key(&Action::ReturnLive));
        assert_eq!(snapshot.settings.shortcuts, Settings::default().shortcuts);
    }

    #[test]
    fn closing_settings_ends_developer_mode_and_recording() {
        let dir = TempDir::new();
        let mut host = start(&dir);
        host.open_settings(true);
        host.set_recording(true);
        assert!(host.recording());
        let pressed = Settings::default().shortcuts.scroll_back.parse().unwrap();
        assert_eq!(host.action_for(&pressed), None);
        host.close_settings();
        assert!(!host.recording());
        assert!(!host.snapshot().session.developer_open);
        assert_eq!(host.action_for(&pressed), Some(Action::ScrollBack));
    }

    /// Puts a file where the settings directory should be, so saving fails.
    fn block_saving(dir: &TempDir) {
        std::fs::remove_dir_all(&dir.0).unwrap();
        std::fs::write(&dir.0, "in the way").unwrap();
    }

    fn unblock_saving(dir: &TempDir) {
        std::fs::remove_file(&dir.0).unwrap();
    }

    fn rebind(host: &mut Host<Fake>, accelerator: &str) {
        host.change(Change::Shortcut {
            action: Action::ScrollBack,
            accelerator: accelerator.into(),
        });
    }

    #[test]
    fn a_failed_save_is_reported_until_something_saves() {
        let dir = TempDir::new();
        let mut host = start(&dir);
        block_saving(&dir);
        host.change(Change::LinesHeld(5));
        let snapshot = host.snapshot();
        assert_eq!(snapshot.settings.lines_held, 3);
        assert!(snapshot.session.notice.unwrap().contains("Couldn't save"));

        unblock_saving(&dir);
        host.change(Change::LinesHeld(5));
        assert_eq!(host.snapshot().session.notice, None);

        // Saving a shortcut counts too.
        block_saving(&dir);
        host.change(Change::LinesHeld(4));
        unblock_saving(&dir);
        rebind(&mut host, "control+alt+KeyK");
        assert_eq!(host.snapshot().session.notice, None);
        std::fs::remove_dir_all(&dir.0).unwrap();
    }

    #[test]
    fn a_refused_shortcut_is_forgotten_once_it_is_old_news() {
        let dir = TempDir::new();
        let mut host = start(&dir);
        let forget: [fn(&mut Host<Fake>); 3] = [
            |host| host.set_recording(true),
            |host| host.open_settings(false),
            Host::close_settings,
        ];
        for forget in forget {
            rebind(&mut host, "KeyK");
            // The window stops recording right after sending the keys.
            host.set_recording(false);
            assert!(!host.snapshot().shortcut_errors.is_empty());
            forget(&mut host);
            assert!(host.snapshot().shortcut_errors.is_empty());
        }
    }

    #[cfg(unix)]
    #[test]
    fn with_an_unopenable_file_changes_apply_but_are_not_written() {
        use crate::settings::tests::set_mode;
        let dir = TempDir::new();
        let path = dir.0.join(settings::FILE_NAME);
        std::fs::write(&path, r#"{"linesHeld":5}"#).unwrap();
        set_mode(&path, 0o000);
        let mut host = start(&dir);
        host.change(Change::Translation(false));
        set_mode(&path, 0o600);

        let snapshot = host.snapshot();
        assert!(!snapshot.settings.translation);
        assert!(snapshot.session.notice.unwrap().contains("left as it is"));
        assert_eq!(
            std::fs::read_to_string(&path).unwrap(),
            r#"{"linesHeld":5}"#
        );
    }

    #[test]
    fn the_strip_shows_only_while_captions_run_and_it_is_not_hidden() {
        let dir = TempDir::new();
        let mut host = start(&dir);
        assert!(host.strip_shown());
        host.toggle_captions();
        assert!(!host.strip_shown());
        host.toggle_captions();
        host.toggle_strip();
        assert!(!host.strip_shown());
        host.toggle_captions();
        assert!(!host.strip_shown());
    }

    #[test]
    fn a_sleeping_strip_passes_clicks_through_whatever_the_setting() {
        let dir = TempDir::new();
        let mut host = start(&dir);
        host.change(Change::ClickThrough(false));
        assert!(!host.strip_passes_clicks());
        host.set_strip_asleep(true);
        assert!(host.strip_passes_clicks());
        host.set_strip_asleep(false);
        assert!(!host.strip_passes_clicks());
    }

    #[test]
    fn showing_or_hiding_a_sleeping_strip_wakes_it_first() {
        let dir = TempDir::new();
        let mut host = start(&dir);
        host.change(Change::ClickThrough(false));
        host.set_strip_asleep(true);
        assert!(host.toggle_strip(), "woken");
        assert!(host.strip_shown());
        assert!(!host.strip_passes_clicks());
        assert!(!host.toggle_strip(), "hidden by the next press");
        assert!(!host.strip_shown());
    }

    #[test]
    fn a_strip_off_screen_is_shown_even_if_it_was_asleep() {
        let dir = TempDir::new();
        let mut host = start(&dir);
        host.toggle_strip();
        host.set_strip_asleep(true);
        assert!(!host.toggle_strip());
        assert!(host.strip_shown());
    }

    #[test]
    fn saved_quiet_spells_reach_the_windows_from_the_start() {
        let dir = TempDir::new();
        std::fs::write(
            dir.0.join(settings::FILE_NAME),
            r#"{"autoClear":"10","autoHide":"60"}"#,
        )
        .unwrap();
        let settings = start(&dir).snapshot().settings;
        assert_eq!(settings.auto_clear, QuietSpell::Ten);
        assert_eq!(settings.auto_hide, QuietSpell::Sixty);
    }

    #[test]
    fn a_new_quiet_spell_is_saved_and_says_nothing_to_the_helper() {
        let dir = TempDir::new();
        let mut host = start(&dir);
        let before = host.wanted();
        host.change(change(r#"{"kind":"autoClear","value":"5"}"#));
        host.change(change(r#"{"kind":"autoHide","value":"30"}"#));
        assert_eq!(host.wanted(), before);
        assert_eq!(start(&dir).settings().auto_clear, QuietSpell::Five);
        assert_eq!(start(&dir).settings().auto_hide, QuietSpell::Thirty);
    }

    #[test]
    fn a_helper_is_wanted_only_while_captions_run() {
        let dir = TempDir::new();
        let mut host = start(&dir);
        assert_eq!(host.wanted(), Some(SpeechModel::Medium.into()));
        host.change(Change::SpeechModel(SpeechModel::Small));
        assert_eq!(host.wanted(), Some(SpeechModel::Small.into()));
        // Hiding the strip keeps captioning, so scroll-back misses nothing.
        host.toggle_strip();
        assert_eq!(host.wanted(), Some(SpeechModel::Small.into()));
        host.toggle_captions();
        assert_eq!(host.wanted(), None);
    }

    #[test]
    fn snapshots_are_numbered_upwards() {
        let dir = TempDir::new();
        let mut host = start(&dir);
        assert!(host.snapshot().revision < host.snapshot().revision);
    }

    #[test]
    fn what_is_kept_is_written_out_in_the_language_of_the_snapshot() {
        let dir = TempDir::new();
        let mut host = Host::start(dir.0.clone(), taken(&["control+alt+KeyK"]), Vec::new());
        host.change(Change::Shortcut {
            action: Action::ReturnLive,
            accelerator: "control+alt+KeyK".into(),
        });
        host.change(Change::TextSize(200));
        let run = host.captions_mut().begin();
        host.captions_mut().ended(run);
        let before = host.snapshot();
        assert_eq!(before.ui_language, Language::English);
        assert!(before.session.notice.unwrap().starts_with("Text size must"));
        assert!(before.shortcut_errors[&Action::ReturnLive].contains("old one is kept"));
        assert!(
            before
                .captions
                .problem
                .unwrap()
                .contains("stopped unexpectedly")
        );

        // What was said before the switch is in the new language after it.
        host.change(change(r#"{"kind":"appLanguage","value":"zh-Hant"}"#));
        let after = host.snapshot();
        assert!(after.shortcut_errors[&Action::ReturnLive].contains("保留原本"));
        assert!(after.captions.problem.unwrap().contains("意外停止"));
    }

    #[test]
    fn the_app_language_follows_the_setting_and_the_mac() {
        let dir = TempDir::new();
        let mac = vec!["zh-Hant-TW".to_owned()];
        let mut host = Host::start(dir.0.clone(), Fake::default(), mac);
        assert_eq!(host.snapshot().ui_language, Language::TraditionalChinese);
        host.change(change(r#"{"kind":"appLanguage","value":"zh-Hans"}"#));
        assert_eq!(host.snapshot().ui_language, Language::SimplifiedChinese);
        host.change(change(r#"{"kind":"appLanguage","value":"en"}"#));
        assert_eq!(host.snapshot().ui_language, Language::English);
        // Changing it says nothing to the helper.
        assert_eq!(host.wanted(), Some(SpeechModel::Medium.into()));
    }

    fn heard(host: &Host<Fake>) -> Option<SpokenLanguage> {
        host.wanted().map(|wanted| wanted.language)
    }

    #[test]
    fn japanese_chosen_in_developer_mode_lasts_until_the_app_quits() {
        let dir = TempDir::new();
        let mut host = start(&dir);
        host.open_settings(true);
        host.change(change(r#"{"kind":"spokenLanguage","value":"ja"}"#));
        host.close_settings();
        assert_eq!(heard(&host), Some(SpokenLanguage::Japanese));
        assert_eq!(heard(&start(&dir)), Some(SpokenLanguage::English));
    }

    #[test]
    fn saved_japanese_starts_in_english_and_keeps_the_rest() {
        let dir = TempDir::new();
        std::fs::write(
            dir.0.join(settings::FILE_NAME),
            r#"{"linesHeld":5,"nativeLanguage":"ja","spokenLanguage":"ja"}"#,
        )
        .unwrap();
        let mut host = start(&dir);
        assert_eq!(heard(&host), Some(SpokenLanguage::English));
        assert_eq!(host.settings().lines_held, 5);
        assert_eq!(host.settings().native_language, NativeLanguage::Japanese);
        assert_eq!(host.snapshot().session.notice, None);
    }

    #[test]
    fn the_spoken_language_cannot_change_outside_developer_mode() {
        let dir = TempDir::new();
        let mut host = start(&dir);
        host.open_settings(false);
        host.change(change(r#"{"kind":"spokenLanguage","value":"ja"}"#));
        assert_eq!(heard(&host), Some(SpokenLanguage::English));
        host.change(change(r#"{"kind":"nativeLanguage","value":"ja"}"#));
        assert_eq!(host.settings().native_language, NativeLanguage::Japanese);
    }

    #[test]
    fn saved_short_pieces_are_asked_of_the_helper_from_the_start() {
        let dir = TempDir::new();
        std::fs::write(
            dir.0.join(settings::FILE_NAME),
            r#"{"captionStyle":"pieces"}"#,
        )
        .unwrap();
        let host = start(&dir);
        assert_eq!(host.wanted().map(|w| w.style), Some(CaptionStyle::Pieces));
    }

    #[test]
    fn a_change_of_caption_style_is_saved_and_reaches_the_helper() {
        let dir = TempDir::new();
        let mut host = start(&dir);
        assert_eq!(host.wanted().map(|w| w.style), Some(CaptionStyle::Lines));
        host.change(change(r#"{"kind":"captionStyle","value":"pieces"}"#));
        assert_eq!(host.wanted().map(|w| w.style), Some(CaptionStyle::Pieces));
        assert_eq!(start(&dir).settings().caption_style, CaptionStyle::Pieces);
        host.change(change(r#"{"kind":"captionStyle","value":"lines"}"#));
        assert_eq!(host.wanted().map(|w| w.style), Some(CaptionStyle::Lines));
    }

    #[test]
    fn speech_that_is_not_english_is_never_cut_into_pieces() {
        let dir = TempDir::new();
        let mut host = start(&dir);
        host.change(change(r#"{"kind":"captionStyle","value":"pieces"}"#));
        host.open_settings(true);
        host.change(change(r#"{"kind":"spokenLanguage","value":"ja"}"#));
        assert_eq!(host.wanted().map(|w| w.style), Some(CaptionStyle::Lines));
        assert_eq!(host.settings().caption_style, CaptionStyle::Pieces);
    }

    #[test]
    fn a_new_alignment_is_saved_and_says_nothing_to_the_helper() {
        let dir = TempDir::new();
        let mut host = start(&dir);
        let before = host.wanted();
        host.change(change(r#"{"kind":"textAlign","value":"right"}"#));
        assert_eq!(host.wanted(), before);
        assert_eq!(start(&dir).settings().text_align, TextAlign::Right);
    }

    #[test]
    fn a_new_native_language_is_a_new_run_of_the_helper() {
        let dir = TempDir::new();
        let mut host = start(&dir);
        let before = host.wanted();
        host.change(change(r#"{"kind":"nativeLanguage","value":"zh-Hans"}"#));
        assert_ne!(host.wanted(), before);
        assert_eq!(
            host.wanted().map(|wanted| wanted.translate_to),
            Some(NativeLanguage::SimplifiedChinese)
        );
    }
}

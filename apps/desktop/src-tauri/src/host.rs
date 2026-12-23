//! The one owner of settings and session state. Every change goes through here;
//! windows and the tray only ever receive a `Snapshot`.

use crate::captions::{Captions, Status};
use crate::settings::{self, Position, Settings, SpeechModel, Store};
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
    Position(Position),
    Background(u8),
    ClickThrough(bool),
    Shortcut { action: Action, accelerator: String },
    SpeechModel(SpeechModel),
    ShowLag(bool),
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
    pub captions: Status,
    pub shortcut_errors: BTreeMap<Action, String>,
}

pub struct Host<R> {
    store: Store,
    settings: Settings,
    session: Session,
    shortcuts: Registration<R>,
    recording: bool,
    revision: u64,
    captions: Captions,
}

impl<R: Registrar> Host<R> {
    /// Loads the settings and takes the shortcuts.
    pub fn start(dir: PathBuf, registrar: R) -> Self {
        let settings::Loaded {
            settings,
            store,
            notice,
        } = settings::load(&dir);
        let mut shortcuts = Registration::new(registrar);
        shortcuts.resume(&settings.shortcuts);
        let session = Session {
            running: true,
            strip_visible: true,
            developer_open: false,
            notice,
        };
        Host {
            store,
            settings,
            session,
            shortcuts,
            recording: false,
            revision: 0,
            captions: Captions::default(),
        }
    }

    pub fn snapshot(&mut self) -> Snapshot {
        self.revision += 1;
        let mut session = self.session.clone();
        session.notice = session
            .notice
            .or_else(|| self.store.standing_notice().map(str::to_owned));
        Snapshot {
            revision: self.revision,
            platform: std::env::consts::OS,
            settings: self.settings.clone(),
            session,
            captions: self.captions.status().clone(),
            shortcut_errors: self.shortcuts.errors(),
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

    /// The speech model to be captioning with now, if any.
    pub fn wanted_model(&self) -> Option<SpeechModel> {
        self.session.running.then_some(self.settings.speech_model)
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
            Change::Translation(on) => next.translation = on,
            Change::LinesHeld(lines) => next.lines_held = lines,
            Change::TextSize(size) => next.text_size = size,
            Change::Position(position) => next.position = position,
            Change::Background(percent) => next.background = percent,
            Change::ClickThrough(on) => next.click_through = on,
            Change::SpeechModel(model) => next.speech_model = model,
            Change::ShowLag(on) => next.show_lag = on,
            Change::Shortcut {
                action,
                accelerator,
            } => return self.rebind(action, &accelerator),
        }
        let kept = next.validate().and_then(|()| self.store.save(&next));
        match kept {
            Ok(()) => {
                self.settings = next;
                self.session.notice = None;
            }
            Err(problem) => self.session.notice = Some(problem),
        }
    }

    fn rebind(&mut self, action: Action, accelerator: &str) {
        let Host {
            store,
            settings,
            session,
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
            session.notice = None;
            Ok(())
        });
    }

    pub fn toggle_captions(&mut self) {
        self.session.running = !self.session.running;
    }

    pub fn toggle_strip(&mut self) {
        self.session.strip_visible = !self.session.strip_visible;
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

    fn change(json: &str) -> Change {
        serde_json::from_str(json).unwrap()
    }

    #[test]
    fn a_change_is_saved_and_survives_a_restart() {
        let dir = TempDir::new();
        let mut host = Host::start(dir.0.clone(), Fake::default());
        host.change(change(r#"{"kind":"linesHeld","value":5}"#));
        host.change(change(r#"{"kind":"shortcut","value":{"action":"scrollBack","accelerator":"control+alt+KeyK"}}"#));
        let again = Host::start(dir.0.clone(), Fake::default());
        assert_eq!(again.settings().lines_held, 5);
        assert_eq!(again.settings().shortcuts.scroll_back, "control+alt+KeyK");
    }

    #[test]
    fn a_bad_value_is_refused_with_a_reason() {
        let dir = TempDir::new();
        let mut host = Host::start(dir.0.clone(), Fake::default());
        host.change(Change::TextSize(200));
        let snapshot = host.snapshot();
        assert_eq!(snapshot.settings.text_size, Settings::default().text_size);
        assert!(snapshot.session.notice.unwrap().contains("Text size"));
    }

    #[test]
    fn a_taken_shortcut_is_reported_and_not_saved() {
        let dir = TempDir::new();
        let mut host = Host::start(dir.0.clone(), taken(&["control+alt+KeyK"]));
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
        let mut host = Host::start(dir.0.clone(), Fake::default());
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
        let mut host = Host::start(dir.0.clone(), Fake::default());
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
        let mut host = Host::start(dir.0.clone(), Fake::default());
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
        let mut host = Host::start(dir.0.clone(), Fake::default());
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
        let mut host = Host::start(dir.0.clone(), Fake::default());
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
    fn a_helper_is_wanted_only_while_captions_run() {
        let dir = TempDir::new();
        let mut host = Host::start(dir.0.clone(), Fake::default());
        assert_eq!(host.wanted_model(), Some(SpeechModel::Medium));
        host.change(Change::SpeechModel(SpeechModel::Small));
        assert_eq!(host.wanted_model(), Some(SpeechModel::Small));
        // Hiding the strip keeps captioning, so scroll-back misses nothing.
        host.toggle_strip();
        assert_eq!(host.wanted_model(), Some(SpeechModel::Small));
        host.toggle_captions();
        assert_eq!(host.wanted_model(), None);
    }

    #[test]
    fn snapshots_are_numbered_upwards() {
        let dir = TempDir::new();
        let mut host = Host::start(dir.0.clone(), Fake::default());
        assert!(host.snapshot().revision < host.snapshot().revision);
    }
}

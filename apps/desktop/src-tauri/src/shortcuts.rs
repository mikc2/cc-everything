//! The four global shortcuts: their defaults, their rules and keeping the system
//! registration in step with them.

use crate::i18n::{Key, Text};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use tauri_plugin_global_shortcut::{Code, Modifiers, Shortcut};

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Action {
    ToggleCaptions,
    ToggleStrip,
    ScrollBack,
    ReturnLive,
}

impl Action {
    pub const ALL: [Action; 4] = [
        Action::ToggleCaptions,
        Action::ToggleStrip,
        Action::ScrollBack,
        Action::ReturnLive,
    ];

    pub fn label(self) -> Key {
        match self {
            Action::ToggleCaptions => Key::ActionToggleCaptions,
            Action::ToggleStrip => Key::ActionToggleStrip,
            Action::ScrollBack => Key::ActionScrollBack,
            Action::ReturnLive => Key::ActionReturnLive,
        }
    }
}

/// Accelerators in the form `Shortcut` prints, such as `alt+super+KeyC`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct Shortcuts {
    pub toggle_captions: String,
    pub toggle_strip: String,
    pub scroll_back: String,
    pub return_live: String,
}

impl Default for Shortcuts {
    /// Option-Command on macOS, Control-Alt elsewhere.
    fn default() -> Self {
        let held = if cfg!(target_os = "macos") {
            "alt+super"
        } else {
            "control+alt"
        };
        Shortcuts {
            toggle_captions: format!("{held}+KeyC"),
            toggle_strip: format!("{held}+KeyH"),
            scroll_back: format!("{held}+ArrowUp"),
            return_live: format!("{held}+ArrowDown"),
        }
    }
}

impl Shortcuts {
    pub fn get(&self, action: Action) -> &str {
        match action {
            Action::ToggleCaptions => &self.toggle_captions,
            Action::ToggleStrip => &self.toggle_strip,
            Action::ScrollBack => &self.scroll_back,
            Action::ReturnLive => &self.return_live,
        }
    }

    pub fn set(&mut self, action: Action, accelerator: String) {
        *match action {
            Action::ToggleCaptions => &mut self.toggle_captions,
            Action::ToggleStrip => &mut self.toggle_strip,
            Action::ScrollBack => &mut self.scroll_back,
            Action::ReturnLive => &mut self.return_live,
        } = accelerator;
    }

    /// Every accelerator rewritten in the one spelling, so equal keys compare equal.
    pub fn canonical(mut self) -> Result<Self, Text> {
        for action in Action::ALL {
            let accelerator = canonical(self.get(action))?;
            self.set(action, accelerator);
        }
        Ok(self)
    }

    /// Expects canonical spellings.
    pub fn validate(&self) -> Result<(), Text> {
        for (i, action) in Action::ALL.into_iter().enumerate() {
            if let Some(other) = Action::ALL[..i]
                .iter()
                .find(|other| self.get(**other) == self.get(action))
            {
                return Err(Text::from(Key::ShortcutUsed).with("other", other.label()));
            }
        }
        Ok(())
    }
}

/// The keys a shortcut may end in. A list of what is safe, not of what is not:
/// media keys make macOS ask for Accessibility access, and the menu cannot
/// show the volume, Num Lock or Caps Lock keys.
fn allowed(key: Code) -> bool {
    use Code::*;
    matches!(
        key,
        KeyA | KeyB
            | KeyC
            | KeyD
            | KeyE
            | KeyF
            | KeyG
            | KeyH
            | KeyI
            | KeyJ
            | KeyK
            | KeyL
            | KeyM
            | KeyN
            | KeyO
            | KeyP
            | KeyQ
            | KeyR
            | KeyS
            | KeyT
            | KeyU
            | KeyV
            | KeyW
            | KeyX
            | KeyY
            | KeyZ
            | Digit0
            | Digit1
            | Digit2
            | Digit3
            | Digit4
            | Digit5
            | Digit6
            | Digit7
            | Digit8
            | Digit9
            | Numpad0
            | Numpad1
            | Numpad2
            | Numpad3
            | Numpad4
            | Numpad5
            | Numpad6
            | Numpad7
            | Numpad8
            | Numpad9
            | NumpadAdd
            | NumpadSubtract
            | NumpadMultiply
            | NumpadDivide
            | NumpadDecimal
            | NumpadEqual
            | NumpadEnter
            | F1
            | F2
            | F3
            | F4
            | F5
            | F6
            | F7
            | F8
            | F9
            | F10
            | F11
            | F12
            | F13
            | F14
            | F15
            | F16
            | F17
            | F18
            | F19
            | F20
            | ArrowUp
            | ArrowDown
            | ArrowLeft
            | ArrowRight
            | Home
            | End
            | PageUp
            | PageDown
            | Insert
            | Delete
            | Backspace
            | Enter
            | Tab
            | Space
            | Escape
            | PrintScreen
            | Backquote
            | Backslash
            | BracketLeft
            | BracketRight
            | Comma
            | Equal
            | Minus
            | Period
            | Quote
            | Semicolon
            | Slash
    )
}

/// A global shortcut takes its keys from every app. With one modifier that
/// would swallow everyday keys such as Command-C or Control-C, so it takes two
/// of Command, Option and Control. Shift doesn't count.
pub fn canonical(accelerator: &str) -> Result<String, Text> {
    let shortcut: Shortcut = accelerator
        .parse()
        .map_err(|_| Text::from(Key::ShortcutInvalid).with("keys", Text::raw(accelerator)))?;
    let held = [Modifiers::CONTROL, Modifiers::ALT, Modifiers::SUPER]
        .into_iter()
        .filter(|modifier| shortcut.mods.contains(*modifier))
        .count();
    if held < 2 {
        return Err(Key::ShortcutTooFewModifiers.into());
    }
    if !allowed(shortcut.key) {
        return Err(Key::ShortcutKeyNotAllowed.into());
    }
    Ok(shortcut.into_string())
}

/// The system's shortcut registration. The app uses the Tauri plugin; tests use a fake.
pub trait Registrar {
    fn register(&mut self, accelerator: &str) -> Result<(), String>;
    fn unregister(&mut self, accelerator: &str);
}

/// Which shortcuts are held with the system now, and what went wrong with the rest.
pub struct Registration<R> {
    registrar: R,
    held: BTreeMap<Action, String>,
    /// Shortcuts the system wouldn't register. True until they are held.
    failed: BTreeMap<Action, Text>,
    /// Why the last recording was turned down. Only news for a while.
    refused: BTreeMap<Action, Text>,
}

impl<R: Registrar> Registration<R> {
    pub fn new(registrar: R) -> Self {
        Registration {
            registrar,
            held: BTreeMap::new(),
            failed: BTreeMap::new(),
            refused: BTreeMap::new(),
        }
    }

    /// What to say about each shortcut; a fresh refusal outranks a standing failure.
    pub fn errors(&self) -> BTreeMap<Action, Text> {
        let mut errors = self.failed.clone();
        errors.extend(self.refused.clone());
        errors
    }

    /// Called when the refusals no longer answer anything on screen.
    pub fn clear_refusals(&mut self) {
        self.refused.clear();
    }

    /// Registers whatever isn't held yet.
    pub fn resume(&mut self, shortcuts: &Shortcuts) {
        for action in Action::ALL {
            if self.held.contains_key(&action) {
                continue;
            }
            let accelerator = shortcuts.get(action);
            match self.registrar.register(accelerator) {
                Ok(()) => {
                    self.held.insert(action, accelerator.to_owned());
                    self.failed.remove(&action);
                }
                Err(e) => {
                    self.failed.insert(
                        action,
                        Text::from(Key::ShortcutRegisterFailed).with("error", Text::raw(e)),
                    );
                }
            }
        }
    }

    /// Lets go of every shortcut, so the Settings window can record one of them.
    pub fn suspend(&mut self) {
        for accelerator in std::mem::take(&mut self.held).into_values() {
            self.registrar.unregister(&accelerator);
        }
    }

    /// Moves `action` to a new accelerator. The new one is registered and then
    /// committed by `save` before the old one is released, so a failure at
    /// either step leaves the old shortcut working.
    pub fn rebind(
        &mut self,
        shortcuts: &Shortcuts,
        action: Action,
        accelerator: &str,
        save: impl FnOnce(Shortcuts) -> Result<(), Text>,
    ) {
        // A new attempt supersedes every earlier refusal.
        self.clear_refusals();
        self.resume(shortcuts);
        match self.try_rebind(shortcuts, action, accelerator, save) {
            // `resume` may just have failed on the accelerator now replaced.
            Ok(()) => self.failed.remove(&action),
            Err(problem) => self.refused.insert(action, problem),
        };
    }

    fn try_rebind(
        &mut self,
        shortcuts: &Shortcuts,
        action: Action,
        accelerator: &str,
        save: impl FnOnce(Shortcuts) -> Result<(), Text>,
    ) -> Result<(), Text> {
        let new = canonical(accelerator)?;
        let mut next = shortcuts.clone();
        next.set(action, new.clone());
        next.validate()?;

        if self.held.get(&action) == Some(&new) {
            return save(next);
        }
        self.registrar
            .register(&new)
            .map_err(|e| Text::from(Key::ShortcutRebindFailed).with("error", Text::raw(e)))?;
        if let Err(problem) = save(next) {
            self.registrar.unregister(&new);
            return Err(problem);
        }
        if let Some(old) = self.held.insert(action, new) {
            self.registrar.unregister(&old);
        }
        Ok(())
    }

    pub fn action_for(&self, shortcut: &Shortcut) -> Option<Action> {
        let pressed = shortcut.into_string();
        self.held
            .iter()
            .find(|(_, held)| **held == pressed)
            .map(|(action, _)| *action)
    }

    #[cfg(test)]
    pub fn registrar(&self) -> &R {
        &self.registrar
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;
    use crate::i18n::Language;
    use std::collections::BTreeSet;

    fn said(registration: &Registration<Fake>, action: Action) -> String {
        registration.errors()[&action].render(Language::English)
    }

    #[derive(Default)]
    pub struct Fake {
        pub held: BTreeSet<String>,
        pub taken: BTreeSet<String>,
    }

    impl Registrar for Fake {
        fn register(&mut self, accelerator: &str) -> Result<(), String> {
            if self.taken.contains(accelerator) || !self.held.insert(accelerator.to_owned()) {
                return Err("already taken".into());
            }
            Ok(())
        }

        fn unregister(&mut self, accelerator: &str) {
            self.held.remove(accelerator);
        }
    }

    pub fn taken(accelerators: &[&str]) -> Fake {
        Fake {
            taken: accelerators.iter().map(|a| (*a).to_owned()).collect(),
            ..Fake::default()
        }
    }

    #[test]
    fn defaults_are_valid_and_canonical() {
        let defaults = Shortcuts::default();
        assert_eq!(defaults.clone().canonical().unwrap(), defaults);
        assert_eq!(defaults.validate(), Ok(()));
    }

    #[test]
    fn a_taken_shortcut_at_launch_leaves_the_others_working() {
        let shortcuts = Shortcuts::default();
        let mut registration = Registration::new(taken(&[&shortcuts.toggle_strip]));
        registration.resume(&shortcuts);
        assert_eq!(
            registration.errors().keys().copied().collect::<Vec<_>>(),
            [Action::ToggleStrip]
        );
        assert_eq!(registration.registrar().held.len(), 3);
    }

    #[test]
    fn rebinding_a_shortcut_that_failed_at_launch_clears_its_error() {
        let shortcuts = Shortcuts::default();
        let mut registration = Registration::new(taken(&[&shortcuts.toggle_strip]));
        registration.resume(&shortcuts);
        registration.rebind(&shortcuts, Action::ToggleStrip, "control+alt+KeyK", |_| {
            Ok(())
        });
        assert!(registration.errors().is_empty());
        assert!(registration.registrar().held.contains("control+alt+KeyK"));
    }

    #[test]
    fn rebinding_to_a_taken_shortcut_keeps_the_old_one() {
        let shortcuts = Shortcuts::default();
        let mut registration = Registration::new(taken(&["control+alt+KeyK"]));
        registration.resume(&shortcuts);
        registration.rebind(&shortcuts, Action::ScrollBack, "control+alt+KeyK", |_| {
            panic!("must not save")
        });
        assert!(said(&registration, Action::ScrollBack).contains("old one is kept"));
        assert!(
            registration
                .registrar()
                .held
                .contains(&shortcuts.scroll_back)
        );
    }

    #[test]
    fn rebinding_swaps_the_registration() {
        let shortcuts = Shortcuts::default();
        let mut registration = Registration::new(Fake::default());
        registration.resume(&shortcuts);
        registration.suspend();
        assert!(registration.registrar().held.is_empty());

        let mut saved = None;
        registration.rebind(&shortcuts, Action::ScrollBack, "Ctrl+Alt+K", |next| {
            saved = Some(next.scroll_back);
            Ok(())
        });
        assert_eq!(saved.as_deref(), Some("control+alt+KeyK"));
        let held = &registration.registrar().held;
        assert!(held.contains("control+alt+KeyK") && !held.contains(&shortcuts.scroll_back));
        assert_eq!(
            registration.action_for(&"control+alt+KeyK".parse().unwrap()),
            Some(Action::ScrollBack)
        );
    }

    #[test]
    fn a_failed_save_keeps_the_old_shortcut() {
        let shortcuts = Shortcuts::default();
        let mut registration = Registration::new(Fake::default());
        registration.resume(&shortcuts);
        registration.rebind(&shortcuts, Action::ScrollBack, "control+alt+KeyK", |_| {
            Err(Text::raw("disk full"))
        });
        assert_eq!(said(&registration, Action::ScrollBack), "disk full");
        assert!(!registration.registrar().held.contains("control+alt+KeyK"));
        assert!(
            registration
                .registrar()
                .held
                .contains(&shortcuts.scroll_back)
        );
    }

    /// Parsing only. Registering one of these for real would prompt for permission.
    #[test]
    fn keys_that_need_permission_or_break_the_menu_are_refused() {
        for key in [
            "MediaPlayPause",
            "MediaTrackNext",
            "MediaTrackPrevious",
            "AudioVolumeUp",
            "AudioVolumeDown",
            "AudioVolumeMute",
            "NumLock",
            "CapsLock",
        ] {
            assert!(canonical(&format!("control+alt+{key}")).is_err(), "{key}");
        }
        for key in ["KeyK", "Digit1", "F5", "ArrowLeft", "Space"] {
            assert!(canonical(&format!("control+alt+{key}")).is_ok(), "{key}");
        }
    }

    #[test]
    fn one_modifier_is_not_enough_to_take_a_key_from_other_apps() {
        for everyday in [
            "super+KeyC",
            "super+KeyV",
            "super+KeyQ",
            "control+KeyC",
            "alt+KeyK",
            "shift+super+KeyZ",
        ] {
            assert!(canonical(everyday).is_err(), "{everyday}");
        }
        for chosen in [
            "alt+super+KeyK",
            "control+alt+KeyK",
            "control+super+KeyK",
            "control+shift+super+KeyK",
        ] {
            assert!(canonical(chosen).is_ok(), "{chosen}");
        }
    }

    #[test]
    fn a_launch_failure_outlasts_a_refusal() {
        let shortcuts = Shortcuts::default();
        let mut registration = Registration::new(taken(&[&shortcuts.toggle_strip]));
        registration.resume(&shortcuts);
        registration.rebind(&shortcuts, Action::ToggleStrip, "KeyK", |_| Ok(()));
        assert!(said(&registration, Action::ToggleStrip).contains("at least two"));
        registration.clear_refusals();
        assert!(said(&registration, Action::ToggleStrip).contains("Couldn't register"));
    }

    #[test]
    fn duplicates_and_bare_keys_are_refused() {
        let shortcuts = Shortcuts::default();
        let mut registration = Registration::new(Fake::default());
        registration.resume(&shortcuts);
        for bad in [
            shortcuts.toggle_strip.as_str(),
            "KeyK",
            "shift+KeyK",
            "nonsense",
        ] {
            registration.rebind(&shortcuts, Action::ScrollBack, bad, |_| {
                panic!("must not save {bad}")
            });
            assert!(
                registration.errors().contains_key(&Action::ScrollBack),
                "{bad}"
            );
        }
        assert_eq!(registration.registrar().held.len(), 4);
    }
}

//! The menu bar icon and its menu. They are redrawn only when something they
//! show changes, so an open menu isn't swapped out from under the user.

use crate::captions::{Phase, TranslatorState};
use crate::host::Snapshot;
use crate::i18n::{Key, Language, t};
use crate::settings::NativeLanguage;
use crate::shortcuts::Shortcuts;
use std::sync::{Mutex, PoisonError};
use tauri::image::Image;
use tauri::menu::{CheckMenuItem, Menu, MenuItem, PredefinedMenuItem};
use tauri::tray::TrayIconBuilder;
use tauri::{AppHandle, Manager, Runtime};

const ID: &str = "main";
pub const TOGGLE_CAPTIONS: &str = "toggle-captions";
pub const TOGGLE_STRIP: &str = "toggle-strip";
pub const SCROLL_BACK: &str = "scroll-back";
pub const TRANSLATION: &str = "translation";
pub const SETTINGS: &str = "settings";
pub const AUDIO_PERMISSION: &str = "audio-permission";
pub const LANGUAGE_PACK: &str = "language-pack";
pub const QUIT: &str = "quit";

/// Everything the icon and menu show.
#[derive(Clone, PartialEq)]
struct Contents {
    running: bool,
    strip_visible: bool,
    translation: bool,
    keys: Shortcuts,
    phase: Phase,
    silent: bool,
    pack_missing: bool,
    /// The reader's language is the one heard, so there is nothing to translate.
    english: bool,
    language: Language,
}

impl Contents {
    fn of(snapshot: &Snapshot) -> Self {
        Contents {
            running: snapshot.session.running,
            strip_visible: snapshot.session.strip_visible,
            translation: snapshot.settings.translation,
            keys: snapshot.settings.shortcuts.clone(),
            phase: snapshot.captions.phase,
            silent: snapshot.captions.silent,
            pack_missing: snapshot.settings.translation
                && snapshot.settings.native_language != NativeLanguage::English
                && snapshot.captions.translator == Some(TranslatorState::LanguagePackMissing),
            english: snapshot.settings.native_language == NativeLanguage::English,
            language: snapshot.ui_language,
        }
    }
}

/// What is drawn now; `None` forces the next update to redraw.
struct Drawn(Mutex<Option<Contents>>);

/// Draws the icon and menu, creating them if they aren't there: without them
/// there is no way to Settings or Quit, so each later update tries again.
pub fn update<R: Runtime>(app: &AppHandle<R>, snapshot: &Snapshot) -> tauri::Result<()> {
    if app.try_state::<Drawn>().is_none() {
        app.manage(Drawn(Mutex::new(None)));
    }
    let contents = Contents::of(snapshot);
    let state = app.state::<Drawn>();
    let mut drawn = state.0.lock().unwrap_or_else(PoisonError::into_inner);
    match app.tray_by_id(ID) {
        Some(_) if drawn.as_ref() == Some(&contents) => return Ok(()),
        Some(tray) => {
            tray.set_icon(Some(icon(contents.running)))?;
            tray.set_icon_as_template(true)?;
            tray.set_menu(Some(menu(app, &contents)?))?;
        }
        None => {
            TrayIconBuilder::with_id(ID)
                .icon(icon(contents.running))
                .icon_as_template(true)
                .tooltip("CC Everything")
                .menu(&menu(app, &contents)?)
                .show_menu_on_left_click(true)
                .build(app)?;
        }
    }
    *drawn = Some(contents);
    Ok(())
}

/// Clicking a check item flips its tick by itself, so what is drawn is no
/// longer known, even if the setting then fails to change.
pub fn forget<R: Runtime>(app: &AppHandle<R>) {
    if let Some(state) = app.try_state::<Drawn>() {
        *state.0.lock().unwrap_or_else(PoisonError::into_inner) = None;
    }
}

/// The menu only shows the shortcuts; they work without it. So if it can't be
/// built with them, build it without rather than have no menu.
fn or_without_shortcuts<T>(build: impl Fn(bool) -> tauri::Result<T>) -> tauri::Result<T> {
    build(true).or_else(|e| {
        eprintln!("[tray] the menu can't show the shortcuts: {e}");
        build(false)
    })
}

fn menu<R: Runtime>(app: &AppHandle<R>, contents: &Contents) -> tauri::Result<Menu<R>> {
    or_without_shortcuts(|shortcuts| build_menu(app, contents, shortcuts))
}

fn build_menu<R: Runtime>(
    app: &AppHandle<R>,
    contents: &Contents,
    shortcuts: bool,
) -> tauri::Result<Menu<R>> {
    let keys = &contents.keys;
    let item = |id: &str, text: &str, enabled: bool, accelerator: Option<&str>| {
        MenuItem::with_id(app, id, text, enabled, accelerator.filter(|_| shortcuts))
    };
    let shown = contents.running && contents.strip_visible;
    let text = |key| t(contents.language, key);
    let status = text(match contents.phase {
        Phase::Off | Phase::Ended => Key::StatusStopped,
        Phase::Loading | Phase::Downloading => Key::StatusStarting,
        Phase::Listening if contents.silent => Key::StatusHearingNothing,
        Phase::Listening => Key::StatusCaptioning,
        Phase::Failed => Key::StatusFailed,
    });
    let run = text(if contents.running {
        Key::MenuStop
    } else {
        Key::MenuStart
    });
    let show = text(if contents.strip_visible {
        Key::MenuHideStrip
    } else {
        Key::MenuShowStrip
    });
    let menu = Menu::with_items(
        app,
        &[
            &item("status", &status, false, None)?,
            &item(TOGGLE_CAPTIONS, &run, true, Some(&keys.toggle_captions))?,
            &item(TOGGLE_STRIP, &show, true, Some(&keys.toggle_strip))?,
            &item(
                SCROLL_BACK,
                &text(Key::ActionScrollBack),
                shown,
                Some(&keys.scroll_back),
            )?,
            &PredefinedMenuItem::separator(app)?,
            &CheckMenuItem::with_id(
                app,
                TRANSLATION,
                text(Key::MenuTranslation),
                !contents.english,
                contents.translation,
                None::<&str>,
            )?,
            &PredefinedMenuItem::separator(app)?,
            &item(
                SETTINGS,
                &text(Key::MenuSettings),
                true,
                Some("CmdOrCtrl+,"),
            )?,
            &item(QUIT, &text(Key::MenuQuit), true, Some("CmdOrCtrl+Q"))?,
        ],
    )?;
    // Offered only when they would help, right under the status line.
    let mut after_status = 1;
    for (wanted, id, key) in [
        (contents.silent, AUDIO_PERMISSION, Key::MenuAudioPermission),
        (contents.pack_missing, LANGUAGE_PACK, Key::MenuLanguagePack),
    ] {
        if wanted {
            menu.insert(&item(id, &text(key), true, None)?, after_status)?;
            after_status += 1;
        }
    }
    Ok(menu)
}

/// "CC" cut out of a rounded block. A template image: macOS uses only the alpha
/// and tints it for the menu bar. Fainter while captions are stopped.
fn icon(running: bool) -> Image<'static> {
    const WIDTH: u32 = 44;
    const HEIGHT: u32 = 36;
    let solid = if running { 255 } else { 110 };
    let mut rgba = Vec::with_capacity((WIDTH * HEIGHT * 4) as usize);
    for y in 0..HEIGHT {
        for x in 0..WIDTH {
            let (px, py) = (f64::from(x) + 0.5, f64::from(y) + 0.5);
            // Distance from the block's rounded outline: 8px corners, 3px inset.
            let dx = (px - 22.0).abs() - (22.0 - 8.0);
            let dy = (py - 18.0).abs() - (15.0 - 8.0);
            let inside = dx.max(0.0).hypot(dy.max(0.0)) <= 8.0;
            let letter = [13.5, 30.0].into_iter().any(|centre| {
                let radius = (px - centre).hypot(py - 18.0);
                let opening = px > centre && (py - 18.0).abs() < (px - centre) * 0.9;
                (4.5..=8.0).contains(&radius) && !opening
            });
            rgba.extend([0, 0, 0, if inside && !letter { solid } else { 0 }]);
        }
    }
    Image::new_owned(rgba, WIDTH, HEIGHT)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_menu_that_fails_with_shortcuts_is_built_without() {
        let built = or_without_shortcuts(|shortcuts| {
            if shortcuts {
                return Err(tauri::Error::WindowNotFound);
            }
            Ok("plain")
        });
        assert_eq!(built.unwrap(), "plain");
        assert!(or_without_shortcuts(Ok).unwrap(), "tried with them first");
    }
}

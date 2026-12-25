//! The desktop host: connects the settings and session owner (`host`) to the
//! strip window, the Settings window, the tray and the global shortcuts.

mod captions;
mod helper;
mod host;
mod i18n;
#[cfg(all(test, target_os = "macos"))]
mod real_helper;
mod settings;
mod shortcuts;
mod tray;

use captions::{Line, Update};
use cc_overlay_shell::Edge;
use helper::{Output, Supervisor};
use host::{Change, Host, Snapshot};
use i18n::{Key, Language, t};
use serde::Deserialize;
use settings::Position;
use shortcuts::{Action, Registrar};
use std::fmt::Display;
use std::path::PathBuf;
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
#[cfg(target_os = "macos")]
use tauri::Wry;
#[cfg(target_os = "macos")]
use tauri::menu::{Menu, PredefinedMenuItem, Submenu};
use tauri::{AppHandle, Emitter, Manager, RunEvent, State, WebviewWindow, WindowEvent};
use tauri_plugin_global_shortcut::{GlobalShortcutExt, ShortcutState};

const STRIP: &str = "strip";
const SETTINGS: &str = "settings";
/// Event names; `apps/desktop/src/host/client.ts` listens for them.
const SNAPSHOT_EVENT: &str = "host:snapshot";
const STRIP_COMMAND_EVENT: &str = "host:strip-command";
const CAPTION_EVENT: &str = "host:caption";
/// Tauri puts it beside the app's own program. See `tauri.macos.conf.json`.
const HELPER: &str = "cc-helper";

struct PluginRegistrar(AppHandle);

impl Registrar for PluginRegistrar {
    fn register(&mut self, accelerator: &str) -> Result<(), String> {
        self.0
            .global_shortcut()
            .register(accelerator)
            .map_err(|e| e.to_string())
    }

    fn unregister(&mut self, accelerator: &str) {
        if let Err(e) = self.0.global_shortcut().unregister(accelerator) {
            eprintln!("[shortcuts] couldn't release {accelerator}: {e}");
        }
    }
}

/// Every command and event runs on the main thread, so these locks are never
/// contended. They are released before any window call. Where both are held,
/// `host` is taken first.
struct App {
    host: Mutex<Host<PluginRegistrar>>,
    helper: Mutex<Supervisor>,
    /// The strip's content height, as the strip last reported it.
    strip_height: Mutex<f64>,
    /// The language of the window titles and the app menu, once written.
    named: Mutex<Option<Language>>,
}

fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

/// Runs one change and tells everything that shows state about it.
fn update(app: &AppHandle, change: impl FnOnce(&mut Host<PluginRegistrar>)) {
    let state = app.state::<App>();
    let (snapshot, shown, passes_clicks) = {
        let mut host = lock(&state.host);
        change(&mut host);
        let wanted = host.wanted();
        lock(&state.helper).want(wanted, host.captions_mut());
        let passes_clicks = host.strip_passes_clicks();
        (host.snapshot(), host.strip_shown(), passes_clicks)
    };
    publish(app, &snapshot, shown, passes_clicks);
}

/// One surface to bring up to date, named for the log.
type Step<'a, E> = (&'a str, &'a dyn Fn() -> Result<(), E>);

/// Runs every step and logs the ones that fail, so that one surface failing
/// doesn't leave the others showing old state.
fn run_each<E: Display>(steps: &[Step<'_, E>]) {
    for (what, step) in steps {
        if let Err(e) = step() {
            eprintln!("[host] couldn't update the {what}: {e}");
        }
    }
}

fn publish(app: &AppHandle, snapshot: &Snapshot, strip_shown: bool, passes_clicks: bool) {
    run_each(&[
        ("windows' state", &|| app.emit(SNAPSHOT_EVENT, snapshot)),
        ("menu bar", &|| tray::update(app, snapshot)),
        ("window titles and app menu", &|| {
            rename(app, snapshot.ui_language)
        }),
    ]);
    let Some(strip) = app.get_webview_window(STRIP) else {
        return;
    };
    run_each(&[
        ("strip's clicks", &|| {
            strip.set_ignore_cursor_events(passes_clicks)
        }),
        ("strip's place", &|| {
            place_strip(app, &strip, snapshot.settings.position)
        }),
        ("strip's visibility", &|| {
            // Only on a change: showing a window also re-orders it.
            if strip.is_visible()? == strip_shown {
                Ok(())
            } else if strip_shown {
                strip.show()
            } else {
                strip.hide()
            }
        }),
    ]);
}

/// Writes the names that aren't drawn from each snapshot, when the language
/// changes. The app menu is never seen, as the app has no menu bar; on macOS it
/// is there for its keys.
fn rename(app: &AppHandle, language: Language) -> tauri::Result<()> {
    let state = app.state::<App>();
    if *lock(&state.named) == Some(language) {
        return Ok(());
    }
    for (label, key) in [(STRIP, Key::WindowStrip), (SETTINGS, Key::WindowSettings)] {
        if let Some(window) = app.get_webview_window(label) {
            window.set_title(&t(language, key))?;
        }
    }
    #[cfg(target_os = "macos")]
    app.set_menu(app_menu(app, language)?)?;
    *lock(&state.named) = Some(language);
    Ok(())
}

fn place_strip(app: &AppHandle, strip: &WebviewWindow, position: Position) -> tauri::Result<()> {
    let edge = match position {
        Position::Top => Edge::Top,
        Position::Bottom => Edge::Bottom,
    };
    cc_overlay_shell::place_strip(strip, edge, *lock(&app.state::<App>().strip_height))
}

/// Scroll-back and sleep live in the strip window; tell it, if it's on screen.
fn command_strip(app: &AppHandle, command: &str) {
    if lock(&app.state::<App>().host).strip_shown()
        && let Err(e) = app.emit_to(STRIP, STRIP_COMMAND_EVENT, command)
    {
        eprintln!("[host] couldn't reach the strip: {e}");
    }
}

/// What a helper said, or that it has gone. Runs on the main thread.
fn on_helper(app: &AppHandle, run: u64, output: Output) {
    let state = app.state::<App>();
    let Update { lines, status } = {
        let mut host = lock(&state.host);
        match output {
            Output::Message(message) => host.captions_mut().receive(run, message),
            Output::Ended => {
                lock(&state.helper).ended(run);
                host.captions_mut().ended(run)
            }
        }
    };
    // Lines have their own event: a full update would re-place the window for every word.
    for line in &lines {
        if let Err(e) = app.emit_to(STRIP, CAPTION_EVENT, line) {
            eprintln!("[host] couldn't reach the strip: {e}");
        }
    }
    if status {
        update(app, |_| {});
    }
}

/// The only command that captures the system's sound. Tests never build it.
fn live_helper(program: PathBuf) -> impl Fn(helper::Wanted) -> helper::Command {
    move |wanted| helper::Command {
        program: program.clone(),
        args: [
            "--system-audio",
            "--model",
            wanted.model.name(),
            "--language",
            wanted.language.code(),
            "--translate-to",
            wanted.translate_to.code(),
            "--cut",
            wanted.style.code(),
        ]
        .map(str::to_owned)
        .to_vec(),
    }
}

/// The System Settings panes the app can send the user to.
#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "camelCase")]
enum Pane {
    AudioPermission,
    LanguagePack,
}

impl Pane {
    fn url(self) -> &'static str {
        match self {
            Pane::AudioPermission => {
                "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AudioCapture"
            }
            Pane::LanguagePack => {
                "x-apple.systempreferences:com.apple.Localization-Settings.extension"
            }
        }
    }
}

fn open_pane(pane: Pane) {
    if !cfg!(target_os = "macos") {
        return;
    }
    let opened = std::process::Command::new("/usr/bin/open")
        .arg(pane.url())
        .spawn();
    match opened {
        // Waited for on a thread, so it doesn't linger as a zombie.
        Ok(mut child) => {
            std::thread::spawn(move || child.wait());
        }
        Err(e) => eprintln!("[host] couldn't open System Settings: {e}"),
    }
}

fn run_action(app: &AppHandle, action: Action) {
    match action {
        Action::ToggleCaptions => update(app, Host::toggle_captions),
        Action::ToggleStrip => {
            let mut woken = false;
            update(app, |host| woken = host.toggle_strip());
            if woken {
                command_strip(app, "wake");
            }
        }
        Action::ScrollBack => command_strip(app, "scrollBack"),
        Action::ReturnLive => command_strip(app, "returnToLive"),
    }
}

fn open_settings(app: &AppHandle, developer: bool) {
    update(app, |host| host.open_settings(developer));
    if let Some(window) = app.get_webview_window(SETTINGS)
        && let Err(e) = cc_overlay_shell::bring_to_front(&window)
    {
        eprintln!("[host] couldn't open Settings: {e}");
    }
}

fn run_menu_item(app: &AppHandle, id: &str) {
    match id {
        tray::TOGGLE_CAPTIONS => run_action(app, Action::ToggleCaptions),
        tray::TOGGLE_STRIP => run_action(app, Action::ToggleStrip),
        tray::SCROLL_BACK => run_action(app, Action::ScrollBack),
        tray::TRANSLATION => {
            tray::forget(app);
            update(app, |host| {
                let on = !host.settings().translation;
                host.change(Change::Translation(on));
            });
        }
        tray::SETTINGS => open_settings(app, cc_overlay_shell::option_key_held()),
        tray::AUDIO_PERMISSION => open_pane(Pane::AudioPermission),
        tray::LANGUAGE_PACK => open_pane(Pane::LanguagePack),
        tray::QUIT => app.exit(0),
        _ => {}
    }
}

#[tauri::command]
fn get_snapshot(state: State<'_, App>) -> Snapshot {
    lock(&state.host).snapshot()
}

/// The lines said before the strip was listening.
#[tauri::command]
fn get_captions(state: State<'_, App>) -> Vec<Line> {
    lock(&state.host).captions().lines()
}

#[tauri::command]
fn open_system_settings(pane: Pane) {
    open_pane(pane);
}

#[tauri::command]
fn change_setting(app: AppHandle, change: Change) {
    update(&app, |host| host.change(change));
}

#[tauri::command]
fn set_recording(app: AppHandle, recording: bool) {
    update(&app, |host| host.set_recording(recording));
}

#[tauri::command]
fn set_strip_height(app: AppHandle, height: f64) -> Result<(), String> {
    if !height.is_finite() {
        return Err("The strip height must be a number.".into());
    }
    let state = app.state::<App>();
    *lock(&state.strip_height) = height;
    let position = lock(&state.host).settings().position;
    match app.get_webview_window(STRIP) {
        Some(strip) => place_strip(&app, &strip, position).map_err(|e| e.to_string()),
        None => Ok(()),
    }
}

/// The strip has hidden itself, or come back. Only its clicks change, so
/// nothing else is brought up to date.
#[tauri::command]
fn set_strip_asleep(app: AppHandle, asleep: bool) -> Result<(), String> {
    let state = app.state::<App>();
    let passes_clicks = {
        let mut host = lock(&state.host);
        host.set_strip_asleep(asleep);
        host.strip_passes_clicks()
    };
    match app.get_webview_window(STRIP) {
        Some(strip) => strip
            .set_ignore_cursor_events(passes_clicks)
            .map_err(|e| e.to_string()),
        None => Ok(()),
    }
}

fn set_up(app: &mut tauri::App) -> Result<(), Box<dyn std::error::Error>> {
    let handle = app.handle().clone();
    let dir = app.path().app_data_dir()?;
    let preferred_languages = sys_locale::get_locales().collect();
    let host = Host::start(dir, PluginRegistrar(handle.clone()), preferred_languages);
    let helper = std::env::current_exe()?.with_file_name(HELPER);
    let supervisor = Supervisor::new(live_helper(helper), {
        let handle = handle.clone();
        Arc::new(move |run, output| {
            let app = handle.clone();
            if let Err(e) = handle.run_on_main_thread(move || on_helper(&app, run, output)) {
                eprintln!("[host] couldn't pass on what the helper said: {e}");
            }
        })
    });
    app.manage(App {
        host: Mutex::new(host),
        helper: Mutex::new(supervisor),
        strip_height: Mutex::new(200.0),
        named: Mutex::new(None),
    });

    let strip = app
        .get_webview_window(STRIP)
        .ok_or("the strip window is missing")?;
    cc_overlay_shell::prepare_strip(&strip)?;
    // Also starts the helper, as captions are wanted from the start.
    update(&handle, |_| {});
    Ok(())
}

/// Stands in for Tauri's default menu, whose Hide (Command-H) hides the strip
/// along with Settings, and whose Hide Others takes Option-Command-H.
#[cfg(target_os = "macos")]
fn app_menu(app: &AppHandle, language: Language) -> tauri::Result<Menu<Wry>> {
    let text = |key| t(language, key);
    let quit = PredefinedMenuItem::quit(app, Some(&text(Key::MenuQuit)))?;
    let close = PredefinedMenuItem::close_window(app, Some(&text(Key::MenuCloseWindow)))?;
    let name = &app.package_info().name;
    let edit = Submenu::with_items(
        app,
        text(Key::MenuEdit),
        true,
        &[
            &PredefinedMenuItem::undo(app, Some(&text(Key::MenuUndo)))?,
            &PredefinedMenuItem::redo(app, Some(&text(Key::MenuRedo)))?,
            &PredefinedMenuItem::separator(app)?,
            &PredefinedMenuItem::cut(app, Some(&text(Key::MenuCut)))?,
            &PredefinedMenuItem::copy(app, Some(&text(Key::MenuCopy)))?,
            &PredefinedMenuItem::paste(app, Some(&text(Key::MenuPaste)))?,
            &PredefinedMenuItem::select_all(app, Some(&text(Key::MenuSelectAll)))?,
        ],
    )?;
    Menu::with_items(
        app,
        &[
            &Submenu::with_items(app, name, true, &[&quit])?,
            &Submenu::with_items(app, text(Key::MenuFile), true, &[&close])?,
            &edit,
        ],
    )
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let shortcuts = tauri_plugin_global_shortcut::Builder::new()
        .with_handler(|app, shortcut, event| {
            if event.state != ShortcutState::Pressed {
                return;
            }
            let action = lock(&app.state::<App>().host).action_for(shortcut);
            if let Some(action) = action {
                run_action(app, action);
            }
        })
        .build();

    let app = tauri::Builder::default()
        .plugin(shortcuts)
        // `set_up` installs a smaller one.
        .enable_macos_default_menu(false)
        .setup(set_up)
        .on_menu_event(|app, event| run_menu_item(app, event.id().as_ref()))
        .on_window_event(|window, event| {
            if window.label() != SETTINGS {
                return;
            }
            let app = window.app_handle();
            match event {
                // Closing hides: the app lives in the menu bar and only Quit ends it.
                WindowEvent::CloseRequested { api, .. } => {
                    api.prevent_close();
                    if let Err(e) = window.hide() {
                        eprintln!("[host] couldn't hide Settings: {e}");
                    }
                    update(app, Host::close_settings);
                }
                // A recording can't outlive the window's focus.
                WindowEvent::Focused(false) if lock(&app.state::<App>().host).recording() => {
                    update(app, |host| host.set_recording(false));
                }
                _ => {}
            }
        })
        .invoke_handler(tauri::generate_handler![
            get_snapshot,
            get_captions,
            open_system_settings,
            change_setting,
            set_recording,
            set_strip_height,
            set_strip_asleep
        ])
        .build(tauri::generate_context!())
        .expect("error while building tauri application");

    // Menu bar only, with no Dock icon. Set before the windows are created,
    // which is what lets the strip float over other apps' full-screen windows.
    #[cfg(target_os = "macos")]
    let app = {
        let mut app = app;
        app.set_activation_policy(tauri::ActivationPolicy::Accessory);
        app
    };

    app.run(|app, event| {
        // A crash or a kill skips this; the helper then stops as its stdin closes.
        if let RunEvent::Exit = event {
            lock(&app.state::<App>().helper).shut_down();
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::RefCell;

    /// The names `openSystemSettings` in `client.ts` sends.
    #[test]
    fn the_windows_name_the_panes() {
        let pane = |name: &str| serde_json::from_str::<Pane>(name).map(Pane::url);
        assert!(
            pane(r#""audioPermission""#)
                .unwrap()
                .ends_with("AudioCapture")
        );
        assert!(pane(r#""languagePack""#).unwrap().contains("Localization"));
        assert!(pane(r#""file:///tmp""#).is_err());
    }

    #[test]
    fn a_failing_step_does_not_stop_the_later_ones() {
        let ran = RefCell::new(Vec::new());
        let step = |name: &'static str, result: Result<(), &'static str>| {
            ran.borrow_mut().push(name);
            result
        };
        run_each(&[
            ("state", &|| step("state", Ok(()))),
            ("menu bar", &|| step("menu bar", Err("no tray"))),
            ("strip", &|| step("strip", Ok(()))),
        ]);
        assert_eq!(*ran.borrow(), ["state", "menu bar", "strip"]);
    }
}

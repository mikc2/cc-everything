//! The desktop host: connects the settings and session owner (`host`) to the
//! strip window, the Settings window, the tray and the global shortcuts.

mod host;
mod settings;
mod shortcuts;
mod tray;

use cc_overlay_shell::Edge;
use host::{Change, Host, Snapshot};
use settings::Position;
use shortcuts::{Action, Registrar};
use std::fmt::Display;
use std::sync::{Mutex, MutexGuard, PoisonError};
#[cfg(target_os = "macos")]
use tauri::Wry;
#[cfg(target_os = "macos")]
use tauri::menu::{Menu, PredefinedMenuItem, Submenu};
use tauri::{AppHandle, Emitter, Manager, State, WebviewWindow, WindowEvent};
use tauri_plugin_global_shortcut::{GlobalShortcutExt, ShortcutState};

const STRIP: &str = "strip";
const SETTINGS: &str = "settings";
/// Event names; `apps/desktop/src/host/client.ts` listens for them.
const SNAPSHOT_EVENT: &str = "host:snapshot";
const STRIP_COMMAND_EVENT: &str = "host:strip-command";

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

/// Every command and event runs on the main thread, so this lock is never
/// contended. It is released before any window call.
struct App {
    host: Mutex<Host<PluginRegistrar>>,
    /// The strip's content height, as the strip last reported it.
    strip_height: Mutex<f64>,
}

fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

/// Runs one change and tells everything that shows state about it.
fn update(app: &AppHandle, change: impl FnOnce(&mut Host<PluginRegistrar>)) {
    let state = app.state::<App>();
    let (snapshot, shown) = {
        let mut host = lock(&state.host);
        change(&mut host);
        (host.snapshot(), host.strip_shown())
    };
    publish(app, &snapshot, shown);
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

fn publish(app: &AppHandle, snapshot: &Snapshot, strip_shown: bool) {
    run_each(&[
        ("windows' state", &|| app.emit(SNAPSHOT_EVENT, snapshot)),
        ("menu bar", &|| tray::update(app, snapshot)),
    ]);
    let Some(strip) = app.get_webview_window(STRIP) else {
        return;
    };
    run_each(&[
        ("strip's clicks", &|| {
            strip.set_ignore_cursor_events(snapshot.settings.click_through)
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

fn place_strip(app: &AppHandle, strip: &WebviewWindow, position: Position) -> tauri::Result<()> {
    let edge = match position {
        Position::Top => Edge::Top,
        Position::Bottom => Edge::Bottom,
    };
    cc_overlay_shell::place_strip(strip, edge, *lock(&app.state::<App>().strip_height))
}

/// Scroll-back lives in the strip window; tell it, if it's on screen.
fn command_strip(app: &AppHandle, command: &str) {
    if lock(&app.state::<App>().host).strip_shown()
        && let Err(e) = app.emit_to(STRIP, STRIP_COMMAND_EVENT, command)
    {
        eprintln!("[host] couldn't reach the strip: {e}");
    }
}

fn run_action(app: &AppHandle, action: Action) {
    match action {
        Action::ToggleCaptions => update(app, Host::toggle_captions),
        Action::ToggleStrip => update(app, Host::toggle_strip),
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
        tray::QUIT => app.exit(0),
        _ => {}
    }
}

#[tauri::command]
fn get_snapshot(state: State<'_, App>) -> Snapshot {
    lock(&state.host).snapshot()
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

fn set_up(app: &mut tauri::App) -> Result<(), Box<dyn std::error::Error>> {
    let handle = app.handle().clone();
    let dir = app.path().app_data_dir()?;
    let mut host = Host::start(dir, PluginRegistrar(handle.clone()));
    let snapshot = host.snapshot();
    let shown = host.strip_shown();
    app.manage(App {
        host: Mutex::new(host),
        strip_height: Mutex::new(200.0),
    });

    let strip = app
        .get_webview_window(STRIP)
        .ok_or("the strip window is missing")?;
    cc_overlay_shell::prepare_strip(&strip)?;
    #[cfg(target_os = "macos")]
    if let Err(e) = app_menu(&handle).and_then(|menu| handle.set_menu(menu)) {
        eprintln!("[host] couldn't set the app menu, so Command-W and Command-Q won't work: {e}");
    }
    publish(&handle, &snapshot, shown);
    Ok(())
}

/// Stands in for Tauri's default menu, whose Hide (Command-H) hides the strip
/// along with Settings, and whose Hide Others takes Option-Command-H. It is
/// never seen, as the app has no menu bar; it is there for the keys.
#[cfg(target_os = "macos")]
fn app_menu(app: &AppHandle) -> tauri::Result<Menu<Wry>> {
    let quit = PredefinedMenuItem::quit(app, None)?;
    let close = PredefinedMenuItem::close_window(app, None)?;
    let name = &app.package_info().name;
    let edit = Submenu::with_items(
        app,
        "Edit",
        true,
        &[
            &PredefinedMenuItem::undo(app, None)?,
            &PredefinedMenuItem::redo(app, None)?,
            &PredefinedMenuItem::separator(app)?,
            &PredefinedMenuItem::cut(app, None)?,
            &PredefinedMenuItem::copy(app, None)?,
            &PredefinedMenuItem::paste(app, None)?,
            &PredefinedMenuItem::select_all(app, None)?,
        ],
    )?;
    Menu::with_items(
        app,
        &[
            &Submenu::with_items(app, name, true, &[&quit])?,
            &Submenu::with_items(app, "File", true, &[&close])?,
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
            change_setting,
            set_recording,
            set_strip_height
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

    app.run(|_, _| {});
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::RefCell;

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

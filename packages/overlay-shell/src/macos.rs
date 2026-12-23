use objc2_app_kit::{NSEvent, NSEventModifierFlags, NSWindow, NSWindowCollectionBehavior};
use tauri::{Runtime, WebviewWindow};

/// Whether Option is down now. Menu events don't say, so ask when one arrives.
pub fn option_key_held() -> bool {
    NSEvent::modifierFlags_class().contains(NSEventModifierFlags::Option)
}

/// "Visible on all workspaces" covers other Spaces; full-screen apps also call
/// for the auxiliary flag. It takes effect only in an app that has no Dock icon.
pub fn float_over_full_screen<R: Runtime>(window: &WebviewWindow<R>) -> tauri::Result<()> {
    add_behavior(
        window,
        NSWindowCollectionBehavior::CanJoinAllSpaces
            | NSWindowCollectionBehavior::FullScreenAuxiliary,
    )
}

pub fn follow_active_space<R: Runtime>(window: &WebviewWindow<R>) -> tauri::Result<()> {
    add_behavior(
        window,
        NSWindowCollectionBehavior::MoveToActiveSpace
            | NSWindowCollectionBehavior::FullScreenAuxiliary,
    )
}

pub fn order_front<R: Runtime>(window: &WebviewWindow<R>) -> tauri::Result<()> {
    ns_window(window)?.orderFrontRegardless();
    Ok(())
}

fn add_behavior<R: Runtime>(
    window: &WebviewWindow<R>,
    extra: NSWindowCollectionBehavior,
) -> tauri::Result<()> {
    let ns_window = ns_window(window)?;
    ns_window.setCollectionBehavior(ns_window.collectionBehavior() | extra);
    Ok(())
}

/// Must run on the main thread, like everything that uses it.
fn ns_window<R: Runtime>(window: &WebviewWindow<R>) -> tauri::Result<&NSWindow> {
    let pointer = window.ns_window()?.cast::<NSWindow>();
    // SAFETY: Tauri returns the window's own NSWindow, alive as long as `window`,
    // and callers are on the main thread.
    Ok(unsafe { &*pointer })
}

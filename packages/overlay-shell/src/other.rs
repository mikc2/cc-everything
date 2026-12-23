//! Windows and the rest: always-on-top from the window config is enough here.

use tauri::{Runtime, WebviewWindow};

pub fn option_key_held() -> bool {
    // TODO(Windows phase): read VK_MENU so developer mode can be opened.
    false
}

pub fn float_over_full_screen<R: Runtime>(_window: &WebviewWindow<R>) -> tauri::Result<()> {
    Ok(())
}

pub fn order_front<R: Runtime>(_window: &WebviewWindow<R>) -> tauri::Result<()> {
    Ok(())
}

pub fn follow_active_space<R: Runtime>(_window: &WebviewWindow<R>) -> tauri::Result<()> {
    Ok(())
}

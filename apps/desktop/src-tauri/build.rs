/// Naming the app's commands makes each one need a permission, so a window can
/// call only what its capability file lists.
const COMMANDS: &[&str] = &[
    "get_snapshot",
    "change_setting",
    "set_recording",
    "set_strip_height",
    "set_strip_asleep",
    "get_captions",
    "open_system_settings",
];

fn main() {
    let attributes = tauri_build::Attributes::new()
        .app_manifest(tauri_build::AppManifest::new().commands(COMMANDS));
    tauri_build::try_build(attributes).expect("failed to run tauri-build");
}

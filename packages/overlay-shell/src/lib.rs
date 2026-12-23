//! Window behaviour for a caption strip that floats over other apps. It knows
//! nothing about captions or settings.
//!
//! The window itself is declared by the app (transparent, undecorated, always on
//! top, not focusable, on all workspaces). What a config file can't say is here.

use tauri::{LogicalPosition, LogicalSize, Runtime, WebviewWindow};

#[cfg(target_os = "macos")]
#[path = "macos.rs"]
mod platform;
#[cfg(not(target_os = "macos"))]
#[path = "other.rs"]
mod platform;

pub use platform::option_key_held;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Edge {
    Top,
    Bottom,
}

const WIDTH: f64 = 900.0;
const SIDE_MARGIN: f64 = 20.0;
const TOP_MARGIN: f64 = 14.0;
const BOTTOM_MARGIN: f64 = 28.0;
const MIN_HEIGHT: f64 = 40.0;

/// A rectangle in logical pixels.
#[derive(Debug, Clone, Copy, PartialEq)]
struct Rect {
    x: f64,
    y: f64,
    width: f64,
    height: f64,
}

/// A monitor's physical rectangle in the logical pixels of that monitor.
fn logical_area(x: i32, y: i32, width: u32, height: u32, scale: f64) -> Rect {
    Rect {
        x: f64::from(x) / scale,
        y: f64::from(y) / scale,
        width: f64::from(width) / scale,
        height: f64::from(height) / scale,
    }
}

/// Centres the strip against one edge of the usable screen area. The height is
/// the content's, so the window covers no more of the screen than it draws on.
fn strip_rect(area: Rect, edge: Edge, content_height: f64) -> Rect {
    let width = WIDTH.min(area.width - 2.0 * SIDE_MARGIN);
    let tallest = (area.height - TOP_MARGIN - BOTTOM_MARGIN).max(MIN_HEIGHT);
    let height = content_height.clamp(MIN_HEIGHT, tallest);
    let y = match edge {
        Edge::Top => area.y + TOP_MARGIN,
        Edge::Bottom => area.y + area.height - BOTTOM_MARGIN - height,
    };
    Rect {
        x: area.x + (area.width - width) / 2.0,
        y,
        width,
        height,
    }
}

/// Call once, before the strip is first shown.
pub fn prepare_strip<R: Runtime>(window: &WebviewWindow<R>) -> tauri::Result<()> {
    platform::float_over_full_screen(window)
}

/// Sizes and places the strip on the primary monitor.
pub fn place_strip<R: Runtime>(
    window: &WebviewWindow<R>,
    edge: Edge,
    content_height: f64,
) -> tauri::Result<()> {
    let Some(monitor) = window.primary_monitor()? else {
        return Ok(());
    };
    let area = monitor.work_area();
    let area = logical_area(
        area.position.x,
        area.position.y,
        area.size.width,
        area.size.height,
        monitor.scale_factor(),
    );
    let rect = strip_rect(area, edge, content_height);
    window.set_size(LogicalSize::new(rect.width, rect.height))?;
    // Logical, so it isn't rescaled by whichever monitor the window is on now.
    window.set_position(LogicalPosition::new(rect.x, rect.y))
}

/// Shows an ordinary window in front of whatever the user is doing, including
/// another app's full-screen Space, and gives it the keyboard.
pub fn bring_to_front<R: Runtime>(window: &WebviewWindow<R>) -> tauri::Result<()> {
    platform::follow_active_space(window)?;
    window.show()?;
    window.unminimize()?;
    window.set_focus()?;
    // macOS can refuse to activate a background app; the window still comes up.
    platform::order_front(window)
}

#[cfg(test)]
mod tests {
    use super::*;

    const SCREEN: Rect = Rect {
        x: 0.0,
        y: 30.0,
        width: 1440.0,
        height: 870.0,
    };

    #[test]
    fn sits_centred_against_the_chosen_edge() {
        let bottom = strip_rect(SCREEN, Edge::Bottom, 200.0);
        assert_eq!(
            bottom,
            Rect {
                x: 270.0,
                y: 672.0,
                width: 900.0,
                height: 200.0
            }
        );
        assert_eq!(strip_rect(SCREEN, Edge::Top, 200.0).y, 44.0);
    }

    #[test]
    fn a_retina_work_area_is_halved() {
        assert_eq!(logical_area(0, 60, 2880, 1740, 2.0), SCREEN);
    }

    #[test]
    fn stays_inside_a_small_screen() {
        let small = Rect {
            x: 0.0,
            y: 0.0,
            width: 640.0,
            height: 400.0,
        };
        let rect = strip_rect(small, Edge::Bottom, 5000.0);
        assert_eq!(
            rect,
            Rect {
                x: 20.0,
                y: 14.0,
                width: 600.0,
                height: 358.0
            }
        );
        assert_eq!(strip_rect(small, Edge::Top, 0.0).height, MIN_HEIGHT);
    }
}

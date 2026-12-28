//! Window layout, hit testing, vector drawing and rasterization using
//! `tiny-skia` and embedded Noto Sans fonts.
//!
//! Desktop UI follows a strict Windows 10 Fluent / flat specification:
//! one-column vertical widget, square corners, no shadows or gradients,
//! 1 px dividers and outlines, cover art, station logos and a 10-band
//! equalizer panel.

use ab_glyph::{point as ag_point, Font, FontVec, PxScale, ScaleFont};
use tiny_skia::{Color, FillRule, Paint, PathBuilder, Pixmap, PixmapPaint, Stroke, Transform};

use crate::equalizer::{
    EQ_BANDS, EQ_BAND_LABELS, EQ_MAX_DB, EQ_MIN_DB, EQ_PREAMP_MAX_DB, EQ_PREAMP_MIN_DB, EQ_PRESETS,
};
use crate::model::{
    is_new_year_event, AppState, EqDrag, UiHit, STATIONS, VOLUME_MAX, WINDOW_H, WINDOW_W,
};
use crate::updater::UpdateStatus;

// ---------------------------------------------------------------------------
// Layout
// ---------------------------------------------------------------------------

const MARGIN: f32 = 16.0;

const COVER_RECT: (f32, f32, f32, f32) = (16.0, 14.0, 84.0, 84.0);
const INFO_X: f32 = 114.0;
const TITLE_Y: f32 = 12.0;
const TITLE_SIZE: f32 = 24.0;
const TITLE_LINE_STEP: f32 = 27.0;
const META_Y: f32 = 70.0;
const META_SIZE: f32 = 12.0;
const QUALITY_SIZE: f32 = 11.0;

const CLOSE_HIT: (f32, f32, f32, f32) = (320.0, 8.0, 24.0, 24.0);

const CONTROLS_Y: f32 = 114.0;
const BUTTON_SIZE: f32 = 34.0;
const BUTTON_GAP: f32 = 4.0;
const BUTTON_STEP: f32 = BUTTON_SIZE + BUTTON_GAP;
const PLAY_HIT: (f32, f32, f32, f32) = (MARGIN, CONTROLS_Y, BUTTON_SIZE, BUTTON_SIZE);
const PREV_HIT: (f32, f32, f32, f32) = (MARGIN + BUTTON_STEP, CONTROLS_Y, BUTTON_SIZE, BUTTON_SIZE);
const NEXT_HIT: (f32, f32, f32, f32) = (
    MARGIN + 2.0 * BUTTON_STEP,
    CONTROLS_Y,
    BUTTON_SIZE,
    BUTTON_SIZE,
);
const MUTE_HIT: (f32, f32, f32, f32) = (
    MARGIN + 3.0 * BUTTON_STEP,
    CONTROLS_Y,
    BUTTON_SIZE,
    BUTTON_SIZE,
);

const VOLUME_TRACK_LEFT: f32 = 178.0;
const VOLUME_TRACK_RIGHT: f32 = 344.0;
const VOLUME_TRACK_Y: f32 = 131.0;
const VOLUME_TRACK_H: f32 = 2.0;
const VOLUME_THUMB_SIZE: f32 = 10.0;
const VOLUME_SLIDER_HIT: (f32, f32, f32, f32) = (174.0, 110.0, 174.0, 42.0);

const QUALITY_HIT: (f32, f32, f32, f32) = (196.0, 68.0, 148.0, 28.0);
const QUALITY_RIGHT: f32 = WINDOW_W as f32 - MARGIN;
const MENU_OPTION_W: f32 = 92.0;
const MENU_OPTION_H: f32 = 20.0;
const MENU_PAD: f32 = 2.0;
const MENU_FONT: f32 = 11.0;
const MENU_CONTROLS_GAP: f32 = 2.0;
const MENU_Y: f32 = CONTROLS_Y - MENU_CONTROLS_GAP - (MENU_OPTION_H + MENU_PAD * 2.0);

const DIVIDER_Y: f32 = 160.0;

const TAB_TEXT_Y: f32 = 168.0;
const TAB_HIT_Y: f32 = 162.0;
const TAB_HIT_H: f32 = 30.0;
const TAB_UNDERLINE_Y: f32 = 192.0;
const STATIONS_TAB_HIT: (f32, f32, f32, f32) = (10.0, TAB_HIT_Y, 72.0, TAB_HIT_H);
const EQUALIZER_TAB_HIT: (f32, f32, f32, f32) = (82.0, TAB_HIT_Y, 98.0, TAB_HIT_H);
const PREV_CHEVRON_HIT: (f32, f32, f32, f32) = (290.0, TAB_HIT_Y, 26.0, TAB_HIT_H);
const NEXT_CHEVRON_HIT: (f32, f32, f32, f32) = (318.0, TAB_HIT_Y, 26.0, TAB_HIT_H);
const POWER_HIT: (f32, f32, f32, f32) = (236.0, TAB_HIT_Y, 68.0, TAB_HIT_H);
const RESET_HIT: (f32, f32, f32, f32) = (306.0, TAB_HIT_Y, 38.0, TAB_HIT_H);

const ROW_X: f32 = 8.0;
const ROW_W: f32 = WINDOW_W as f32 - ROW_X * 2.0;
const ROW_H: f32 = 56.0;
const ROW_GAP: f32 = 6.0;
const ROW_TOP: f32 = 200.0;
const STATION_LOGO_SIZE: f32 = 32.0;
const HINT_FONT: f32 = 11.0;
const HINT_Y: f32 = WINDOW_H as f32 - 26.0;

const PRESET_GRID_X: f32 = 16.0;
const PRESET_GRID_W: f32 = 328.0;
const PRESET_GRID_TOP: f32 = 198.0;
const PRESET_COLS: usize = 3;
const PRESET_GAP: f32 = 4.0;
const PRESET_BUTTON_H: f32 = 24.0;
const PRESET_FONT: f32 = 11.0;

const EQ_AREA_X: f32 = 16.0;
const EQ_AREA_W: f32 = 328.0;
const EQ_COL_W: f32 = EQ_AREA_W / EQ_BANDS.len() as f32;
const EQ_DB_LABEL_Y: f32 = 286.0;
const EQ_VALUE_FONT: f32 = 10.5;
const EQ_TRACK_TOP: f32 = 309.0;
const EQ_TRACK_BOTTOM: f32 = 373.0;
const EQ_BAND_LABEL_Y: f32 = 381.0;
const EQ_BAND_HIT_Y: f32 = 282.0;
const EQ_BAND_HIT_H: f32 = 114.0;
const EQ_THUMB_SIZE: f32 = 10.0;

const EQ_PREAMP_TRACK_LEFT: f32 = 126.0;
const EQ_PREAMP_TRACK_RIGHT: f32 = 302.0;
const EQ_PREAMP_TRACK_Y: f32 = 415.0;
const EQ_PREAMP_LABEL_Y: f32 = 407.0;
const EQ_PREAMP_HIT: (f32, f32, f32, f32) = (120.0, 398.0, 224.0, 34.0);

const UPDATE_BANNER_Y: f32 = 384.0;
const UPDATE_BANNER_H: f32 = 48.0;
const UPDATE_BANNER_HIT: (f32, f32, f32, f32) =
    (0.0, UPDATE_BANNER_Y, WINDOW_W as f32, UPDATE_BANNER_H);
const UPDATE_ACTION_HIT: (f32, f32, f32, f32) = (230.0, 393.0, 84.0, 30.0);
const UPDATE_DISMISS_HIT: (f32, f32, f32, f32) = (320.0, 393.0, 28.0, 30.0);
const UPDATE_BANNER_TEXT_Y: f32 = 391.0;
const UPDATE_BANNER_LINE_STEP: f32 = 14.0;

// ---------------------------------------------------------------------------
// Design tokens (flat, WCAG 2.1 checked on #1C1C1C)
// ---------------------------------------------------------------------------

const BG: [u8; 4] = [28, 28, 28, 255]; // #1C1C1C
const TEXT: [u8; 4] = [245, 245, 247, 255]; // #F5F5F7
const TEXT_SUB: [u8; 4] = [184, 184, 191, 255]; // #B8B8BF
const TEXT_MUTED: [u8; 4] = [154, 154, 162, 255]; // #9A9AA2
const TEXT_UNAVAILABLE: [u8; 4] = [138, 138, 144, 255]; // #8A8A90
const ACCENT: [u8; 4] = [255, 138, 0, 255]; // #FF8A00
const ON_ACCENT: [u8; 4] = [20, 20, 20, 255]; // #141414
const ACCENT_META: [u8; 4] = [58, 28, 0, 255]; // #3A1C00
const AMBER: [u8; 4] = [255, 177, 102, 255]; // #FFB166
const CONTROL_LINE: [u8; 4] = [138, 138, 142, 255]; // #8A8A8E
const DIVIDER: [u8; 4] = [58, 58, 58, 255]; // #3A3A3A
const TRACK: [u8; 4] = [112, 112, 118, 255]; // #707076
const HOVER_BG: [u8; 4] = [42, 42, 47, 255]; // #2A2A2F
const HOVER_BORDER: [u8; 4] = [128, 128, 136, 255]; // #808088

const STATION_LOGOS_LIGHT: [&[u8]; 2] = [
    include_bytes!("../assets/radio/panel-medved.png"),
    include_bytes!("../assets/radio/panel-zoomer.png"),
];
const STATION_LOGOS_DARK: [&[u8]; 2] = [
    include_bytes!("../assets/radio/panel-medved-dark.png"),
    include_bytes!("../assets/radio/panel-zoomer-dark.png"),
];

// ---------------------------------------------------------------------------
// Fonts
// ---------------------------------------------------------------------------

pub struct Fonts {
    light: FontVec,
    regular: FontVec,
    semibold: FontVec,
}

impl Fonts {
    fn load(bytes: &[u8], name: &str) -> Result<FontVec, String> {
        FontVec::try_from_vec(bytes.to_vec()).map_err(|err| format!("font {name}: {err}"))
    }

    pub fn embedded() -> Result<Self, String> {
        Ok(Self {
            light: Self::load(
                include_bytes!("../assets/fonts/NotoSans-Light.ttf"),
                "light",
            )?,
            regular: Self::load(
                include_bytes!("../assets/fonts/NotoSans-Regular.ttf"),
                "regular",
            )?,
            semibold: Self::load(
                include_bytes!("../assets/fonts/NotoSans-SemiBold.ttf"),
                "semibold",
            )?,
        })
    }
}

// ---------------------------------------------------------------------------
// Flat drawing primitives (no rounded corners)
// ---------------------------------------------------------------------------

fn rgba(c: [u8; 4]) -> Color {
    Color::from_rgba8(c[0], c[1], c[2], c[3])
}

fn fill_rect(pixmap: &mut Pixmap, x: f32, y: f32, w: f32, h: f32, color: [u8; 4]) {
    if w <= 0.0 || h <= 0.0 {
        return;
    }
    let Some(rect) = tiny_skia::Rect::from_xywh(x, y, w, h) else {
        return;
    };
    let mut paint = Paint::default();
    paint.set_color(rgba(color));
    paint.anti_alias = false;
    pixmap.fill_rect(rect, &paint, Transform::identity(), None);
}

fn stroke_rect(pixmap: &mut Pixmap, x: f32, y: f32, w: f32, h: f32, color: [u8; 4], width: f32) {
    if w <= 0.0 || h <= 0.0 {
        return;
    }
    let mut pb = PathBuilder::new();
    pb.move_to(x, y);
    pb.line_to(x + w, y);
    pb.line_to(x + w, y + h);
    pb.line_to(x, y + h);
    pb.close();
    if let Some(path) = pb.finish() {
        stroke_path(pixmap, &path, rgba(color), width);
    }
}

fn stroke_path(pixmap: &mut Pixmap, path: &tiny_skia::Path, color: Color, width: f32) {
    let mut paint = Paint::default();
    paint.set_color(color);
    paint.anti_alias = true;
    let stroke = Stroke {
        width,
        line_cap: tiny_skia::LineCap::Butt,
        line_join: tiny_skia::LineJoin::Miter,
        ..Stroke::default()
    };
    pixmap.stroke_path(path, &paint, &stroke, Transform::identity(), None);
}

fn fill_polygon(pixmap: &mut Pixmap, points: &[(f32, f32)], color: [u8; 4]) {
    let Some(&(fx, fy)) = points.first() else {
        return;
    };
    let mut pb = PathBuilder::new();
    pb.move_to(fx, fy);
    for &(x, y) in points.iter().skip(1) {
        pb.line_to(x, y);
    }
    pb.close();
    let Some(path) = pb.finish() else {
        return;
    };
    let mut paint = Paint::default();
    paint.set_color(rgba(color));
    paint.anti_alias = true;
    pixmap.fill_path(
        &path,
        &paint,
        FillRule::Winding,
        Transform::identity(),
        None,
    );
}

fn stroke_line(
    pixmap: &mut Pixmap,
    x1: f32,
    y1: f32,
    x2: f32,
    y2: f32,
    color: [u8; 4],
    width: f32,
) {
    let mut pb = PathBuilder::new();
    pb.move_to(x1, y1);
    pb.line_to(x2, y2);
    if let Some(path) = pb.finish() {
        stroke_path(pixmap, &path, rgba(color), width);
    }
}

fn draw_pixmap_fill(pixmap: &mut Pixmap, image: &Pixmap, x: f32, y: f32, w: f32, h: f32) {
    let scale = (w / image.width() as f32).max(h / image.height() as f32);
    let draw_w = image.width() as f32 * scale;
    let draw_h = image.height() as f32 * scale;
    let offset_x = x + (w - draw_w) / 2.0;
    let offset_y = y + (h - draw_h) / 2.0;
    let transform = Transform::from_row(scale, 0.0, 0.0, scale, offset_x, offset_y);
    let paint = PixmapPaint {
        opacity: 1.0,
        blend_mode: tiny_skia::BlendMode::SourceOver,
        quality: tiny_skia::FilterQuality::Bilinear,
    };
    pixmap.draw_pixmap(0, 0, image.as_ref(), &paint, transform, None);
}

fn draw_pixmap_fit(pixmap: &mut Pixmap, image: &Pixmap, x: f32, y: f32, w: f32, h: f32) {
    let scale = (w / image.width() as f32).min(h / image.height() as f32);
    let draw_w = image.width() as f32 * scale;
    let draw_h = image.height() as f32 * scale;
    let offset_x = x + (w - draw_w) / 2.0;
    let offset_y = y + (h - draw_h) / 2.0;
    let transform = Transform::from_row(scale, 0.0, 0.0, scale, offset_x, offset_y);
    let paint = PixmapPaint {
        opacity: 1.0,
        blend_mode: tiny_skia::BlendMode::SourceOver,
        quality: tiny_skia::FilterQuality::Bilinear,
    };
    pixmap.draw_pixmap(0, 0, image.as_ref(), &paint, transform, None);
}

// ---------------------------------------------------------------------------
// Text helpers
// ---------------------------------------------------------------------------

fn text_width(font: &FontVec, size: f32, text: &str) -> f32 {
    let scaled = font.as_scaled(PxScale::from(size));
    let mut width = 0.0f32;
    let mut prev = None;
    for ch in text.chars() {
        let id = scaled.glyph_id(ch);
        if let Some(prev) = prev {
            width += scaled.kern(prev, id);
        }
        width += scaled.h_advance(id);
        prev = Some(id);
    }
    width
}

fn truncate_text(font: &FontVec, size: f32, text: &str, max_width: f32) -> String {
    if max_width <= 0.0 {
        return String::new();
    }
    if text_width(font, size, text) <= max_width {
        return text.to_string();
    }
    let ellipsis = "…";
    let ell_w = text_width(font, size, ellipsis);
    let mut out = String::new();
    let mut width = 0.0f32;
    for ch in text.chars() {
        let w = text_width(font, size, &ch.to_string());
        if width + w + ell_w > max_width {
            break;
        }
        out.push(ch);
        width += w;
    }
    out.push_str(ellipsis);
    out
}

fn wrap_text(
    font: &FontVec,
    size: f32,
    text: &str,
    max_width: f32,
    max_lines: usize,
) -> Vec<String> {
    let mut lines: Vec<String> = Vec::new();
    let mut current = String::new();
    let mut truncated = false;
    for word in text.split_whitespace() {
        let candidate = if current.is_empty() {
            word.to_string()
        } else {
            format!("{current} {word}")
        };
        if text_width(font, size, &candidate) <= max_width {
            current = candidate;
            continue;
        }
        if !current.is_empty() {
            if lines.len() + 1 >= max_lines {
                truncated = true;
                break;
            }
            lines.push(std::mem::take(&mut current));
        }
        if text_width(font, size, word) <= max_width {
            current = word.to_string();
        } else {
            current = truncate_text(font, size, word, max_width);
        }
    }
    if !current.is_empty() && lines.len() < max_lines {
        lines.push(current);
    }
    if truncated && !lines.is_empty() {
        if let Some(last) = lines.last_mut() {
            let with_ellipsis = format!("{last}…");
            if text_width(font, size, &with_ellipsis) > max_width {
                *last = truncate_text(font, size, last, max_width);
            } else {
                *last = with_ellipsis;
            }
        }
    }
    if lines.is_empty() {
        lines.push(String::new());
    }
    lines
}

fn draw_text(
    pixmap: &mut Pixmap,
    font: &FontVec,
    size: f32,
    x: f32,
    y_top: f32,
    text: &str,
    color: [u8; 4],
) {
    let scaled = font.as_scaled(PxScale::from(size));
    let ascent = scaled.ascent();
    let baseline = y_top + ascent;
    let mut caret = x;
    let mut prev = None;
    let pw = pixmap.width() as i32;
    let ph = pixmap.height() as i32;
    for ch in text.chars() {
        let id = scaled.glyph_id(ch);
        if let Some(prev) = prev {
            caret += scaled.kern(prev, id);
        }
        let glyph = id.with_scale_and_position(size, ag_point(caret, baseline));
        if let Some(outline) = font.outline_glyph(glyph) {
            let bounds = outline.px_bounds();
            let bx = bounds.min.x.floor() as i32;
            let by = bounds.min.y.floor() as i32;
            let alpha = color[3] as f32 / 255.0;
            outline.draw(|gx, gy, cov| {
                let px = bx + gx as i32;
                let py = by + gy as i32;
                if px < 0 || py < 0 || px >= pw || py >= ph {
                    return;
                }
                let a = (cov * alpha).clamp(0.0, 1.0);
                if a <= 0.0 {
                    return;
                }
                let idx = ((py as usize) * (pw as usize) + (px as usize)) * 4;
                let data = pixmap.data_mut();
                for c in 0..3 {
                    let src = color[c] as f32;
                    let dst = data[idx + c] as f32;
                    data[idx + c] = (src * a + dst * (1.0 - a)).round().clamp(0.0, 255.0) as u8;
                }
                data[idx + 3] = 255;
            });
        }
        caret += scaled.h_advance(id);
        prev = Some(id);
    }
}

fn draw_text_right(
    pixmap: &mut Pixmap,
    font: &FontVec,
    size: f32,
    right: f32,
    y_top: f32,
    text: &str,
    color: [u8; 4],
) {
    let w = text_width(font, size, text);
    draw_text(pixmap, font, size, right - w, y_top, text, color);
}

fn draw_text_center(
    pixmap: &mut Pixmap,
    font: &FontVec,
    size: f32,
    center_x: f32,
    y_top: f32,
    text: &str,
    color: [u8; 4],
) {
    let w = text_width(font, size, text);
    draw_text(pixmap, font, size, center_x - w / 2.0, y_top, text, color);
}

fn format_db(value: f32) -> String {
    let rounded = if value.abs() < 0.05 { 0.0 } else { value };
    if rounded.abs() < 0.05 {
        "0.0".to_string()
    } else {
        format!("{rounded:+.1}")
    }
}

// ---------------------------------------------------------------------------
// Hit testing and coordinate mapping
// ---------------------------------------------------------------------------

fn in_rect(x: f32, y: f32, rect: (f32, f32, f32, f32)) -> bool {
    x >= rect.0 && x < rect.0 + rect.2 && y >= rect.1 && y < rect.1 + rect.3
}

fn station_row_rect(index: usize) -> (f32, f32, f32, f32) {
    let y = ROW_TOP + index as f32 * (ROW_H + ROW_GAP);
    (ROW_X, y, ROW_W, ROW_H)
}

fn eq_band_hit_rect(index: usize) -> (f32, f32, f32, f32) {
    (
        EQ_AREA_X + index as f32 * EQ_COL_W,
        EQ_BAND_HIT_Y,
        EQ_COL_W,
        EQ_BAND_HIT_H,
    )
}

fn preset_button_rect(index: usize) -> Option<(f32, f32, f32, f32)> {
    if index >= EQ_PRESETS.len() {
        return None;
    }
    let cell_w = (PRESET_GRID_W - PRESET_GAP * (PRESET_COLS as f32 - 1.0)) / PRESET_COLS as f32;
    let row = index / PRESET_COLS;
    let col = index % PRESET_COLS;
    let x = PRESET_GRID_X + col as f32 * (cell_w + PRESET_GAP);
    let y = PRESET_GRID_TOP + row as f32 * (PRESET_BUTTON_H + PRESET_GAP);
    Some((x, y, cell_w, PRESET_BUTTON_H))
}

pub fn preset_at(x: f32, y: f32) -> Option<usize> {
    (0..EQ_PRESETS.len()).find(|&index| {
        preset_button_rect(index)
            .map(|rect| in_rect(x, y, rect))
            .unwrap_or(false)
    })
}

fn quality_menu_rect(count: usize) -> (f32, f32, f32, f32) {
    let w = count as f32 * MENU_OPTION_W + MENU_PAD * 2.0;
    let h = MENU_OPTION_H + MENU_PAD * 2.0;
    let x = WINDOW_W as f32 - MARGIN - w;
    (x, MENU_Y, w, h)
}

pub fn quality_option_at(x: f32, y: f32, state: &AppState) -> Option<usize> {
    if !state.quality_menu_open {
        return None;
    }
    let count = state.active_qualities().len();
    if count == 0 {
        return None;
    }
    let rect = quality_menu_rect(count);
    if !in_rect(x, y, rect) {
        return None;
    }
    let local_x = x - (rect.0 + MENU_PAD);
    if local_x < 0.0 {
        return None;
    }
    let index = (local_x / MENU_OPTION_W) as usize;
    (index < count).then_some(index)
}

/// Maps a window x coordinate on the volume track to 0..=100.
pub fn volume_from_x(window_x: f32) -> u32 {
    let width = VOLUME_TRACK_RIGHT - VOLUME_TRACK_LEFT;
    let fraction = ((window_x - VOLUME_TRACK_LEFT) / width).clamp(0.0, 1.0);
    (fraction * VOLUME_MAX as f32).round() as u32
}

/// Maps a window y coordinate inside the equalizer area to -12..=+12 dB.
pub fn eq_band_db_from_y(window_y: f32) -> f32 {
    let height = EQ_TRACK_BOTTOM - EQ_TRACK_TOP;
    let fraction = ((EQ_TRACK_BOTTOM - window_y) / height).clamp(0.0, 1.0);
    EQ_MIN_DB + fraction * (EQ_MAX_DB - EQ_MIN_DB)
}

/// Maps a window x coordinate on the preamp slider to -12..=+6 dB.
pub fn eq_preamp_from_x(window_x: f32) -> f32 {
    let width = EQ_PREAMP_TRACK_RIGHT - EQ_PREAMP_TRACK_LEFT;
    let fraction = ((window_x - EQ_PREAMP_TRACK_LEFT) / width).clamp(0.0, 1.0);
    EQ_PREAMP_MIN_DB + fraction * (EQ_PREAMP_MAX_DB - EQ_PREAMP_MIN_DB)
}

pub fn hit_at(window_x: f32, window_y: f32, state: &AppState) -> Option<UiHit> {
    if state.update.banner_visible() {
        if state.update.action_label().is_some() && in_rect(window_x, window_y, UPDATE_ACTION_HIT) {
            return Some(UiHit::UpdateAction);
        }
        if in_rect(window_x, window_y, UPDATE_DISMISS_HIT) {
            return Some(UiHit::UpdateDismiss);
        }
        if in_rect(window_x, window_y, UPDATE_BANNER_HIT) {
            return Some(UiHit::UpdateBanner);
        }
    }
    if state.quality_menu_open {
        if let Some(index) = quality_option_at(window_x, window_y, state) {
            return Some(UiHit::QualityOption(index));
        }
        return Some(UiHit::DismissMenu);
    }
    if in_rect(window_x, window_y, CLOSE_HIT) {
        return Some(UiHit::Close);
    }
    if in_rect(window_x, window_y, PLAY_HIT) {
        return Some(UiHit::PlayPause);
    }
    if in_rect(window_x, window_y, PREV_HIT) {
        return Some(UiHit::PrevStation);
    }
    if in_rect(window_x, window_y, NEXT_HIT) {
        return Some(UiHit::NextStation);
    }
    if in_rect(window_x, window_y, MUTE_HIT) {
        return Some(UiHit::VolumeMute);
    }
    if in_rect(window_x, window_y, QUALITY_HIT) {
        return Some(UiHit::Quality);
    }
    if in_rect(window_x, window_y, VOLUME_SLIDER_HIT) {
        return Some(UiHit::VolumeSlider);
    }
    if in_rect(window_x, window_y, STATIONS_TAB_HIT) {
        return Some(UiHit::StationsTab);
    }
    if in_rect(window_x, window_y, EQUALIZER_TAB_HIT) {
        return Some(UiHit::EqualizerTab);
    }
    if state.equalizer_open {
        if in_rect(window_x, window_y, POWER_HIT) {
            return Some(UiHit::EqualizerPower);
        }
        if in_rect(window_x, window_y, RESET_HIT) {
            return Some(UiHit::EqualizerReset);
        }
        if in_rect(window_x, window_y, EQ_PREAMP_HIT) {
            return Some(UiHit::EqPreamp);
        }
        if let Some(index) = preset_at(window_x, window_y) {
            return Some(UiHit::Preset(index));
        }
        for index in 0..EQ_BANDS.len() {
            if in_rect(window_x, window_y, eq_band_hit_rect(index)) {
                return Some(UiHit::EqBand(index));
            }
        }
    } else {
        if in_rect(window_x, window_y, PREV_CHEVRON_HIT) {
            return Some(UiHit::PrevStation);
        }
        if in_rect(window_x, window_y, NEXT_CHEVRON_HIT) {
            return Some(UiHit::NextStation);
        }
        for index in 0..STATIONS.len() {
            if in_rect(window_x, window_y, station_row_rect(index)) {
                return Some(UiHit::Station(index));
            }
        }
    }
    None
}

// ---------------------------------------------------------------------------
// Flat vector icons
// ---------------------------------------------------------------------------

fn draw_square_button(
    pixmap: &mut Pixmap,
    rect: (f32, f32, f32, f32),
    filled: bool,
    border_color: [u8; 4],
) {
    if filled {
        fill_rect(pixmap, rect.0, rect.1, rect.2, rect.3, ACCENT);
    }
    stroke_rect(
        pixmap,
        rect.0 + 0.5,
        rect.1 + 0.5,
        rect.2 - 1.0,
        rect.3 - 1.0,
        border_color,
        1.0,
    );
}

fn draw_play_icon(pixmap: &mut Pixmap, cx: f32, cy: f32, color: [u8; 4]) {
    fill_polygon(
        pixmap,
        &[(cx - 4.5, cy - 7.0), (cx - 4.5, cy + 7.0), (cx + 7.5, cy)],
        color,
    );
}

fn draw_pause_icon(pixmap: &mut Pixmap, cx: f32, cy: f32, color: [u8; 4]) {
    fill_rect(pixmap, cx - 6.0, cy - 7.0, 4.0, 14.0, color);
    fill_rect(pixmap, cx + 2.0, cy - 7.0, 4.0, 14.0, color);
}

fn draw_skip_icon(pixmap: &mut Pixmap, cx: f32, cy: f32, forward: bool, color: [u8; 4]) {
    let dir = if forward { 1.0 } else { -1.0 };
    fill_polygon(
        pixmap,
        &[
            (cx - 6.0 * dir, cy - 6.5),
            (cx - 6.0 * dir, cy + 6.5),
            (cx + 4.5 * dir, cy),
        ],
        color,
    );
    let bar_x = if forward { cx + 6.0 } else { cx - 8.0 };
    fill_rect(pixmap, bar_x, cy - 6.5, 2.0, 13.0, color);
}

fn draw_mute_icon(pixmap: &mut Pixmap, cx: f32, cy: f32, muted: bool, color: [u8; 4]) {
    fill_polygon(
        pixmap,
        &[
            (cx - 9.0, cy - 3.5),
            (cx - 5.0, cy - 3.5),
            (cx - 0.5, cy - 7.5),
            (cx - 0.5, cy + 7.5),
            (cx - 5.0, cy + 3.5),
            (cx - 9.0, cy + 3.5),
        ],
        color,
    );
    if muted {
        stroke_line(pixmap, cx + 3.0, cy - 4.0, cx + 9.5, cy + 4.0, color, 1.6);
        stroke_line(pixmap, cx + 9.5, cy - 4.0, cx + 3.0, cy + 4.0, color, 1.6);
    } else {
        stroke_line(pixmap, cx + 3.0, cy - 4.0, cx + 5.5, cy, color, 1.4);
        stroke_line(pixmap, cx + 5.5, cy, cx + 3.0, cy + 4.0, color, 1.4);
        stroke_line(pixmap, cx + 6.0, cy - 6.5, cx + 10.0, cy, color, 1.4);
        stroke_line(pixmap, cx + 10.0, cy, cx + 6.0, cy + 6.5, color, 1.4);
    }
}

fn draw_chevron(pixmap: &mut Pixmap, cx: f32, cy: f32, point_left: bool, color: [u8; 4]) {
    let dir = if point_left { -1.0 } else { 1.0 };
    let mut pb = PathBuilder::new();
    pb.move_to(cx - 3.5 * dir, cy - 5.0);
    pb.line_to(cx + 3.5 * dir, cy);
    pb.line_to(cx - 3.5 * dir, cy + 5.0);
    if let Some(path) = pb.finish() {
        stroke_path(pixmap, &path, rgba(color), 1.0);
    }
}

fn draw_down_chevron(pixmap: &mut Pixmap, cx: f32, cy: f32, color: [u8; 4]) {
    let mut pb = PathBuilder::new();
    pb.move_to(cx - 3.5, cy - 1.8);
    pb.line_to(cx, cy + 1.8);
    pb.line_to(cx + 3.5, cy - 1.8);
    if let Some(path) = pb.finish() {
        stroke_path(pixmap, &path, rgba(color), 1.2);
    }
}

// ---------------------------------------------------------------------------
// Renderer
// ---------------------------------------------------------------------------

pub struct Renderer {
    fonts: Fonts,
    cover_cache: (u64, Option<Pixmap>),
    seasonal_logo: Option<Pixmap>,
    station_logos_light: [Option<Pixmap>; 2],
    station_logos_dark: [Option<Pixmap>; 2],
}

impl Renderer {
    pub fn new() -> Result<Self, String> {
        Ok(Self {
            fonts: Fonts::embedded()?,
            cover_cache: (u64::MAX, None),
            seasonal_logo: Pixmap::decode_png(include_bytes!("../assets/radio/logo-newyear.png"))
                .ok(),
            station_logos_light: [
                Pixmap::decode_png(STATION_LOGOS_LIGHT[0]).ok(),
                Pixmap::decode_png(STATION_LOGOS_LIGHT[1]).ok(),
            ],
            station_logos_dark: [
                Pixmap::decode_png(STATION_LOGOS_DARK[0]).ok(),
                Pixmap::decode_png(STATION_LOGOS_DARK[1]).ok(),
            ],
        })
    }

    fn update_cover(&mut self, state: &AppState) {
        if self.cover_cache.0 == state.cover_version {
            return;
        }
        self.cover_cache = (
            state.cover_version,
            state
                .cover_png
                .as_deref()
                .and_then(|bytes| Pixmap::decode_png(bytes).ok()),
        );
    }

    /// Renders one frame as RGBA pixels (row-major, 4 bytes per pixel).
    pub fn render(&mut self, state: &AppState) -> Result<Vec<u8>, String> {
        Ok(self.render_pixmap(state)?.data().to_vec())
    }

    /// Renders one frame as an encoded PNG (used for docs previews and tests).
    pub fn render_png(&mut self, state: &AppState) -> Result<Vec<u8>, String> {
        self.render_pixmap(state)?
            .encode_png()
            .map_err(|err| format!("png encode: {err}"))
    }

    fn render_pixmap(&mut self, state: &AppState) -> Result<Pixmap, String> {
        self.update_cover(state);
        let mut pixmap = Pixmap::new(WINDOW_W as u32, WINDOW_H as u32)
            .ok_or_else(|| "pixmap allocation failed".to_string())?;
        self.draw_window_chrome(&mut pixmap);
        self.draw_cover(&mut pixmap, state);
        self.draw_now_playing(&mut pixmap, state);
        self.draw_controls(&mut pixmap, state);
        fill_rect(&mut pixmap, 0.0, DIVIDER_Y, WINDOW_W as f32, 1.0, DIVIDER);
        self.draw_tabs(&mut pixmap, state);
        if state.equalizer_open {
            self.draw_equalizer(&mut pixmap, state);
        } else {
            self.draw_station_list(&mut pixmap, state);
        }
        if state.quality_menu_open {
            self.draw_quality_menu(&mut pixmap, state);
        }
        self.draw_update_banner(&mut pixmap, state);
        Ok(pixmap)
    }

    fn draw_window_chrome(&self, pixmap: &mut Pixmap) {
        fill_rect(pixmap, 0.0, 0.0, WINDOW_W as f32, WINDOW_H as f32, BG);
        stroke_rect(
            pixmap,
            0.5,
            0.5,
            WINDOW_W as f32 - 1.0,
            WINDOW_H as f32 - 1.0,
            DIVIDER,
            1.0,
        );
    }

    fn draw_cover(&self, pixmap: &mut Pixmap, state: &AppState) {
        let (x, y, w, h) = COVER_RECT;
        let station_index = state
            .selected
            .unwrap_or(state.last_station)
            .min(STATIONS.len() - 1);
        let cover = if state.selected.is_some() {
            self.cover_cache.1.as_ref()
        } else {
            None
        };
        if let Some(image) = cover {
            draw_pixmap_fill(pixmap, image, x, y, w, h);
        } else if is_new_year_event() {
            if let Some(logo) = self.seasonal_logo.as_ref() {
                draw_pixmap_fill(pixmap, logo, x, y, w, h);
            }
        } else if let Some(logo) = self.station_logos_light[station_index].as_ref() {
            draw_pixmap_fit(pixmap, logo, x + 12.0, y + 12.0, w - 24.0, h - 24.0);
        }
        stroke_rect(
            pixmap,
            x - 0.5,
            y - 0.5,
            w + 1.0,
            h + 1.0,
            CONTROL_LINE,
            1.0,
        );
    }

    fn draw_now_playing(&self, pixmap: &mut Pixmap, state: &AppState) {
        let (title, meta, meta_color) = if let Some(index) = state.selected {
            let station = &STATIONS[index];
            if let Some(track) = &state.track {
                (
                    if track.title.trim().is_empty() {
                        station.name.to_string()
                    } else {
                        track.title.clone()
                    },
                    track.display_artist(index),
                    TEXT_SUB,
                )
            } else if let Some(error) = &state.error {
                (station.name.to_string(), error.clone(), AMBER)
            } else {
                (
                    station.name.to_string(),
                    "Подключение к эфиру…".to_string(),
                    TEXT_SUB,
                )
            }
        } else {
            (
                "Эфир остановлен".to_string(),
                "Выберите радиостанцию ниже".to_string(),
                TEXT_SUB,
            )
        };

        let close_hover = state.hover == Some(UiHit::Close);
        if close_hover {
            fill_rect(
                pixmap,
                CLOSE_HIT.0,
                CLOSE_HIT.1,
                CLOSE_HIT.2,
                CLOSE_HIT.3,
                HOVER_BG,
            );
        }
        let close_color = if close_hover { TEXT } else { TEXT_SUB };
        let cx = CLOSE_HIT.0 + CLOSE_HIT.2 / 2.0;
        let cy = CLOSE_HIT.1 + CLOSE_HIT.3 / 2.0;
        stroke_line(
            pixmap,
            cx - 4.0,
            cy - 4.0,
            cx + 4.0,
            cy + 4.0,
            close_color,
            1.4,
        );
        stroke_line(
            pixmap,
            cx + 4.0,
            cy - 4.0,
            cx - 4.0,
            cy + 4.0,
            close_color,
            1.4,
        );

        let title_right = CLOSE_HIT.0 - 8.0;
        let title_lines = wrap_text(
            &self.fonts.light,
            TITLE_SIZE,
            &title,
            (title_right - INFO_X).max(40.0),
            2,
        );
        for (line_index, line) in title_lines.iter().enumerate() {
            draw_text(
                pixmap,
                &self.fonts.light,
                TITLE_SIZE,
                INFO_X,
                TITLE_Y + line_index as f32 * TITLE_LINE_STEP,
                line,
                TEXT,
            );
        }

        let quality = state.active_quality();
        let multiple = state.active_qualities().len() > 1;
        let quality_active = state.quality_menu_open || state.hover == Some(UiHit::Quality);
        let quality_color = if quality_active { ACCENT } else { TEXT_SUB };
        let label = quality.label.to_string();
        let chevron_w = if multiple { 11.0 } else { 0.0 };
        let quality_right = QUALITY_RIGHT - chevron_w;
        draw_text_right(
            pixmap,
            &self.fonts.regular,
            QUALITY_SIZE,
            quality_right,
            META_Y + 1.5,
            &label,
            quality_color,
        );
        if multiple {
            let cx = QUALITY_RIGHT - 5.0;
            let cy = META_Y + 8.0;
            draw_down_chevron(pixmap, cx, cy, quality_color);
        }

        let label_w = text_width(&self.fonts.regular, QUALITY_SIZE, &label);
        let meta_max_w = (quality_right - label_w - 10.0 - INFO_X).max(30.0);
        let meta = truncate_text(&self.fonts.regular, META_SIZE, &meta, meta_max_w);
        draw_text(
            pixmap,
            &self.fonts.regular,
            META_SIZE,
            INFO_X,
            META_Y,
            &meta,
            meta_color,
        );
    }

    fn draw_controls(&self, pixmap: &mut Pixmap, state: &AppState) {
        let playing = state.selected.is_some() && !state.paused;

        let play_hover = state.hover == Some(UiHit::PlayPause);
        let play_border = if playing {
            if play_hover {
                TEXT_SUB
            } else {
                ACCENT
            }
        } else if play_hover {
            TEXT_SUB
        } else {
            CONTROL_LINE
        };
        draw_square_button(pixmap, PLAY_HIT, playing, play_border);
        let play_icon = if playing { ON_ACCENT } else { TEXT };
        let play_cx = PLAY_HIT.0 + PLAY_HIT.2 / 2.0;
        let play_cy = PLAY_HIT.1 + PLAY_HIT.3 / 2.0;
        if playing {
            draw_pause_icon(pixmap, play_cx, play_cy, play_icon);
        } else {
            draw_play_icon(pixmap, play_cx, play_cy, play_icon);
        }

        for (rect, forward, hover) in [
            (PREV_HIT, false, state.hover == Some(UiHit::PrevStation)),
            (NEXT_HIT, true, state.hover == Some(UiHit::NextStation)),
        ] {
            let border = if hover { TEXT_SUB } else { CONTROL_LINE };
            draw_square_button(pixmap, rect, false, border);
            draw_skip_icon(
                pixmap,
                rect.0 + rect.2 / 2.0,
                rect.1 + rect.3 / 2.0,
                forward,
                if hover { TEXT } else { TEXT_SUB },
            );
        }

        let mute_hover = state.hover == Some(UiHit::VolumeMute);
        let mute_border = if state.muted {
            ACCENT
        } else if mute_hover {
            TEXT_SUB
        } else {
            CONTROL_LINE
        };
        draw_square_button(pixmap, MUTE_HIT, false, mute_border);
        let mute_color = if state.muted {
            ACCENT
        } else if mute_hover {
            TEXT
        } else {
            TEXT_SUB
        };
        draw_mute_icon(
            pixmap,
            MUTE_HIT.0 + MUTE_HIT.2 / 2.0,
            MUTE_HIT.1 + MUTE_HIT.3 / 2.0,
            state.muted,
            mute_color,
        );

        let hovered_slider = matches!(
            state.hover,
            Some(UiHit::VolumeSlider) | Some(UiHit::VolumeMute)
        ) || state.dragging_volume;
        let left = VOLUME_TRACK_LEFT;
        let right = VOLUME_TRACK_RIGHT;
        let width = right - left;
        fill_rect(pixmap, left, VOLUME_TRACK_Y, width, VOLUME_TRACK_H, TRACK);
        let fraction = state.effective_volume() as f32 / VOLUME_MAX as f32;
        let filled = width * fraction;
        if filled > 0.0 {
            fill_rect(pixmap, left, VOLUME_TRACK_Y, filled, VOLUME_TRACK_H, ACCENT);
        }
        let thumb_x = (left + filled - VOLUME_THUMB_SIZE / 2.0).clamp(
            left - VOLUME_THUMB_SIZE / 2.0,
            right - VOLUME_THUMB_SIZE / 2.0,
        );
        let thumb_y = VOLUME_TRACK_Y + VOLUME_TRACK_H / 2.0 - VOLUME_THUMB_SIZE / 2.0;
        fill_rect(
            pixmap,
            thumb_x,
            thumb_y,
            VOLUME_THUMB_SIZE,
            VOLUME_THUMB_SIZE,
            TEXT,
        );
        if hovered_slider {
            stroke_rect(
                pixmap,
                thumb_x + 0.5,
                thumb_y + 0.5,
                VOLUME_THUMB_SIZE - 1.0,
                VOLUME_THUMB_SIZE - 1.0,
                ACCENT,
                1.0,
            );
        }
    }

    fn draw_tabs(&self, pixmap: &mut Pixmap, state: &AppState) {
        let stations_hover = state.hover == Some(UiHit::StationsTab);
        let eq_hover = state.hover == Some(UiHit::EqualizerTab);
        let stations_font = if state.equalizer_open {
            &self.fonts.regular
        } else {
            &self.fonts.semibold
        };
        let eq_font = if state.equalizer_open {
            &self.fonts.semibold
        } else {
            &self.fonts.regular
        };
        let stations_color = if !state.equalizer_open || stations_hover {
            TEXT
        } else {
            TEXT_SUB
        };
        let eq_color = if state.equalizer_open || eq_hover {
            TEXT
        } else {
            TEXT_SUB
        };

        let stations_x = 16.0;
        draw_text(
            pixmap,
            stations_font,
            13.0,
            stations_x,
            TAB_TEXT_Y,
            "Станции",
            stations_color,
        );
        let stations_w = text_width(stations_font, 13.0, "Станции");
        if !state.equalizer_open {
            fill_rect(pixmap, stations_x, TAB_UNDERLINE_Y, stations_w, 2.0, ACCENT);
        }

        let eq_x = stations_x + stations_w + 22.0;
        draw_text(
            pixmap,
            eq_font,
            13.0,
            eq_x,
            TAB_TEXT_Y,
            "Эквалайзер",
            eq_color,
        );
        let eq_w = text_width(eq_font, 13.0, "Эквалайзер");
        if state.equalizer_open {
            fill_rect(pixmap, eq_x, TAB_UNDERLINE_Y, eq_w, 2.0, ACCENT);
        }

        if state.equalizer_open {
            let power_hover = state.hover == Some(UiHit::EqualizerPower);
            if power_hover {
                fill_rect(
                    pixmap,
                    POWER_HIT.0,
                    POWER_HIT.1,
                    POWER_HIT.2,
                    POWER_HIT.3,
                    HOVER_BG,
                );
            }
            let switch_x = POWER_HIT.0 + 2.0;
            let switch_y = TAB_TEXT_Y + 2.0;
            let switch_w = 28.0;
            let switch_h = 14.0;
            if state.equalizer.enabled {
                fill_rect(pixmap, switch_x, switch_y, switch_w, switch_h, ACCENT);
            } else {
                stroke_rect(
                    pixmap,
                    switch_x + 0.5,
                    switch_y + 0.5,
                    switch_w - 1.0,
                    switch_h - 1.0,
                    CONTROL_LINE,
                    1.0,
                );
            }
            let knob_x = if state.equalizer.enabled {
                switch_x + switch_w - 12.0
            } else {
                switch_x + 2.0
            };
            fill_rect(
                pixmap,
                knob_x,
                switch_y + 2.0,
                10.0,
                10.0,
                if state.equalizer.enabled {
                    ON_ACCENT
                } else {
                    TEXT_SUB
                },
            );
            draw_text(
                pixmap,
                &self.fonts.regular,
                11.5,
                switch_x + switch_w + 6.0,
                TAB_TEXT_Y + 1.0,
                if state.equalizer.enabled {
                    "Вкл"
                } else {
                    "Выкл"
                },
                if state.equalizer.enabled || power_hover {
                    TEXT
                } else {
                    TEXT_SUB
                },
            );

            let reset_hover = state.hover == Some(UiHit::EqualizerReset);
            if reset_hover {
                fill_rect(
                    pixmap,
                    RESET_HIT.0,
                    RESET_HIT.1,
                    RESET_HIT.2,
                    RESET_HIT.3,
                    HOVER_BG,
                );
            }
            draw_text_right(
                pixmap,
                &self.fonts.regular,
                12.0,
                WINDOW_W as f32 - MARGIN,
                TAB_TEXT_Y + 1.0,
                "Сброс",
                if reset_hover { TEXT } else { TEXT_SUB },
            );
        } else {
            let prev_color = if state.hover == Some(UiHit::PrevStation) {
                TEXT
            } else {
                TEXT_SUB
            };
            let next_color = if state.hover == Some(UiHit::NextStation) {
                TEXT
            } else {
                TEXT_SUB
            };
            draw_chevron(
                pixmap,
                PREV_CHEVRON_HIT.0 + PREV_CHEVRON_HIT.2 / 2.0,
                PREV_CHEVRON_HIT.1 + PREV_CHEVRON_HIT.3 / 2.0,
                true,
                prev_color,
            );
            draw_chevron(
                pixmap,
                NEXT_CHEVRON_HIT.0 + NEXT_CHEVRON_HIT.2 / 2.0,
                NEXT_CHEVRON_HIT.1 + NEXT_CHEVRON_HIT.3 / 2.0,
                false,
                next_color,
            );
        }
    }

    fn draw_station_list(&self, pixmap: &mut Pixmap, state: &AppState) {
        for (index, station) in STATIONS.iter().enumerate() {
            let rect = station_row_rect(index);
            let active = state.selected == Some(index);
            let hovered = state.hover == Some(UiHit::Station(index));
            let available = !station.qualities.is_empty();

            let (name_color, meta_color, name_font) = if active {
                fill_rect(pixmap, rect.0, rect.1, rect.2, rect.3, ACCENT);
                (ON_ACCENT, ACCENT_META, &self.fonts.semibold)
            } else {
                if hovered {
                    fill_rect(pixmap, rect.0, rect.1, rect.2, rect.3, HOVER_BG);
                }
                if available {
                    (TEXT, TEXT_MUTED, &self.fonts.regular)
                } else {
                    (TEXT_UNAVAILABLE, TEXT_UNAVAILABLE, &self.fonts.regular)
                }
            };

            let logo_x = rect.0 + 14.0;
            let logo_y = rect.1 + (rect.3 - STATION_LOGO_SIZE) / 2.0;
            let logo = if active {
                self.station_logos_dark[index].as_ref()
            } else {
                self.station_logos_light[index].as_ref()
            };
            if let Some(logo) = logo {
                draw_pixmap_fit(
                    pixmap,
                    logo,
                    logo_x,
                    logo_y,
                    STATION_LOGO_SIZE,
                    STATION_LOGO_SIZE,
                );
            }
            let left_x = logo_x + STATION_LOGO_SIZE + 12.0;
            let right_x = rect.0 + rect.2 - 14.0;
            let meta_w = text_width(&self.fonts.regular, 12.0, station.subtitle);
            let name_max_w = (right_x - meta_w - 12.0 - left_x).max(40.0);
            let name = truncate_text(name_font, 15.0, station.name, name_max_w);
            draw_text(
                pixmap,
                name_font,
                15.0,
                left_x,
                rect.1 + 18.0,
                &name,
                name_color,
            );
            draw_text_right(
                pixmap,
                &self.fonts.regular,
                12.0,
                right_x,
                rect.1 + 21.0,
                station.subtitle,
                meta_color,
            );
        }

        let hint = truncate_text(
            &self.fonts.regular,
            HINT_FONT,
            "Пробел — пауза · M — mute · 1/2 — станции · Q — качество",
            WINDOW_W as f32 - MARGIN * 2.0,
        );
        draw_text(
            pixmap,
            &self.fonts.regular,
            HINT_FONT,
            MARGIN,
            HINT_Y,
            &hint,
            TEXT_SUB,
        );
    }

    fn draw_equalizer(&self, pixmap: &mut Pixmap, state: &AppState) {
        let settings_ready = state.equalizer.normalized();
        let enabled = settings_ready.enabled;
        let active_color = if enabled { ACCENT } else { CONTROL_LINE };

        for (index, preset) in EQ_PRESETS.iter().enumerate() {
            let Some(rect) = preset_button_rect(index) else {
                continue;
            };
            let selected = settings_ready.preset == preset.name;
            let hovered = state.hover == Some(UiHit::Preset(index));
            if selected {
                fill_rect(pixmap, rect.0, rect.1, rect.2, rect.3, ACCENT);
            } else {
                if hovered {
                    fill_rect(pixmap, rect.0, rect.1, rect.2, rect.3, HOVER_BG);
                }
                stroke_rect(
                    pixmap,
                    rect.0 + 0.5,
                    rect.1 + 0.5,
                    rect.2 - 1.0,
                    rect.3 - 1.0,
                    if hovered { HOVER_BORDER } else { DIVIDER },
                    1.0,
                );
            }
            let color = if selected {
                ON_ACCENT
            } else if hovered {
                TEXT
            } else {
                TEXT_SUB
            };
            let font = if selected {
                &self.fonts.semibold
            } else {
                &self.fonts.regular
            };
            let label = truncate_text(font, PRESET_FONT, preset.name, rect.2 - 12.0);
            draw_text_center(
                pixmap,
                font,
                PRESET_FONT,
                rect.0 + rect.2 / 2.0,
                rect.1 + 4.0,
                &label,
                color,
            );
        }

        for (index, label) in EQ_BAND_LABELS.iter().enumerate() {
            let center_x = EQ_AREA_X + (index as f32 + 0.5) * EQ_COL_W;
            let gain = settings_ready.gains.get(index).copied().unwrap_or(0.0);
            let fraction = ((gain - EQ_MIN_DB) / (EQ_MAX_DB - EQ_MIN_DB)).clamp(0.0, 1.0);
            let value_y = EQ_TRACK_BOTTOM - fraction * (EQ_TRACK_BOTTOM - EQ_TRACK_TOP);
            let zero_y = EQ_TRACK_BOTTOM
                - ((0.0 - EQ_MIN_DB) / (EQ_MAX_DB - EQ_MIN_DB)) * (EQ_TRACK_BOTTOM - EQ_TRACK_TOP);

            let hovered = state.hover == Some(UiHit::EqBand(index))
                || state.eq_drag == Some(EqDrag::Band(index));
            let value_color = if enabled || hovered { TEXT } else { TEXT_SUB };
            draw_text_center(
                pixmap,
                &self.fonts.regular,
                EQ_VALUE_FONT,
                center_x,
                EQ_DB_LABEL_Y,
                &format_db(gain),
                value_color,
            );

            fill_rect(
                pixmap,
                center_x - 1.0,
                EQ_TRACK_TOP,
                2.0,
                EQ_TRACK_BOTTOM - EQ_TRACK_TOP,
                TRACK,
            );
            let top = value_y.min(zero_y);
            let bottom = value_y.max(zero_y);
            if bottom - top > 0.5 {
                fill_rect(pixmap, center_x - 1.0, top, 2.0, bottom - top, active_color);
            }
            let thumb_x = center_x - EQ_THUMB_SIZE / 2.0;
            let thumb_y = value_y - EQ_THUMB_SIZE / 2.0;
            fill_rect(
                pixmap,
                thumb_x,
                thumb_y,
                EQ_THUMB_SIZE,
                EQ_THUMB_SIZE,
                if enabled || hovered { TEXT } else { TEXT_SUB },
            );
            if hovered {
                stroke_rect(
                    pixmap,
                    thumb_x + 0.5,
                    thumb_y + 0.5,
                    EQ_THUMB_SIZE - 1.0,
                    EQ_THUMB_SIZE - 1.0,
                    ACCENT,
                    1.0,
                );
            }
            draw_text_center(
                pixmap,
                &self.fonts.regular,
                10.0,
                center_x,
                EQ_BAND_LABEL_Y,
                label,
                if hovered { TEXT } else { TEXT_SUB },
            );
        }

        let preamp_hover =
            state.hover == Some(UiHit::EqPreamp) || state.eq_drag == Some(EqDrag::Preamp);
        draw_text(
            pixmap,
            &self.fonts.regular,
            11.0,
            MARGIN,
            EQ_PREAMP_LABEL_Y,
            "Предусилитель",
            if preamp_hover { TEXT } else { TEXT_SUB },
        );
        let preamp = settings_ready.preamp_db;
        let preamp_fraction =
            ((preamp - EQ_PREAMP_MIN_DB) / (EQ_PREAMP_MAX_DB - EQ_PREAMP_MIN_DB)).clamp(0.0, 1.0);
        let width = EQ_PREAMP_TRACK_RIGHT - EQ_PREAMP_TRACK_LEFT;
        fill_rect(
            pixmap,
            EQ_PREAMP_TRACK_LEFT,
            EQ_PREAMP_TRACK_Y,
            width,
            2.0,
            TRACK,
        );
        let filled = width * preamp_fraction;
        if filled > 0.0 {
            fill_rect(
                pixmap,
                EQ_PREAMP_TRACK_LEFT,
                EQ_PREAMP_TRACK_Y,
                filled,
                2.0,
                active_color,
            );
        }
        let thumb_x = (EQ_PREAMP_TRACK_LEFT + filled - EQ_THUMB_SIZE / 2.0).clamp(
            EQ_PREAMP_TRACK_LEFT - EQ_THUMB_SIZE / 2.0,
            EQ_PREAMP_TRACK_RIGHT - EQ_THUMB_SIZE / 2.0,
        );
        let thumb_y = EQ_PREAMP_TRACK_Y + 1.0 - EQ_THUMB_SIZE / 2.0;
        fill_rect(pixmap, thumb_x, thumb_y, EQ_THUMB_SIZE, EQ_THUMB_SIZE, TEXT);
        if preamp_hover {
            stroke_rect(
                pixmap,
                thumb_x + 0.5,
                thumb_y + 0.5,
                EQ_THUMB_SIZE - 1.0,
                EQ_THUMB_SIZE - 1.0,
                ACCENT,
                1.0,
            );
        }
        draw_text_right(
            pixmap,
            &self.fonts.regular,
            11.0,
            WINDOW_W as f32 - MARGIN,
            EQ_PREAMP_LABEL_Y,
            &format_db(preamp),
            TEXT,
        );
    }

    fn draw_update_banner(&self, pixmap: &mut Pixmap, state: &AppState) {
        if !state.update.banner_visible() {
            return;
        }
        let Some(text) = state.update.status.banner_text() else {
            return;
        };
        let accent = match &state.update.status {
            UpdateStatus::Available(_)
            | UpdateStatus::Downloading { .. }
            | UpdateStatus::ReadyToRestart { .. } => ACCENT,
            UpdateStatus::Error(_) => AMBER,
            UpdateStatus::Idle | UpdateStatus::Checking | UpdateStatus::UpToDate { .. } => {
                CONTROL_LINE
            }
        };
        fill_rect(
            pixmap,
            1.0,
            UPDATE_BANNER_Y,
            WINDOW_W as f32 - 2.0,
            UPDATE_BANNER_H - 1.0,
            HOVER_BG,
        );
        fill_rect(
            pixmap,
            1.0,
            UPDATE_BANNER_Y,
            WINDOW_W as f32 - 2.0,
            2.0,
            accent,
        );

        let action = state.update.action_label();
        let text_right = if action.is_some() {
            UPDATE_ACTION_HIT.0 - 8.0
        } else {
            UPDATE_DISMISS_HIT.0 - 8.0
        };
        let max_w = (text_right - MARGIN).max(40.0);
        let text_color = if matches!(state.update.status, UpdateStatus::Error(_)) {
            AMBER
        } else {
            TEXT
        };
        let lines = wrap_text(&self.fonts.regular, 11.0, &text, max_w, 2);
        for (index, line) in lines.iter().enumerate() {
            draw_text(
                pixmap,
                &self.fonts.regular,
                11.0,
                MARGIN,
                UPDATE_BANNER_TEXT_Y + index as f32 * UPDATE_BANNER_LINE_STEP,
                line,
                text_color,
            );
        }

        if let Some(fraction) = state.update.status.progress_fraction() {
            let bar_x = MARGIN;
            let bar_w = WINDOW_W as f32 - MARGIN * 2.0;
            let bar_y = UPDATE_BANNER_Y + UPDATE_BANNER_H - 8.0;
            fill_rect(pixmap, bar_x, bar_y, bar_w, 3.0, TRACK);
            let filled = bar_w * fraction.clamp(0.0, 1.0);
            if filled > 0.0 {
                fill_rect(pixmap, bar_x, bar_y, filled, 3.0, ACCENT);
            }
        }

        if let Some(label) = action {
            let hovered = state.hover == Some(UiHit::UpdateAction);
            fill_rect(
                pixmap,
                UPDATE_ACTION_HIT.0,
                UPDATE_ACTION_HIT.1,
                UPDATE_ACTION_HIT.2,
                UPDATE_ACTION_HIT.3,
                if hovered { AMBER } else { ACCENT },
            );
            draw_text_center(
                pixmap,
                &self.fonts.semibold,
                11.5,
                UPDATE_ACTION_HIT.0 + UPDATE_ACTION_HIT.2 / 2.0,
                UPDATE_ACTION_HIT.1 + 7.0,
                label,
                ON_ACCENT,
            );
        }

        let dismiss_hover = state.hover == Some(UiHit::UpdateDismiss);
        if dismiss_hover {
            fill_rect(
                pixmap,
                UPDATE_DISMISS_HIT.0,
                UPDATE_DISMISS_HIT.1,
                UPDATE_DISMISS_HIT.2,
                UPDATE_DISMISS_HIT.3,
                DIVIDER,
            );
        }
        let cx = UPDATE_DISMISS_HIT.0 + UPDATE_DISMISS_HIT.2 / 2.0;
        let cy = UPDATE_DISMISS_HIT.1 + UPDATE_DISMISS_HIT.3 / 2.0;
        let dismiss_color = if dismiss_hover { TEXT } else { TEXT_SUB };
        stroke_line(
            pixmap,
            cx - 3.5,
            cy - 3.5,
            cx + 3.5,
            cy + 3.5,
            dismiss_color,
            1.4,
        );
        stroke_line(
            pixmap,
            cx + 3.5,
            cy - 3.5,
            cx - 3.5,
            cy + 3.5,
            dismiss_color,
            1.4,
        );
    }

    fn draw_quality_menu(&self, pixmap: &mut Pixmap, state: &AppState) {
        let qualities = state.active_qualities();
        if qualities.is_empty() {
            return;
        }
        let rect = quality_menu_rect(qualities.len());
        fill_rect(pixmap, rect.0, rect.1, rect.2, rect.3, BG);
        stroke_rect(
            pixmap,
            rect.0 + 0.5,
            rect.1 + 0.5,
            rect.2 - 1.0,
            rect.3 - 1.0,
            CONTROL_LINE,
            1.0,
        );
        let active_quality = state.active_quality();
        for (index, option) in qualities.iter().enumerate() {
            let cell_x = rect.0 + MENU_PAD + index as f32 * MENU_OPTION_W;
            let cell_y = rect.1 + MENU_PAD;
            let hovered = matches!(state.hover, Some(UiHit::QualityOption(i)) if i == index);
            let checked = option.id == active_quality.id;
            if checked {
                fill_rect(pixmap, cell_x, cell_y, MENU_OPTION_W, MENU_OPTION_H, ACCENT);
            } else if hovered {
                fill_rect(
                    pixmap,
                    cell_x,
                    cell_y,
                    MENU_OPTION_W,
                    MENU_OPTION_H,
                    HOVER_BG,
                );
                stroke_rect(
                    pixmap,
                    cell_x + 0.5,
                    cell_y + 0.5,
                    MENU_OPTION_W - 1.0,
                    MENU_OPTION_H - 1.0,
                    HOVER_BORDER,
                    1.0,
                );
            }
            let text_color = if checked {
                ON_ACCENT
            } else if hovered {
                TEXT
            } else {
                TEXT_SUB
            };
            let font = if checked {
                &self.fonts.semibold
            } else {
                &self.fonts.regular
            };
            draw_text(
                pixmap,
                font,
                MENU_FONT,
                cell_x + 6.0,
                cell_y + 3.0,
                option.label,
                text_color,
            );
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    use crate::equalizer::EqualizerSettings;

    fn state(quality: &str) -> AppState {
        AppState::new(100, quality.to_string())
    }

    #[test]
    fn hit_boxes_match_flat_layout() {
        let mut st = state("320");
        assert_eq!(hit_at(330.0, 20.0, &st), Some(UiHit::Close));
        assert_eq!(hit_at(33.0, 131.0, &st), Some(UiHit::PlayPause));
        assert_eq!(hit_at(71.0, 131.0, &st), Some(UiHit::PrevStation));
        assert_eq!(hit_at(109.0, 131.0, &st), Some(UiHit::NextStation));
        assert_eq!(hit_at(147.0, 131.0, &st), Some(UiHit::VolumeMute));
        assert_eq!(hit_at(250.0, 80.0, &st), Some(UiHit::Quality));
        assert_eq!(hit_at(250.0, 131.0, &st), Some(UiHit::VolumeSlider));
        assert_eq!(hit_at(40.0, 178.0, &st), Some(UiHit::StationsTab));
        assert_eq!(hit_at(120.0, 178.0, &st), Some(UiHit::EqualizerTab));
        assert_eq!(hit_at(300.0, 178.0, &st), Some(UiHit::PrevStation));
        assert_eq!(hit_at(330.0, 178.0, &st), Some(UiHit::NextStation));
        assert_eq!(hit_at(100.0, 228.0, &st), Some(UiHit::Station(0)));
        assert_eq!(hit_at(100.0, 290.0, &st), Some(UiHit::Station(1)));

        st.equalizer_open = true;
        assert_eq!(hit_at(250.0, 178.0, &st), Some(UiHit::EqualizerPower));
        assert_eq!(hit_at(330.0, 178.0, &st), Some(UiHit::EqualizerReset));
        let cell = preset_button_rect(1).unwrap();
        assert_eq!(
            hit_at(cell.0 + cell.2 / 2.0, cell.1 + cell.3 / 2.0, &st),
            Some(UiHit::Preset(1))
        );
        assert_eq!(hit_at(30.0, 330.0, &st), Some(UiHit::EqBand(0)));
        assert_eq!(hit_at(200.0, 415.0, &st), Some(UiHit::EqPreamp));
    }

    #[test]
    fn sliders_map_to_expected_ranges() {
        assert_eq!(volume_from_x(VOLUME_TRACK_LEFT), 0);
        assert_eq!(
            volume_from_x((VOLUME_TRACK_LEFT + VOLUME_TRACK_RIGHT) / 2.0),
            50
        );
        assert_eq!(volume_from_x(VOLUME_TRACK_RIGHT), 100);
        assert_eq!(volume_from_x(0.0), 0);
        assert_eq!(volume_from_x(WINDOW_W as f32), 100);

        assert!((eq_band_db_from_y(EQ_TRACK_TOP) - EQ_MAX_DB).abs() < 0.001);
        assert!((eq_band_db_from_y(EQ_TRACK_BOTTOM) - EQ_MIN_DB).abs() < 0.001);
        assert!((eq_preamp_from_x(EQ_PREAMP_TRACK_LEFT) - EQ_PREAMP_MIN_DB).abs() < 0.001);
        assert!((eq_preamp_from_x(EQ_PREAMP_TRACK_RIGHT) - EQ_PREAMP_MAX_DB).abs() < 0.001);
    }

    #[test]
    fn quality_menu_options_are_hit_testable() {
        let mut st = state("128");
        st.selected = Some(0);
        st.quality_menu_open = true;
        let rect = quality_menu_rect(2);
        assert!(rect.1 + rect.3 + MENU_CONTROLS_GAP <= CONTROLS_Y);
        assert!(rect.1 > META_Y + 12.0);
        assert_eq!(
            quality_option_at(rect.0 + MENU_PAD + 10.0, rect.1 + MENU_PAD + 5.0, &st),
            Some(0)
        );
        assert_eq!(
            quality_option_at(
                rect.0 + MENU_PAD + MENU_OPTION_W + 10.0,
                rect.1 + MENU_PAD + 5.0,
                &st
            ),
            Some(1)
        );
        assert_eq!(hit_at(20.0, 360.0, &st), Some(UiHit::DismissMenu));
    }

    #[test]
    fn update_banner_controls_are_hit_testable_and_block_underlying_ui() {
        let mut st = state("320");
        assert!(!st.update.banner_visible());
        st.update.status = UpdateStatus::Available(crate::updater::UpdateInfo {
            version: "0.5.1".to_string(),
            html_url: String::new(),
            asset_name: "radio-medved-widget-linux-x86_64".to_string(),
            asset_url: String::new(),
            sha256: "a".repeat(64),
        });
        assert_eq!(hit_at(250.0, 405.0, &st), Some(UiHit::UpdateAction));
        assert_eq!(hit_at(332.0, 405.0, &st), Some(UiHit::UpdateDismiss));
        assert_eq!(hit_at(100.0, 405.0, &st), Some(UiHit::UpdateBanner));
        st.equalizer_open = true;
        assert_eq!(hit_at(200.0, 415.0, &st), Some(UiHit::UpdateBanner));
        st.update.dismissed = true;
        assert_eq!(hit_at(200.0, 415.0, &st), Some(UiHit::EqPreamp));

        st.update.dismissed = false;
        st.update.status = UpdateStatus::Downloading {
            version: "0.5.1".to_string(),
            downloaded: 50,
            total: Some(100),
        };
        assert_eq!(hit_at(250.0, 405.0, &st), Some(UiHit::UpdateBanner));
        assert_eq!(hit_at(332.0, 405.0, &st), Some(UiHit::UpdateDismiss));
    }

    #[test]
    fn update_banner_renders_opaque_status_and_progress() {
        let mut renderer = Renderer::new().unwrap();
        let mut st = state("320");
        st.update.status = UpdateStatus::Downloading {
            version: "0.5.1".to_string(),
            downloaded: 50,
            total: Some(100),
        };
        let frame = renderer.render(&st).unwrap();
        assert!(
            frame.as_chunks::<4>().0.iter().all(|px| px[3] == 255),
            "update banner must stay opaque"
        );
        let pixel = |x: f32, y: f32| {
            let idx = ((y as usize) * WINDOW_W as usize + x as usize) * 4;
            [frame[idx], frame[idx + 1], frame[idx + 2]]
        };
        assert_eq!(pixel(100.0, UPDATE_BANNER_Y + 1.0), ACCENT[..3]);
        let bar_y = UPDATE_BANNER_Y + UPDATE_BANNER_H - 7.0;
        assert_eq!(pixel(100.0, bar_y), ACCENT[..3]);
        assert_eq!(pixel(300.0, bar_y), TRACK[..3]);
    }

    #[test]
    fn preset_grid_has_all_presets() {
        let mut st = state("320");
        st.equalizer_open = true;
        for index in 0..EQ_PRESETS.len() {
            let cell = preset_button_rect(index).unwrap();
            assert!(cell.0 >= 0.0 && cell.0 + cell.2 <= WINDOW_W as f32);
            assert!(cell.1 >= 0.0 && cell.1 + cell.3 <= WINDOW_H as f32);
            assert_eq!(preset_at(cell.0 + 4.0, cell.1 + 4.0), Some(index));
            assert_eq!(
                hit_at(cell.0 + 4.0, cell.1 + 4.0, &st),
                Some(UiHit::Preset(index))
            );
        }
        assert_eq!(preset_at(10.0, 10.0), None);
        assert!(EQ_PREAMP_HIT.1 + EQ_PREAMP_HIT.3 <= WINDOW_H as f32);
        assert!(EQ_BAND_HIT_Y + EQ_BAND_HIT_H <= EQ_PREAMP_HIT.1);
    }

    #[test]
    fn equalizer_db_formatting_hides_plus_zero() {
        assert_eq!(format_db(0.0), "0.0");
        assert_eq!(format_db(-0.01), "0.0");
        assert_eq!(format_db(7.0), "+7.0");
        assert_eq!(format_db(-2.0), "-2.0");
    }

    #[test]
    fn render_produces_flat_vertical_window() {
        let mut renderer = Renderer::new().unwrap();
        let mut st = state("320");
        st.selected = Some(0);
        let frame = renderer.render(&st).unwrap();
        assert_eq!(frame.len(), WINDOW_W as usize * WINDOW_H as usize * 4);
        let bright = frame
            .as_chunks::<4>()
            .0
            .iter()
            .filter(|px| px[0] > 140 && px[1] > 140 && px[2] > 140)
            .count();
        assert!(
            bright > 500,
            "rendered frame should contain text/icon pixels: {bright}"
        );
        assert!(frame[0] > 10 || frame[1] > 10 || frame[2] > 10);
    }

    #[test]
    fn station_states_are_visually_distinct() {
        let mut renderer = Renderer::new().unwrap();
        let mut st = state("320");
        st.selected = Some(0);
        st.hover = Some(UiHit::Station(1));
        let frame = renderer.render(&st).unwrap();
        let pixel = |x: f32, y: f32| {
            let idx = ((y as usize) * WINDOW_W as usize + x as usize) * 4;
            [frame[idx], frame[idx + 1], frame[idx + 2], frame[idx + 3]]
        };
        let active = station_row_rect(0);
        let hovered = station_row_rect(1);
        for x in [active.0, active.0 + 2.0, active.0 + 200.0] {
            assert_eq!(pixel(x, active.1 + 10.0), ACCENT);
        }
        for x in [hovered.0, hovered.0 + 2.0, hovered.0 + 200.0] {
            assert_eq!(pixel(x, hovered.1 + 10.0), HOVER_BG);
        }
    }

    #[test]
    fn rendered_frames_stay_opaque_with_station_logos() {
        let mut renderer = Renderer::new().unwrap();
        let mut stations = state("320");
        stations.selected = Some(0);
        stations.hover = Some(UiHit::Station(1));
        let mut equalizer = state("320");
        equalizer.selected = Some(1);
        equalizer.equalizer = EqualizerSettings::preset("Bass Boost");
        equalizer.equalizer_open = true;
        for frame in [
            renderer.render(&stations).unwrap(),
            renderer.render(&equalizer).unwrap(),
        ] {
            assert!(
                frame.as_chunks::<4>().0.iter().all(|px| px[3] == 255),
                "transparent station logos must composite over the flat background"
            );
        }
    }

    #[test]
    fn render_png_is_valid_image_for_stations_and_equalizer() {
        let mut renderer = Renderer::new().unwrap();
        let mut st = state("320");
        st.selected = Some(1);
        st.quality_menu_open = true;
        let png = renderer.render_png(&st).unwrap();
        assert_eq!(&png[..8], b"\x89PNG\r\n\x1a\n");

        st.quality_menu_open = false;
        st.equalizer_open = true;
        st.equalizer = EqualizerSettings::preset("Bass Boost");
        let eq_png = renderer.render_png(&st).unwrap();
        assert_eq!(&eq_png[..8], b"\x89PNG\r\n\x1a\n");
        let pixmap = Pixmap::decode_png(&eq_png).unwrap();
        assert_eq!(pixmap.width(), WINDOW_W as u32);
        assert_eq!(pixmap.height(), WINDOW_H as u32);
    }
}

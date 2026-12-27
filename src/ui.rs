//! Window layout, hit testing, vector drawing and rasterization using
//! `tiny-skia` and embedded Noto Sans fonts.
//!
//! Desktop UI follows a strict Windows 10 Fluent / flat specification:
//! one-column vertical widget, square corners, no shadows or gradients,
//! 1 px dividers and outlines, a thin volume slider and a compact station
//! list with normal / hover / active states.

use ab_glyph::{point as ag_point, Font, FontVec, PxScale, ScaleFont};
use tiny_skia::{Color, FillRule, Paint, PathBuilder, Pixmap, PixmapPaint, Stroke, Transform};

use crate::model::{is_new_year_event, AppState, UiHit, STATIONS, VOLUME_MAX, WINDOW_H, WINDOW_W};

// ---------------------------------------------------------------------------
// Layout
// ---------------------------------------------------------------------------

const MARGIN: f32 = 16.0;

const TITLE_Y: f32 = 12.0;
const TITLE_SIZE: f32 = 28.0;
const META_Y: f32 = 54.0;
const META_SIZE: f32 = 13.0;

const CONTROLS_Y: f32 = 84.0;
const BUTTON_SIZE: f32 = 34.0;
const BUTTON_GAP: f32 = 4.0;
const BUTTON_STEP: f32 = BUTTON_SIZE + BUTTON_GAP;
const PLAY_HIT: (f32, f32, f32, f32) =
    (MARGIN, CONTROLS_Y, BUTTON_SIZE, BUTTON_SIZE);
const PREV_HIT: (f32, f32, f32, f32) =
    (MARGIN + BUTTON_STEP, CONTROLS_Y, BUTTON_SIZE, BUTTON_SIZE);
const NEXT_HIT: (f32, f32, f32, f32) =
    (MARGIN + 2.0 * BUTTON_STEP, CONTROLS_Y, BUTTON_SIZE, BUTTON_SIZE);
const MUTE_HIT: (f32, f32, f32, f32) =
    (MARGIN + 3.0 * BUTTON_STEP, CONTROLS_Y, BUTTON_SIZE, BUTTON_SIZE);

const VOLUME_TRACK_LEFT: f32 = 178.0;
const VOLUME_TRACK_RIGHT: f32 = 344.0;
const VOLUME_TRACK_Y: f32 = 100.0;
const VOLUME_TRACK_H: f32 = 2.0;
const VOLUME_THUMB_SIZE: f32 = 10.0;
const VOLUME_SLIDER_HIT: (f32, f32, f32, f32) = (174.0, 80.0, 174.0, 42.0);

const QUALITY_HIT: (f32, f32, f32, f32) = (196.0, 50.0, 148.0, 24.0);
const QUALITY_RIGHT: f32 = WINDOW_W as f32 - MARGIN;
const MENU_W: f32 = 124.0;
const MENU_ROW_H: f32 = 26.0;
const MENU_PAD: f32 = 4.0;
const MENU_FONT: f32 = 12.0;

const CLOSE_HIT: (f32, f32, f32, f32) = (316.0, 8.0, 28.0, 28.0);
const SEASONAL_LOGO_RECT: (f32, f32, f32, f32) = (288.0, 10.0, 24.0, 24.0);

const DIVIDER_Y: f32 = 130.0;
const LIST_HEADER_Y: f32 = 140.0;
const PREV_CHEVRON_HIT: (f32, f32, f32, f32) = (290.0, 134.0, 26.0, 28.0);
const NEXT_CHEVRON_HIT: (f32, f32, f32, f32) = (318.0, 134.0, 26.0, 28.0);

const ROW_X: f32 = 8.0;
const ROW_W: f32 = WINDOW_W as f32 - ROW_X * 2.0;
const ROW_H: f32 = 44.0;
const ROW_GAP: f32 = 4.0;
const ROW_TOP: f32 = 168.0;

// ---------------------------------------------------------------------------
// Design tokens (WCAG 2.1 checked; flat, no gradients or shadows)
// ---------------------------------------------------------------------------

const BG: [u8; 4] = [28, 28, 28, 255]; // #1C1C1C
const TEXT: [u8; 4] = [245, 245, 247, 255]; // #F5F5F7
const TEXT_SUB: [u8; 4] = [184, 184, 191, 255]; // #B8B8BF
const TEXT_MUTED: [u8; 4] = [154, 154, 162, 255]; // #9A9AA2
const TEXT_UNAVAILABLE: [u8; 4] = [138, 138, 144, 255]; // #8A8A90
const ACCENT: [u8; 4] = [255, 138, 0, 255]; // #FF8A00
const ON_ACCENT: [u8; 4] = [20, 20, 20, 255]; // #141414
const ACCENT_META: [u8; 4] = [58, 28, 0, 255]; // #3A1C00
const ACCENT_OUTER: [u8; 4] = [255, 180, 84, 255]; // #FFB454
const ACCENT_INNER: [u8; 4] = [20, 20, 20, 255]; // #141414
const AMBER: [u8; 4] = [255, 177, 102, 255]; // #FFB166
const CONTROL_LINE: [u8; 4] = [138, 138, 142, 255]; // #8A8A8E
const DIVIDER: [u8; 4] = [58, 58, 58, 255]; // #3A3A3A
const TRACK: [u8; 4] = [112, 112, 118, 255]; // #707076
const HOVER_BORDER: [u8; 4] = [200, 200, 206, 255]; // #C8C8CE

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
            light: Self::load(include_bytes!("../assets/fonts/NotoSans-Light.ttf"), "light")?,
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

fn stroke_line(pixmap: &mut Pixmap, x1: f32, y1: f32, x2: f32, y2: f32, color: [u8; 4], width: f32) {
    let mut pb = PathBuilder::new();
    pb.move_to(x1, y1);
    pb.line_to(x2, y2);
    if let Some(path) = pb.finish() {
        stroke_path(pixmap, &path, rgba(color), width);
    }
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

// ---------------------------------------------------------------------------
// Hit testing
// ---------------------------------------------------------------------------

fn in_rect(x: f32, y: f32, rect: (f32, f32, f32, f32)) -> bool {
    x >= rect.0 && x < rect.0 + rect.2 && y >= rect.1 && y < rect.1 + rect.3
}

fn station_row_rect(index: usize) -> (f32, f32, f32, f32) {
    let y = ROW_TOP + index as f32 * (ROW_H + ROW_GAP);
    (ROW_X, y, ROW_W, ROW_H)
}

fn quality_menu_rect(count: usize) -> (f32, f32, f32, f32) {
    let h = count as f32 * MENU_ROW_H + MENU_PAD * 2.0;
    let x = WINDOW_W as f32 - MARGIN - MENU_W;
    let y = META_Y + 18.0;
    (x, y, MENU_W, h)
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
    let local_y = y - (rect.1 + MENU_PAD);
    if local_y < 0.0 {
        return None;
    }
    let index = (local_y / MENU_ROW_H) as usize;
    (index < count).then_some(index)
}

/// Maps a window x coordinate on the volume track to 0..=100.
pub fn volume_from_x(window_x: f32) -> u32 {
    let width = VOLUME_TRACK_RIGHT - VOLUME_TRACK_LEFT;
    let fraction = ((window_x - VOLUME_TRACK_LEFT) / width).clamp(0.0, 1.0);
    (fraction * VOLUME_MAX as f32).round() as u32
}

pub fn hit_at(window_x: f32, window_y: f32, state: &AppState) -> Option<UiHit> {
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
    if in_rect(window_x, window_y, PREV_HIT)
        || in_rect(window_x, window_y, PREV_CHEVRON_HIT)
    {
        return Some(UiHit::PrevStation);
    }
    if in_rect(window_x, window_y, NEXT_HIT)
        || in_rect(window_x, window_y, NEXT_CHEVRON_HIT)
    {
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
    for index in 0..STATIONS.len() {
        if in_rect(window_x, window_y, station_row_rect(index)) {
            return Some(UiHit::Station(index));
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
        &[
            (cx - 4.5, cy - 7.0),
            (cx - 4.5, cy + 7.0),
            (cx + 7.5, cy),
        ],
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
    let bar_x = if forward {
        cx + 6.0
    } else {
        cx - 8.0
    };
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

// ---------------------------------------------------------------------------
// Renderer
// ---------------------------------------------------------------------------

pub struct Renderer {
    fonts: Fonts,
    seasonal_logo: Option<Pixmap>,
}

impl Renderer {
    pub fn new() -> Result<Self, String> {
        Ok(Self {
            fonts: Fonts::embedded()?,
            seasonal_logo: Pixmap::decode_png(include_bytes!("../assets/radio/logo-newyear.png")).ok(),
        })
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
        let mut pixmap = Pixmap::new(WINDOW_W as u32, WINDOW_H as u32)
            .ok_or_else(|| "pixmap allocation failed".to_string())?;
        self.draw_window_chrome(&mut pixmap);
        self.draw_now_playing(&mut pixmap, state);
        self.draw_controls(&mut pixmap, state);
        self.draw_station_list(&mut pixmap, state);
        if state.quality_menu_open {
            self.draw_quality_menu(&mut pixmap, state);
        }
        Ok(pixmap)
    }

    fn draw_window_chrome(&self, pixmap: &mut Pixmap) {
        fill_rect(pixmap, 0.0, 0.0, WINDOW_W as f32, WINDOW_H as f32, BG);
        // 1 px frame; corners are intentionally square.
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

        let seasonal = is_new_year_event();
        if seasonal {
            if let Some(logo) = self.seasonal_logo.as_ref() {
                let (x, y, w, h) = SEASONAL_LOGO_RECT;
                let scale = w / logo.width() as f32;
                let transform = Transform::from_row(scale, 0.0, 0.0, scale, x, y);
                let paint = PixmapPaint {
                    opacity: 1.0,
                    blend_mode: tiny_skia::BlendMode::Source,
                    quality: tiny_skia::FilterQuality::Bilinear,
                };
                pixmap.draw_pixmap(0, 0, logo.as_ref(), &paint, transform, None);
                stroke_rect(pixmap, x - 0.5, y - 0.5, w + 1.0, h + 1.0, CONTROL_LINE, 1.0);
            }
        }

        let close_hover = state.hover == Some(UiHit::Close);
        if close_hover {
            stroke_rect(
                pixmap,
                CLOSE_HIT.0 + 0.5,
                CLOSE_HIT.1 + 0.5,
                CLOSE_HIT.2 - 1.0,
                CLOSE_HIT.3 - 1.0,
                HOVER_BORDER,
                1.0,
            );
        }
        let close_color = if close_hover { TEXT } else { TEXT_SUB };
        let cx = CLOSE_HIT.0 + CLOSE_HIT.2 / 2.0;
        let cy = CLOSE_HIT.1 + CLOSE_HIT.3 / 2.0;
        stroke_line(pixmap, cx - 4.0, cy - 4.0, cx + 4.0, cy + 4.0, close_color, 1.4);
        stroke_line(pixmap, cx + 4.0, cy - 4.0, cx - 4.0, cy + 4.0, close_color, 1.4);

        let title_right = if seasonal {
            SEASONAL_LOGO_RECT.0 - 8.0
        } else {
            CLOSE_HIT.0 - 8.0
        };
        let title_max_w = (title_right - MARGIN).max(40.0);
        let title = truncate_text(&self.fonts.light, TITLE_SIZE, &title, title_max_w);
        draw_text(
            pixmap,
            &self.fonts.light,
            TITLE_SIZE,
            MARGIN,
            TITLE_Y,
            &title,
            TEXT,
        );

        let quality = state.active_quality();
        let multiple = state.active_qualities().len() > 1;
        let quality_active = state.quality_menu_open || state.hover == Some(UiHit::Quality);
        let quality_color = if quality_active { ACCENT } else { TEXT_SUB };
        let label = format!("{} kbps • AAC", quality.bitrate);
        let chevron_w = if multiple { 12.0 } else { 0.0 };
        let quality_right = QUALITY_RIGHT - chevron_w;
        draw_text_right(
            pixmap,
            &self.fonts.regular,
            12.0,
            quality_right,
            META_Y + 1.5,
            &label,
            quality_color,
        );
        if multiple {
            let cx = QUALITY_RIGHT - 6.0;
            let cy = META_Y + 8.5;
            let mut pb = PathBuilder::new();
            pb.move_to(cx - 3.5, cy - 1.8);
            pb.line_to(cx, cy + 1.8);
            pb.line_to(cx + 3.5, cy - 1.8);
            if let Some(path) = pb.finish() {
                stroke_path(pixmap, &path, rgba(quality_color), 1.2);
            }
        }

        let meta_max_w = (quality_right - text_width(&self.fonts.regular, 12.0, &label) - 12.0)
            - MARGIN;
        let meta = truncate_text(&self.fonts.regular, META_SIZE, &meta, meta_max_w);
        draw_text(
            pixmap,
            &self.fonts.regular,
            META_SIZE,
            MARGIN,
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
                TEXT
            } else {
                ACCENT
            }
        } else if play_hover {
            TEXT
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
            (
                PREV_HIT,
                false,
                state.hover == Some(UiHit::PrevStation),
            ),
            (
                NEXT_HIT,
                true,
                state.hover == Some(UiHit::NextStation),
            ),
        ] {
            let border = if hover { TEXT } else { CONTROL_LINE };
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
            TEXT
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
        fill_rect(
            pixmap,
            left,
            VOLUME_TRACK_Y,
            width,
            VOLUME_TRACK_H,
            TRACK,
        );
        let fraction = state.effective_volume() as f32 / VOLUME_MAX as f32;
        let filled = width * fraction;
        if filled > 0.0 {
            fill_rect(
                pixmap,
                left,
                VOLUME_TRACK_Y,
                filled,
                VOLUME_TRACK_H,
                ACCENT,
            );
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

        fill_rect(pixmap, 0.0, DIVIDER_Y, WINDOW_W as f32, 1.0, DIVIDER);
    }

    fn draw_station_list(&self, pixmap: &mut Pixmap, state: &AppState) {
        draw_text(
            pixmap,
            &self.fonts.regular,
            12.0,
            MARGIN,
            LIST_HEADER_Y,
            "Радиостанции",
            TEXT_SUB,
        );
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

        for (index, station) in STATIONS.iter().enumerate() {
            let rect = station_row_rect(index);
            let active = state.selected == Some(index);
            let hovered = state.hover == Some(UiHit::Station(index));
            let available = !station.qualities.is_empty();

            let (name_color, meta_color, name_font) = if active {
                fill_rect(pixmap, rect.0, rect.1, rect.2, rect.3, ACCENT);
                // Double contour: outer border at element edge, inner border 2 px inset.
                stroke_rect(
                    pixmap,
                    rect.0 + 0.5,
                    rect.1 + 0.5,
                    rect.2 - 1.0,
                    rect.3 - 1.0,
                    ACCENT_OUTER,
                    1.0,
                );
                stroke_rect(
                    pixmap,
                    rect.0 + 2.5,
                    rect.1 + 2.5,
                    rect.2 - 5.0,
                    rect.3 - 5.0,
                    ACCENT_INNER,
                    1.0,
                );
                (ON_ACCENT, ACCENT_META, &self.fonts.semibold)
            } else {
                if hovered {
                    stroke_rect(
                        pixmap,
                        rect.0 + 0.5,
                        rect.1 + 0.5,
                        rect.2 - 1.0,
                        rect.3 - 1.0,
                        HOVER_BORDER,
                        1.0,
                    );
                }
                if available {
                    (TEXT, TEXT_MUTED, &self.fonts.regular)
                } else {
                    (TEXT_UNAVAILABLE, TEXT_UNAVAILABLE, &self.fonts.regular)
                }
            };

            let left_x = rect.0 + 12.0;
            let right_x = rect.0 + rect.2 - 12.0;
            let meta_w = text_width(&self.fonts.regular, 12.0, station.subtitle);
            let name_max_w = (right_x - meta_w - 14.0 - left_x).max(40.0);
            let name = truncate_text(name_font, 15.0, station.name, name_max_w);
            draw_text(
                pixmap,
                name_font,
                15.0,
                left_x,
                rect.1 + 11.5,
                &name,
                name_color,
            );
            draw_text_right(
                pixmap,
                &self.fonts.regular,
                12.0,
                right_x,
                rect.1 + 14.0,
                station.subtitle,
                meta_color,
            );
        }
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
            let row_y = rect.1 + MENU_PAD + index as f32 * MENU_ROW_H;
            let hovered = matches!(state.hover, Some(UiHit::QualityOption(i)) if i == index);
            let checked = option.id == active_quality.id;
            if checked {
                fill_rect(
                    pixmap,
                    rect.0 + 2.0,
                    row_y + 2.0,
                    rect.2 - 4.0,
                    MENU_ROW_H - 4.0,
                    ACCENT,
                );
            } else if hovered {
                stroke_rect(
                    pixmap,
                    rect.0 + 2.5,
                    row_y + 2.5,
                    rect.2 - 5.0,
                    MENU_ROW_H - 5.0,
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
                rect.0 + 10.0,
                row_y + 5.0,
                option.label,
                text_color,
            );
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn state(quality: &str) -> AppState {
        AppState::new(100, quality.to_string())
    }

    #[test]
    fn hit_boxes_match_flat_layout() {
        let st = state("320");
        assert_eq!(hit_at(30.0, 22.0, &st), None);
        assert_eq!(hit_at(340.0, 22.0, &st), Some(UiHit::Close));
        assert_eq!(hit_at(33.0, 101.0, &st), Some(UiHit::PlayPause));
        assert_eq!(hit_at(71.0, 101.0, &st), Some(UiHit::PrevStation));
        assert_eq!(hit_at(109.0, 101.0, &st), Some(UiHit::NextStation));
        assert_eq!(hit_at(147.0, 101.0, &st), Some(UiHit::VolumeMute));
        assert_eq!(hit_at(250.0, 60.0, &st), Some(UiHit::Quality));
        assert_eq!(hit_at(250.0, 101.0, &st), Some(UiHit::VolumeSlider));
        assert_eq!(hit_at(300.0, 146.0, &st), Some(UiHit::PrevStation));
        assert_eq!(hit_at(330.0, 146.0, &st), Some(UiHit::NextStation));
        assert_eq!(hit_at(100.0, 190.0, &st), Some(UiHit::Station(0)));
        assert_eq!(hit_at(100.0, 238.0, &st), Some(UiHit::Station(1)));
    }

    #[test]
    fn volume_slider_maps_to_0_100() {
        assert_eq!(volume_from_x(VOLUME_TRACK_LEFT), 0);
        assert_eq!(
            volume_from_x((VOLUME_TRACK_LEFT + VOLUME_TRACK_RIGHT) / 2.0),
            50
        );
        assert_eq!(volume_from_x(VOLUME_TRACK_RIGHT), 100);
        assert_eq!(volume_from_x(0.0), 0);
        assert_eq!(volume_from_x(WINDOW_W as f32), 100);
    }

    #[test]
    fn quality_menu_options_are_hit_testable() {
        let mut st = state("128");
        st.selected = Some(0);
        st.quality_menu_open = true;
        let rect = quality_menu_rect(2);
        assert_eq!(
            quality_option_at(rect.0 + 10.0, rect.1 + MENU_PAD + 5.0, &st),
            Some(0)
        );
        assert_eq!(
            quality_option_at(rect.0 + 10.0, rect.1 + MENU_PAD + MENU_ROW_H + 5.0, &st),
            Some(1)
        );
        assert_eq!(hit_at(20.0, 240.0, &st), Some(UiHit::DismissMenu));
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
    fn active_station_has_accent_fill_and_double_outline() {
        let mut renderer = Renderer::new().unwrap();
        let mut st = state("320");
        st.selected = Some(0);
        let frame = renderer.render(&st).unwrap();
        let pixel = |x: f32, y: f32| {
            let idx = ((y as usize) * WINDOW_W as usize + x as usize) * 4;
            [frame[idx], frame[idx + 1], frame[idx + 2], frame[idx + 3]]
        };
        let rect = station_row_rect(0);
        // Interior of the active row is solid brand orange.
        assert_eq!(pixel(rect.0 + rect.2 - 20.0, rect.1 + rect.3 / 2.0), ACCENT);
        // Outer 1 px contour is the lighter brand border.
        assert_eq!(pixel(rect.0 + 0.0, rect.1 + rect.3 / 2.0), ACCENT_OUTER);
        // Inner contour sits 2 px inside the row.
        assert_eq!(pixel(rect.0 + 2.0, rect.1 + rect.3 / 2.0), ACCENT_INNER);
    }

    #[test]
    fn render_png_is_valid_image() {
        let mut renderer = Renderer::new().unwrap();
        let mut st = state("320");
        st.selected = Some(1);
        st.quality_menu_open = true;
        let png = renderer.render_png(&st).unwrap();
        assert_eq!(&png[..8], b"\x89PNG\r\n\x1a\n");
    }
}

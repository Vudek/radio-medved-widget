//! Window layout, hit testing, vector drawing and rasterization using
//! `tiny-skia` and embedded Noto Sans fonts.
//!
//! The widget is intentionally compact (360 × 130 logical pixels). Geometry
//! constants below are shared by hit testing, rendering and docs previews so
//! the clickable areas always match what the user sees.

use ab_glyph::{point as ag_point, Font, FontVec, PxScale, ScaleFont};
use tiny_skia::{Color, FillRule, Paint, PathBuilder, Pixmap, PixmapPaint, Stroke, Transform};

use crate::model::{is_new_year_event, AppState, UiHit, STATIONS, VOLUME_MAX, WINDOW_H, WINDOW_W};

// ---------------------------------------------------------------------------
// Layout
// ---------------------------------------------------------------------------

const MARGIN: f32 = 10.0;
const HEADER_Y: f32 = 4.0;
const HEADER_FONT: f32 = 13.0;
const HEADER_DIVIDER_Y: f32 = 29.0;

const STATION0_HIT: (f32, f32, f32, f32) = (5.0, 0.0, 103.0, 26.0);
const STATION1_HIT: (f32, f32, f32, f32) = (110.0, 0.0, 116.0, 26.0);
const WEBSITE_HIT: (f32, f32, f32, f32) = (236.0, 0.0, 90.0, 26.0);
const CLOSE_HIT: (f32, f32, f32, f32) = (328.0, 0.0, 28.0, 26.0);

const COVER_X: f32 = 10.0;
const COVER_Y: f32 = 31.0;
const COVER_SIZE: f32 = 82.0;

const TEXT_X: f32 = 104.0;
const AUTHOR_Y: f32 = 31.0;
const AUTHOR_SIZE: f32 = 17.0;
const TITLE_Y: f32 = 72.0;
const TITLE_SIZE: f32 = 14.0;

const PLAY_CX: f32 = 311.0;
const PLAY_CY: f32 = 67.0;
const PLAY_R: f32 = 26.0;
const TEXT_MAX_W: f32 = PLAY_CX - PLAY_R - TEXT_X - 8.0;

const QUALITY_RIGHT: f32 = 350.0;
const QUALITY_Y: f32 = 103.0;
const QUALITY_FONT: f32 = 11.0;
const QUALITY_HIT: (f32, f32, f32, f32) = (268.0, 97.0, 88.0, 30.0);

const VOLUME_ICON_CX: f32 = 248.0;
const VOLUME_ICON_CY: f32 = 111.0;
const VOLUME_ICON_HIT: (f32, f32, f32, f32) = (232.0, 95.0, 32.0, 32.0);
const VOLUME_PANEL_X: f32 = 136.0;
const VOLUME_PANEL_RIGHT: f32 = 232.0;
const VOLUME_PANEL_Y: f32 = 98.0;
const VOLUME_PANEL_H: f32 = 26.0;
const VOLUME_PANEL_W: f32 = VOLUME_PANEL_RIGHT - VOLUME_PANEL_X;
const VOLUME_TRACK_LEFT: f32 = 146.0;
const VOLUME_TRACK_RIGHT: f32 = 222.0;
const VOLUME_SLIDER_HIT: (f32, f32, f32, f32) = (
    VOLUME_PANEL_X,
    VOLUME_PANEL_Y,
    VOLUME_PANEL_W,
    VOLUME_PANEL_H,
);

const MENU_ROW_H: f32 = 24.0;
const MENU_PAD: f32 = 4.0;
const MENU_W: f32 = 104.0;

// ---------------------------------------------------------------------------
// Design tokens (checked against WCAG 2.1 on the #121212 surface)
// ---------------------------------------------------------------------------

const BG: [u8; 4] = [18, 18, 18, 255]; // #121212
const SURFACE: [u8; 4] = [31, 31, 34, 255]; // menus, tiles
const BORDER: [u8; 4] = [255, 255, 255, 30];
const BORDER_STRONG: [u8; 4] = [255, 255, 255, 56];
const WHITE: [u8; 4] = [245, 245, 247, 255];
const MUTED: [u8; 4] = [184, 184, 191, 255];
const DIM: [u8; 4] = [132, 132, 140, 255];
const AMBER: [u8; 4] = [255, 177, 102, 255];
const ORANGE: [u8; 4] = [255, 138, 0, 255];
const ON_ACCENT: [u8; 4] = [18, 18, 18, 255];
const HOVER: [u8; 4] = [255, 255, 255, 22];
const ORANGE_TINT: [u8; 4] = [255, 138, 0, 34];
const CONTROL_BG: [u8; 4] = [255, 255, 255, 34];

// ---------------------------------------------------------------------------
// Fonts
// ---------------------------------------------------------------------------

pub struct Fonts {
    regular: FontVec,
    medium: FontVec,
    bold: FontVec,
}

impl Fonts {
    fn load(bytes: &[u8], name: &str) -> Result<FontVec, String> {
        FontVec::try_from_vec(bytes.to_vec()).map_err(|err| format!("font {name}: {err}"))
    }

    pub fn embedded() -> Result<Self, String> {
        Ok(Self {
            regular: Self::load(include_bytes!("../assets/fonts/NotoSans-Regular.ttf"), "regular")?,
            medium: Self::load(include_bytes!("../assets/fonts/NotoSans-Medium.ttf"), "medium")?,
            bold: Self::load(include_bytes!("../assets/fonts/NotoSans-Bold.ttf"), "bold")?,
        })
    }
}

// ---------------------------------------------------------------------------
// Drawing primitives
// ---------------------------------------------------------------------------

fn rgba(c: [u8; 4]) -> Color {
    Color::from_rgba8(c[0], c[1], c[2], c[3])
}

fn rounded_rect_path(x: f32, y: f32, w: f32, h: f32, r: f32) -> Option<tiny_skia::Path> {
    let r = r.min(w / 2.0).min(h / 2.0).max(0.0);
    let mut pb = PathBuilder::new();
    pb.move_to(x + r, y);
    pb.line_to(x + w - r, y);
    pb.quad_to(x + w, y, x + w, y + r);
    pb.line_to(x + w, y + h - r);
    pb.quad_to(x + w, y + h, x + w - r, y + h);
    pb.line_to(x + r, y + h);
    pb.quad_to(x, y + h, x, y + h - r);
    pb.line_to(x, y + r);
    pb.quad_to(x, y, x + r, y);
    pb.close();
    pb.finish()
}

fn fill_rounded_rect(pixmap: &mut Pixmap, x: f32, y: f32, w: f32, h: f32, r: f32, color: Color) {
    if w <= 0.0 || h <= 0.0 {
        return;
    }
    let Some(path) = rounded_rect_path(x, y, w, h, r) else {
        return;
    };
    let mut paint = Paint::default();
    paint.set_color(color);
    paint.anti_alias = true;
    pixmap.fill_path(
        &path,
        &paint,
        FillRule::Winding,
        Transform::identity(),
        None,
    );
}

#[allow(clippy::too_many_arguments)]
fn stroke_rounded_rect(
    pixmap: &mut Pixmap,
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    r: f32,
    color: Color,
    width: f32,
) {
    if w <= 0.0 || h <= 0.0 {
        return;
    }
    let Some(path) = rounded_rect_path(x, y, w, h, r) else {
        return;
    };
    let mut paint = Paint::default();
    paint.set_color(color);
    paint.anti_alias = true;
    let stroke = Stroke {
        width,
        line_cap: tiny_skia::LineCap::Round,
        line_join: tiny_skia::LineJoin::Round,
        ..Stroke::default()
    };
    pixmap.stroke_path(&path, &paint, &stroke, Transform::identity(), None);
}

fn stroke_path(pixmap: &mut Pixmap, path: &tiny_skia::Path, color: Color, width: f32) {
    let mut paint = Paint::default();
    paint.set_color(color);
    paint.anti_alias = true;
    let stroke = Stroke {
        width,
        line_cap: tiny_skia::LineCap::Round,
        line_join: tiny_skia::LineJoin::Round,
        ..Stroke::default()
    };
    pixmap.stroke_path(path, &paint, &stroke, Transform::identity(), None);
}

fn fill_circle(pixmap: &mut Pixmap, cx: f32, cy: f32, r: f32, color: Color) {
    let mut pb = PathBuilder::new();
    pb.push_circle(cx, cy, r);
    let Some(path) = pb.finish() else {
        return;
    };
    let mut paint = Paint::default();
    paint.set_color(color);
    paint.anti_alias = true;
    pixmap.fill_path(
        &path,
        &paint,
        FillRule::Winding,
        Transform::identity(),
        None,
    );
}

fn stroke_circle(pixmap: &mut Pixmap, cx: f32, cy: f32, r: f32, color: Color, width: f32) {
    let mut pb = PathBuilder::new();
    pb.push_circle(cx, cy, r);
    let Some(path) = pb.finish() else {
        return;
    };
    let mut paint = Paint::default();
    paint.set_color(color);
    paint.anti_alias = true;
    let stroke = Stroke {
        width,
        line_cap: tiny_skia::LineCap::Round,
        ..Stroke::default()
    };
    pixmap.stroke_path(&path, &paint, &stroke, Transform::identity(), None);
}

fn fill_polygon(pixmap: &mut Pixmap, points: &[(f32, f32)], color: Color) {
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
    paint.set_color(color);
    paint.anti_alias = true;
    pixmap.fill_path(
        &path,
        &paint,
        FillRule::Winding,
        Transform::identity(),
        None,
    );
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

fn quality_menu_rect(count: usize) -> (f32, f32, f32, f32) {
    let h = count as f32 * MENU_ROW_H + MENU_PAD * 2.0;
    let x = WINDOW_W as f32 - MARGIN - MENU_W;
    let y = QUALITY_HIT.1 - 3.0 - h;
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
    if in_rect(window_x, window_y, WEBSITE_HIT) {
        return Some(UiHit::Website);
    }
    if in_rect(window_x, window_y, STATION0_HIT) {
        return Some(UiHit::Station(0));
    }
    if in_rect(window_x, window_y, STATION1_HIT) {
        return Some(UiHit::Station(1));
    }
    let dx = window_x - PLAY_CX;
    let dy = window_y - PLAY_CY;
    if (dx * dx + dy * dy).sqrt() <= PLAY_R + 4.0 {
        return Some(UiHit::PlayPause);
    }
    if in_rect(window_x, window_y, QUALITY_HIT) {
        return Some(UiHit::Quality);
    }
    if in_rect(window_x, window_y, VOLUME_ICON_HIT) {
        return Some(UiHit::VolumeMute);
    }
    if state.volume_open && in_rect(window_x, window_y, VOLUME_SLIDER_HIT) {
        return Some(UiHit::VolumeSlider);
    }
    None
}

// ---------------------------------------------------------------------------
// Icons
// ---------------------------------------------------------------------------

fn draw_volume_icon(pixmap: &mut Pixmap, cx: f32, cy: f32, muted: bool, color: [u8; 4]) {
    let ink = rgba(color);
    fill_polygon(
        pixmap,
        &[
            (cx - 11.0, cy - 4.0),
            (cx - 6.0, cy - 4.0),
            (cx, cy - 9.0),
            (cx, cy + 9.0),
            (cx - 6.0, cy + 4.0),
            (cx - 11.0, cy + 4.0),
        ],
        ink,
    );
    if muted {
        let mut pb = PathBuilder::new();
        pb.move_to(cx + 5.0, cy - 4.5);
        pb.line_to(cx + 13.0, cy + 4.5);
        pb.move_to(cx + 13.0, cy - 4.5);
        pb.line_to(cx + 5.0, cy + 4.5);
        if let Some(path) = pb.finish() {
            stroke_path(pixmap, &path, ink, 1.8);
        }
    } else {
        let mut pb = PathBuilder::new();
        pb.move_to(cx + 4.5, cy - 4.0);
        pb.quad_to(cx + 8.0, cy, cx + 4.5, cy + 4.0);
        if let Some(path) = pb.finish() {
            stroke_path(pixmap, &path, ink, 1.5);
        }
        let mut pb = PathBuilder::new();
        pb.move_to(cx + 7.5, cy - 7.0);
        pb.quad_to(cx + 13.0, cy, cx + 7.5, cy + 7.0);
        if let Some(path) = pb.finish() {
            stroke_path(pixmap, &path, ink, 1.5);
        }
    }
}

fn draw_check(pixmap: &mut Pixmap, x: f32, y: f32, color: [u8; 4]) {
    let mut pb = PathBuilder::new();
    pb.move_to(x, y + 4.5);
    pb.line_to(x + 3.4, y + 7.8);
    pb.line_to(x + 9.0, y + 1.4);
    if let Some(path) = pb.finish() {
        stroke_path(pixmap, &path, rgba(color), 1.8);
    }
}

fn draw_placeholder_cover(pixmap: &mut Pixmap, x: f32, y: f32, size: f32) {
    fill_rounded_rect(pixmap, x, y, size, size, 5.0, rgba(SURFACE));
    let ink = rgba(MUTED);
    fill_circle(pixmap, x + 31.0, y + 56.0, 8.0, ink);
    fill_rounded_rect(pixmap, x + 37.0, y + 23.0, 4.0, 35.0, 1.5, ink);
    fill_polygon(
        pixmap,
        &[
            (x + 37.0, y + 23.0),
            (x + 59.0, y + 29.0),
            (x + 59.0, y + 37.0),
            (x + 41.0, y + 32.0),
        ],
        ink,
    );
}

// ---------------------------------------------------------------------------
// Renderer
// ---------------------------------------------------------------------------

pub struct Renderer {
    fonts: Fonts,
    cover_cache: (u64, Option<Pixmap>),
    seasonal_logo: Option<Pixmap>,
}

impl Renderer {
    pub fn new() -> Result<Self, String> {
        Ok(Self {
            fonts: Fonts::embedded()?,
            cover_cache: (u64::MAX, None),
            seasonal_logo: Pixmap::decode_png(include_bytes!("../assets/radio/logo-newyear.png")).ok(),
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
        self.draw_header(&mut pixmap, state);
        self.draw_cover(&mut pixmap, state);
        self.draw_track_info(&mut pixmap, state);
        self.draw_play_button(&mut pixmap, state);
        self.draw_volume_control(&mut pixmap, state);
        self.draw_quality_control(&mut pixmap, state);
        if state.quality_menu_open {
            self.draw_quality_menu(&mut pixmap, state);
        }
        Ok(pixmap)
    }

    fn draw_window_chrome(&self, pixmap: &mut Pixmap) {
        pixmap.fill(rgba(BG));
        fill_rounded_rect(
            pixmap,
            0.0,
            0.0,
            WINDOW_W as f32,
            WINDOW_H as f32,
            6.0,
            rgba(BG),
        );
        stroke_rounded_rect(
            pixmap,
            0.5,
            0.5,
            WINDOW_W as f32 - 1.0,
            WINDOW_H as f32 - 1.0,
            6.0,
            rgba(BORDER_STRONG),
            1.0,
        );
        fill_rounded_rect(
            pixmap,
            0.0,
            HEADER_DIVIDER_Y,
            WINDOW_W as f32,
            1.0,
            0.0,
            rgba(BORDER),
        );
    }

    fn draw_header(&self, pixmap: &mut Pixmap, state: &AppState) {
        let w0 = text_width(&self.fonts.bold, HEADER_FONT, STATIONS[0].name);
        let wdash = text_width(&self.fonts.bold, HEADER_FONT, " - ");
        let w1 = text_width(&self.fonts.bold, HEADER_FONT, STATIONS[1].name);
        let x0 = MARGIN;
        let xdash = x0 + w0 + 8.0;
        let x1 = xdash + wdash + 8.0;

        for (index, x, width) in [(0usize, x0, w0), (1usize, x1, w1)] {
            let selected = state.selected == Some(index);
            let hovered = matches!(state.hover, Some(UiHit::Station(i)) if i == index);
            if selected || hovered {
                let bg = if selected { ORANGE_TINT } else { HOVER };
                fill_rounded_rect(pixmap, x - 5.0, 2.0, width + 10.0, 22.0, 11.0, rgba(bg));
                if selected {
                    stroke_rounded_rect(
                        pixmap,
                        x - 4.5,
                        2.5,
                        width + 9.0,
                        21.0,
                        10.5,
                        rgba([ORANGE[0], ORANGE[1], ORANGE[2], 80]),
                        1.0,
                    );
                }
            }
        }

        let color0 = if state.selected == Some(0) {
            ORANGE
        } else if matches!(state.hover, Some(UiHit::Station(0))) {
            WHITE
        } else {
            MUTED
        };
        let color1 = if state.selected == Some(1) {
            ORANGE
        } else if matches!(state.hover, Some(UiHit::Station(1))) {
            WHITE
        } else {
            MUTED
        };
        draw_text(
            pixmap,
            &self.fonts.bold,
            HEADER_FONT,
            x0,
            HEADER_Y,
            STATIONS[0].name,
            color0,
        );
        draw_text(
            pixmap,
            &self.fonts.bold,
            HEADER_FONT,
            xdash,
            HEADER_Y,
            " - ",
            DIM,
        );
        draw_text(
            pixmap,
            &self.fonts.bold,
            HEADER_FONT,
            x1,
            HEADER_Y,
            STATIONS[1].name,
            color1,
        );

        let site_hover = state.hover == Some(UiHit::Website);
        if site_hover {
            fill_rounded_rect(pixmap, WEBSITE_HIT.0 + 4.0, 2.0, WEBSITE_HIT.2 - 8.0, 22.0, 8.0, rgba(HOVER));
        }
        draw_text_right(
            pixmap,
            &self.fonts.regular,
            11.0,
            324.0,
            HEADER_Y + 0.5,
            "radiomedved.ru",
            if site_hover { ORANGE } else { MUTED },
        );

        let close_hover = state.hover == Some(UiHit::Close);
        if close_hover {
            fill_rounded_rect(
                pixmap,
                CLOSE_HIT.0 + 1.0,
                CLOSE_HIT.1 + 2.0,
                CLOSE_HIT.2 - 2.0,
                CLOSE_HIT.3 - 4.0,
                7.0,
                rgba(HOVER),
            );
        }
        draw_text_center(
            pixmap,
            &self.fonts.regular,
            17.0,
            CLOSE_HIT.0 + CLOSE_HIT.2 / 2.0,
            1.5,
            "×",
            if close_hover { WHITE } else { MUTED },
        );
    }

    fn draw_cover(&self, pixmap: &mut Pixmap, state: &AppState) {
        let image = if state.selected.is_some() {
            self.cover_cache.1.as_ref()
        } else {
            None
        };
        match image {
            Some(image) => {
                let scale = COVER_SIZE / image.width() as f32;
                let transform = Transform::from_row(scale, 0.0, 0.0, scale, COVER_X, COVER_Y);
                let paint = PixmapPaint {
                    opacity: 1.0,
                    blend_mode: tiny_skia::BlendMode::Source,
                    quality: tiny_skia::FilterQuality::Bicubic,
                };
                pixmap.draw_pixmap(0, 0, image.as_ref(), &paint, transform, None);
            }
            None => {
                if is_new_year_event() {
                    if let Some(logo) = self.seasonal_logo.as_ref() {
                        let scale = COVER_SIZE / logo.width() as f32;
                        let transform =
                            Transform::from_row(scale, 0.0, 0.0, scale, COVER_X, COVER_Y);
                        let paint = PixmapPaint {
                            opacity: 1.0,
                            blend_mode: tiny_skia::BlendMode::Source,
                            quality: tiny_skia::FilterQuality::Bicubic,
                        };
                        pixmap.draw_pixmap(0, 0, logo.as_ref(), &paint, transform, None);
                    } else {
                        draw_placeholder_cover(pixmap, COVER_X, COVER_Y, COVER_SIZE);
                    }
                } else {
                    draw_placeholder_cover(pixmap, COVER_X, COVER_Y, COVER_SIZE);
                }
            }
        }
        stroke_rounded_rect(
            pixmap,
            COVER_X + 0.5,
            COVER_Y + 0.5,
            COVER_SIZE - 1.0,
            COVER_SIZE - 1.0,
            5.0,
            rgba(BORDER_STRONG),
            1.0,
        );
    }

    fn draw_track_info(&self, pixmap: &mut Pixmap, state: &AppState) {
        let (artist, artist_color, title, title_color) = if let Some(index) = state.selected {
            let station = &STATIONS[index];
            if let Some(track) = &state.track {
                (
                    track.display_artist(index),
                    WHITE,
                    track.title.clone(),
                    WHITE,
                )
            } else if let Some(error) = &state.error {
                (
                    station.name.to_string(),
                    WHITE,
                    error.clone(),
                    AMBER,
                )
            } else {
                (
                    station.name.to_string(),
                    WHITE,
                    "Подключение к эфиру…".to_string(),
                    WHITE,
                )
            }
        } else {
            (
                "Эфир остановлен".to_string(),
                MUTED,
                "Запустите эфир".to_string(),
                WHITE,
            )
        };
        let artist = truncate_text(&self.fonts.bold, AUTHOR_SIZE, &artist, TEXT_MAX_W);
        draw_text(
            pixmap,
            &self.fonts.bold,
            AUTHOR_SIZE,
            TEXT_X,
            AUTHOR_Y,
            &artist,
            artist_color,
        );
        let title = truncate_text(&self.fonts.medium, TITLE_SIZE, &title, TEXT_MAX_W);
        draw_text(
            pixmap,
            &self.fonts.medium,
            TITLE_SIZE,
            TEXT_X,
            TITLE_Y,
            &title,
            title_color,
        );
    }

    fn draw_play_button(&self, pixmap: &mut Pixmap, state: &AppState) {
        let hovered = state.hover == Some(UiHit::PlayPause);
        let playing = state.selected.is_some() && !state.paused;
        if playing {
            if hovered {
                fill_circle(
                    pixmap,
                    PLAY_CX,
                    PLAY_CY,
                    PLAY_R + 3.0,
                    rgba([ORANGE[0], ORANGE[1], ORANGE[2], 50]),
                );
            }
            fill_circle(pixmap, PLAY_CX, PLAY_CY, PLAY_R, rgba(ORANGE));
            fill_rounded_rect(
                pixmap,
                PLAY_CX - 7.0,
                PLAY_CY - 9.5,
                5.0,
                19.0,
                1.6,
                rgba(ON_ACCENT),
            );
            fill_rounded_rect(
                pixmap,
                PLAY_CX + 2.0,
                PLAY_CY - 9.5,
                5.0,
                19.0,
                1.6,
                rgba(ON_ACCENT),
            );
        } else {
            if hovered {
                fill_circle(pixmap, PLAY_CX, PLAY_CY, PLAY_R, rgba(HOVER));
            }
            stroke_circle(pixmap, PLAY_CX, PLAY_CY, PLAY_R, rgba(WHITE), 1.8);
            fill_polygon(
                pixmap,
                &[
                    (PLAY_CX - 6.0, PLAY_CY - 10.0),
                    (PLAY_CX - 6.0, PLAY_CY + 10.0),
                    (PLAY_CX + 10.0, PLAY_CY),
                ],
                rgba(WHITE),
            );
        }
    }

    fn draw_volume_control(&self, pixmap: &mut Pixmap, state: &AppState) {
        let anim = state.volume_anim.clamp(0.0, 1.0);
        if anim > 0.01 {
            let width = VOLUME_PANEL_W * anim;
            let x = VOLUME_PANEL_RIGHT - width;
            // Soft shadow lifts the slide-out control above the track text.
            fill_rounded_rect(
                pixmap,
                x - 1.0,
                VOLUME_PANEL_Y + 1.0,
                width + 2.0,
                VOLUME_PANEL_H + 2.0,
                9.0,
                rgba([0, 0, 0, 70]),
            );
            fill_rounded_rect(
                pixmap,
                x,
                VOLUME_PANEL_Y,
                width,
                VOLUME_PANEL_H,
                8.0,
                rgba(SURFACE),
            );
            if width > 2.0 {
                stroke_rounded_rect(
                    pixmap,
                    x + 0.5,
                    VOLUME_PANEL_Y + 0.5,
                    width - 1.0,
                    VOLUME_PANEL_H - 1.0,
                    7.5,
                    rgba(BORDER_STRONG),
                    1.0,
                );
            }
            if width > 26.0 {
                let track_x = x + 10.0;
                let track_w = width - 20.0;
                let center_y = VOLUME_PANEL_Y + VOLUME_PANEL_H / 2.0;
                fill_rounded_rect(
                    pixmap,
                    track_x,
                    center_y - 2.0,
                    track_w,
                    4.0,
                    2.0,
                    rgba(CONTROL_BG),
                );
                let fraction = state.effective_volume() as f32 / VOLUME_MAX as f32;
                let filled = track_w * fraction;
                if filled > 0.5 {
                    fill_rounded_rect(
                        pixmap,
                        track_x,
                        center_y - 2.0,
                        filled,
                        4.0,
                        2.0,
                        rgba(ORANGE),
                    );
                }
                let knob_x = (track_x + filled).clamp(track_x, track_x + track_w);
                fill_circle(pixmap, knob_x, center_y, 5.5, rgba(WHITE));
                stroke_circle(pixmap, knob_x, center_y, 5.5, rgba(ORANGE), 1.4);
            }
        }

        let hovered = matches!(
            state.hover,
            Some(UiHit::VolumeMute) | Some(UiHit::VolumeSlider)
        );
        if hovered {
            fill_rounded_rect(
                pixmap,
                VOLUME_ICON_HIT.0 + 2.0,
                VOLUME_ICON_HIT.1 + 2.0,
                VOLUME_ICON_HIT.2 - 4.0,
                VOLUME_ICON_HIT.3 - 4.0,
                8.0,
                rgba(HOVER),
            );
        }
        let color = if state.muted {
            ORANGE
        } else if hovered {
            WHITE
        } else {
            MUTED
        };
        draw_volume_icon(pixmap, VOLUME_ICON_CX, VOLUME_ICON_CY, state.muted, color);
    }

    fn draw_quality_control(&self, pixmap: &mut Pixmap, state: &AppState) {
        let quality = state.active_quality();
        let multiple = state.active_qualities().len() > 1;
        let active = state.quality_menu_open || state.hover == Some(UiHit::Quality);
        if active {
            fill_rounded_rect(
                pixmap,
                QUALITY_HIT.0 + 4.0,
                QUALITY_HIT.1 + 2.0,
                QUALITY_HIT.2 - 8.0,
                QUALITY_HIT.3 - 4.0,
                8.0,
                rgba(if state.quality_menu_open { ORANGE_TINT } else { HOVER }),
            );
        }
        let color = if active {
            ORANGE
        } else if multiple {
            WHITE
        } else {
            MUTED
        };
        let label_right = if multiple {
            QUALITY_RIGHT - 12.0
        } else {
            QUALITY_RIGHT
        };
        draw_text_right(
            pixmap,
            &self.fonts.bold,
            QUALITY_FONT,
            label_right,
            QUALITY_Y,
            quality.label,
            color,
        );
        if multiple {
            let cx = QUALITY_RIGHT - 5.0;
            let cy = QUALITY_Y + 8.0;
            fill_polygon(
                pixmap,
                &[
                    (cx - 4.0, cy - 2.0),
                    (cx + 4.0, cy - 2.0),
                    (cx, cy + 2.5),
                ],
                rgba(color),
            );
        }
    }

    fn draw_quality_menu(&self, pixmap: &mut Pixmap, state: &AppState) {
        let qualities = state.active_qualities();
        if qualities.is_empty() {
            return;
        }
        let rect = quality_menu_rect(qualities.len());
        let active_quality = state.active_quality();
        fill_rounded_rect(
            pixmap,
            rect.0 - 1.0,
            rect.1 + 2.0,
            rect.2 + 2.0,
            rect.3 + 2.0,
            10.0,
            rgba([0, 0, 0, 90]),
        );
        fill_rounded_rect(
            pixmap,
            rect.0,
            rect.1,
            rect.2,
            rect.3,
            8.0,
            rgba(SURFACE),
        );
        stroke_rounded_rect(
            pixmap,
            rect.0 + 0.5,
            rect.1 + 0.5,
            rect.2 - 1.0,
            rect.3 - 1.0,
            7.5,
            rgba(BORDER_STRONG),
            1.0,
        );
        for (index, option) in qualities.iter().enumerate() {
            let row_y = rect.1 + MENU_PAD + index as f32 * MENU_ROW_H;
            let hovered = matches!(state.hover, Some(UiHit::QualityOption(i)) if i == index);
            if hovered {
                fill_rounded_rect(
                    pixmap,
                    rect.0 + 3.0,
                    row_y + 1.0,
                    rect.2 - 6.0,
                    MENU_ROW_H - 2.0,
                    5.0,
                    rgba(HOVER),
                );
            }
            let checked = option.id == active_quality.id;
            if checked {
                draw_check(pixmap, rect.0 + 10.0, row_y + 7.0, ORANGE);
            }
            draw_text(
                pixmap,
                if checked {
                    &self.fonts.bold
                } else {
                    &self.fonts.regular
                },
                11.0,
                rect.0 + 25.0,
                row_y + 5.0,
                option.label,
                if checked { ORANGE } else { WHITE },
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
    fn hit_boxes_match_layout() {
        let mut st = state("320");
        assert_eq!(hit_at(30.0, 12.0, &st), Some(UiHit::Station(0)));
        assert_eq!(hit_at(150.0, 12.0, &st), Some(UiHit::Station(1)));
        assert_eq!(hit_at(280.0, 12.0, &st), Some(UiHit::Website));
        assert_eq!(hit_at(340.0, 12.0, &st), Some(UiHit::Close));
        assert_eq!(hit_at(PLAY_CX, PLAY_CY, &st), Some(UiHit::PlayPause));
        assert_eq!(hit_at(330.0, 108.0, &st), Some(UiHit::Quality));
        assert_eq!(
            hit_at(VOLUME_ICON_CX, VOLUME_ICON_CY, &st),
            Some(UiHit::VolumeMute)
        );
        assert_eq!(hit_at(VOLUME_TRACK_LEFT + 10.0, 110.0, &st), None);
        st.volume_open = true;
        assert_eq!(
            hit_at(VOLUME_TRACK_LEFT + 10.0, 110.0, &st),
            Some(UiHit::VolumeSlider)
        );
        assert_eq!(hit_at(190.0, 60.0, &st), None);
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
        assert_eq!(hit_at(20.0, 100.0, &st), Some(UiHit::DismissMenu));
    }

    #[test]
    fn render_produces_small_nonempty_window() {
        let mut renderer = Renderer::new().unwrap();
        let mut st = state("320");
        st.volume_open = true;
        st.volume_anim = 1.0;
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
            "rendered frame should contain text/logo pixels: {bright}"
        );
        assert!(frame[0] > 10 || frame[1] > 10 || frame[2] > 10);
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

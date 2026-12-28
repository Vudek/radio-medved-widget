#!/usr/bin/env python3
"""Design mockups for the macOS Radio Medved widget (docs/images/macos-*.png).

These are HTML/PIL-style design renders, NOT real macOS screenshots: Linux
cannot run Xcode/AppKit. They mirror the SwiftUI sources and design tokens in
macos/RadioMedvedMac/Theme.swift and macos/DESIGN.md, and are drawn in the
same visual language as docs/images/ios-*.png.

Usage:
    python3 macos/scripts/render_mockups.py
Requires Pillow (PIL) and the repo fonts/assets (Figtree, Noto Sans, logos).
"""

from __future__ import annotations

import math
import os
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont, ImageOps

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, "docs", "images")
LOGO_PATH = os.path.join(ROOT, "ios", "RadioMedved", "Assets.xcassets", "ChannelMedved.imageset", "channel_medved.png")
FIGTREE_PATH = os.path.join(ROOT, "ios", "RadioMedved", "Resources", "Figtree.ttf")
NOTO_DIR = os.path.join(ROOT, "assets", "fonts")
NOTO_FILES = {
    "light": "NotoSans-Light.ttf",
    "regular": "NotoSans-Regular.ttf",
    "medium": "NotoSans-Medium.ttf",
    "semibold": "NotoSans-SemiBold.ttf",
    "bold": "NotoSans-Bold.ttf",
}

# Canvas (final pixels) and floating widget geometry.
W, H = 1000, 1030
SS = 2  # supersampling factor
ZOOM = 1.22
WW, WH = 404, 768  # logical SwiftUI widget size used by the mockups
WIDGET_W, WIDGET_H = round(WW * ZOOM), round(WH * ZOOM)
WIDGET_X, WIDGET_Y = (W - WIDGET_W) // 2, 64

LOGO = Image.open(LOGO_PATH).convert("RGBA")


def rgba(value: str, alpha: int = 255):
    value = value.lstrip("#")
    return (int(value[0:2], 16), int(value[2:4], 16), int(value[4:6], 16), alpha)


def make_theme(dark: bool):
    if dark:
        return dict(
            dark=True,
            bg=rgba("#121212"),
            elev=rgba("#1C1C1E"),
            text=rgba("#FFFFFF"),
            sub=rgba("#B8B8BF"),
            muted=rgba("#9A9AA2"),
            accent=rgba("#FF8A00"),
            on_accent=rgba("#000000"),
            accent_text=rgba("#FFA12E"),
            live=rgba("#E0244A"),
            live_text=rgba("#FF6B7F"),
            green=rgba("#3CD67C"),
            border=rgba("#3A3A3C"),
            field=rgba("#2C2C2E"),
            seg=rgba("#5A5A5F"),
            track=rgba("#2C2C2E"),
            tint=rgba("#402E19"),
        )
    return dict(
        dark=False,
        bg=rgba("#F2F2F7"),
        elev=rgba("#FFFFFF"),
        text=rgba("#000000"),
        sub=rgba("#595960"),
        muted=rgba("#6B6B72"),
        accent=rgba("#A84200"),
        on_accent=rgba("#FFFFFF"),
        accent_text=rgba("#A84200"),
        live=rgba("#C4002B"),
        live_text=rgba("#B00026"),
        green=rgba("#006B33"),
        border=rgba("#D4D4DA"),
        field=rgba("#E9E9EF"),
        seg=rgba("#FFFFFF"),
        track=rgba("#DADAE0"),
        tint=rgba("#F3E5DB"),
    )


# ---------------------------------------------------------------------------
# Fonts & low-level drawing helpers
# ---------------------------------------------------------------------------

_font_cache = {}


def get_font(family: str, weight: str, px: float):
    key = (family, weight, round(px, 2))
    cached = _font_cache.get(key)
    if cached is not None:
        return cached
    size = max(1, int(round(px)))
    if family == "fig":
        font = ImageFont.truetype(FIGTREE_PATH, size)
        try:
            font.set_variation_by_name(weight)
        except Exception:
            pass
    else:
        font = ImageFont.truetype(os.path.join(NOTO_DIR, NOTO_FILES[weight]), size)
    _font_cache[key] = font
    return font


_radial_cache = {}


def radial_mask(size: int = 256):
    """Smooth circular falloff: alpha 255 at the centre, 0 at and beyond the edge."""
    cached = _radial_cache.get(size)
    if cached is not None:
        return cached
    img = Image.new("L", (size, size), 0)
    px = img.load()
    center = (size - 1) / 2.0
    radius = size / 2.0
    for yy in range(size):
        for xx in range(size):
            d = math.hypot(xx - center, yy - center) / radius
            if d >= 1.0:
                px[xx, yy] = 0
            else:
                px[xx, yy] = int(round(255 * (1.0 - d) ** 2))
    _radial_cache[size] = img
    return img


def alpha_paste(dst: Image.Image, src: Image.Image, x: float, y: float):
    x, y = int(round(x)), int(round(y))
    sx, sy = max(0, -x), max(0, -y)
    dx, dy = max(0, x), max(0, y)
    w = min(src.width - sx, dst.width - dx)
    h = min(src.height - sy, dst.height - dy)
    if w <= 0 or h <= 0:
        return
    dst.alpha_composite(src.crop((sx, sy, sx + w, sy + h)), (dx, dy))


class Painter:
    """Draws in logical coordinates onto a supersampled RGBA image."""

    def __init__(self, img: Image.Image, offset=(0.0, 0.0), scale: float = SS):
        self.img = img
        self.draw = ImageDraw.Draw(img, "RGBA")
        self.ox, self.oy = offset
        self.s = scale

    def x(self, value):
        return self.ox + value * self.s

    def y(self, value):
        return self.oy + value * self.s

    def p(self, value):
        return value * self.s

    def rrect(self, x, y, w, h, r, fill=None, outline=None, width=1.0):
        box = [self.x(x), self.y(y), self.x(x + w), self.y(y + h)]
        stroke = max(1, int(round(self.p(width)))) if outline is not None else 0
        self.draw.rounded_rectangle(box, radius=max(0, self.p(r)), fill=fill, outline=outline, width=stroke)

    def rect(self, x, y, w, h, fill):
        self.draw.rectangle([self.x(x), self.y(y), self.x(x + w), self.y(y + h)], fill=fill)

    def ellipse(self, cx, cy, rx, ry=None, fill=None, outline=None, width=1.0):
        ry = rx if ry is None else ry
        box = [self.x(cx - rx), self.y(cy - ry), self.x(cx + rx), self.y(cy + ry)]
        stroke = max(1, int(round(self.p(width)))) if outline is not None else 0
        self.draw.ellipse(box, fill=fill, outline=outline, width=stroke)

    def circle(self, cx, cy, r, fill=None, outline=None, width=1.0):
        self.ellipse(cx, cy, r, r, fill=fill, outline=outline, width=width)

    def line(self, pts, fill, width=1.0, cap=True):
        px = [(self.x(a), self.y(b)) for a, b in pts]
        w = max(1, int(round(self.p(width))))
        self.draw.line(px, fill=fill, width=w, joint="curve")
        if cap:
            for a, b in (pts[0], pts[-1]):
                self.circle(a, b, width / 2.0, fill=fill)

    def poly(self, pts, fill):
        self.draw.polygon([(self.x(a), self.y(b)) for a, b in pts], fill=fill)

    def arc(self, cx, cy, rx, ry, start, end, fill, width=1.0):
        box = [self.x(cx - rx), self.y(cy - ry), self.x(cx + rx), self.y(cy + ry)]
        self.draw.arc(box, start=start, end=end, fill=fill, width=max(1, int(round(self.p(width)))))

    def pieslice(self, cx, cy, rx, ry, start, end, fill):
        box = [self.x(cx - rx), self.y(cy - ry), self.x(cx + rx), self.y(cy + ry)]
        self.draw.pieslice(box, start=start, end=end, fill=fill)

    def tw(self, text, size, family="ui", weight="regular"):
        font = get_font(family, weight, self.p(size))
        return self.draw.textlength(text, font=font) / self.s

    def text(self, x, y, text, size, color, family="ui", weight="regular", anchor="la"):
        font = get_font(family, weight, self.p(size))
        self.draw.text((self.x(x), self.y(y)), text, font=font, fill=color, anchor=anchor)

    def glow(self, cx, cy, radius, color, strength=0.3):
        d = int(round(self.p(radius * 2)))
        if d <= 0:
            return
        grad = radial_mask().resize((d, d), Image.BICUBIC)
        alpha = grad.point(lambda v: int(v * strength))
        overlay = Image.new("RGBA", (d, d), (0, 0, 0, 0))
        overlay.paste(Image.new("RGBA", (d, d), color[:3] + (255,)), (0, 0), alpha)
        alpha_paste(self.img, overlay, self.x(cx - radius), self.y(cy - radius))

    def image(self, image, x, y):
        alpha_paste(self.img, image, self.x(x), self.y(y))

    def cover(self, x, y, size, seed, radius=10):
        px_size = max(2, int(round(self.p(size))))
        img = cover_image(px_size, seed, self.p(radius))
        alpha_paste(self.img, img, self.x(x), self.y(y))


COVER_PAIRS = [
    ("#FF8A00", "#FF3D71"),
    ("#5B6CFF", "#22D3EE"),
    ("#7C3AED", "#EC4899"),
    ("#0EA5E9", "#2563EB"),
    ("#10B981", "#0D9488"),
    ("#F59E0B", "#EF4444"),
    ("#EC4899", "#8B5CF6"),
    ("#14B8A6", "#3B82F6"),
]


def cover_image(size_px: int, seed: int, radius_px: float):
    c1 = rgba(COVER_PAIRS[seed % len(COVER_PAIRS)][0])
    c2 = rgba(COVER_PAIRS[seed % len(COVER_PAIRS)][1])
    grad = Image.linear_gradient("L").resize((size_px, size_px), Image.BICUBIC).rotate(
        -35, resample=Image.BICUBIC, expand=False, fillcolor=0
    )
    img = ImageOps.colorize(grad, black=c1[:3], white=c2[:3]).convert("RGBA")
    overlay = Image.new("RGBA", (size_px, size_px), (0, 0, 0, 0))
    od = ImageDraw.Draw(overlay, "RGBA")
    od.ellipse(
        [size_px * 0.52, -size_px * 0.28, size_px * 1.38, size_px * 0.58],
        fill=(255, 255, 255, 30),
    )
    bars = [0.42, 0.72, 1.0, 0.62, 0.38]
    bw = size_px * 0.07
    gap = size_px * 0.085
    total = len(bars) * bw + (len(bars) - 1) * gap
    x0 = (size_px - total) / 2
    mid = size_px * 0.52
    for i, height in enumerate(bars):
        h = size_px * 0.36 * height
        bx = x0 + i * (bw + gap)
        od.rounded_rectangle([bx, mid - h / 2, bx + bw, mid + h / 2], radius=bw / 2, fill=(255, 255, 255, 165))
    img = Image.alpha_composite(img, overlay)
    mask = Image.new("L", (size_px, size_px), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, size_px - 1, size_px - 1], radius=radius_px, fill=255)
    img.putalpha(mask)
    return img


def draw_logo_tile(p: Painter, x, y, size, radius, pad=None, border=None):
    pad = size * 0.12 if pad is None else pad
    p.rrect(x, y, size, size, radius, fill=rgba("#121212"))
    inner = size - 2 * pad
    dim = max(2, int(round(p.p(inner))))
    logo = LOGO.resize((dim, dim), Image.LANCZOS)
    alpha_paste(p.img, logo, p.x(x + pad), p.y(y + pad))
    if border is not None:
        p.rrect(x, y, size, size, radius, outline=border, width=0.8)


def fit_text(p: Painter, text, size, weight="regular", max_w=180, family="ui"):
    if p.tw(text, size, family, weight) <= max_w:
        return text
    trimmed = text
    while len(trimmed) > 1 and p.tw(trimmed + "…", size, family, weight) > max_w:
        trimmed = trimmed[:-1]
    return trimmed.rstrip() + "…"


def wrap_lines(p: Painter, text, max_w, size, family="ui", weight="regular"):
    words = text.split()
    lines, current = [], ""
    for word in words:
        trial = (current + " " + word).strip()
        if p.tw(trial, size, family, weight) <= max_w or not current:
            current = trial
        else:
            lines.append(current)
            current = word
    if current:
        lines.append(current)
    return lines


def draw_footnote(p: Painter, t, x, y, w, text, size=11.2, line_h=13.8):
    for line in wrap_lines(p, text, w, size):
        p.text(x, y, line, size, t["sub"], anchor="la")
        y += line_h
    return y


# ---------------------------------------------------------------------------
# Vector icons (SF Symbols-like silhouettes)
# ---------------------------------------------------------------------------

def icon_play(p, cx, cy, s, color):
    r = s * 0.5
    p.poly([(cx - r * 0.42, cy - r * 0.64), (cx - r * 0.42, cy + r * 0.64), (cx + r * 0.66, cy)], fill=color)


def icon_pause(p, cx, cy, s, color):
    w = s * 0.22
    h = s * 0.78
    gap = s * 0.18
    for sign in (-1, 1):
        x = cx + sign * (gap / 2 + w / 2)
        p.rrect(x - w / 2, cy - h / 2, w, h, w * 0.32, fill=color)


def icon_prev(p, cx, cy, s, color):
    icon_pause(p, cx - s * 0.22, cy, s * 0.62, color)
    p.poly([(cx + s * 0.42, cy - s * 0.40), (cx + s * 0.42, cy + s * 0.40), (cx - s * 0.06, cy)], fill=color)


def icon_next(p, cx, cy, s, color):
    icon_pause(p, cx + s * 0.22, cy, s * 0.62, color)
    p.poly([(cx - s * 0.42, cy - s * 0.40), (cx - s * 0.42, cy + s * 0.40), (cx + s * 0.06, cy)], fill=color)


def icon_waveform(p, cx, cy, s, color):
    bars = [0.42, 0.78, 1.0, 0.64, 0.36]
    w = max(1.4, s * 0.15)
    gap = s * 0.17
    total = len(bars) * w + (len(bars) - 1) * gap
    x0 = cx - total / 2 + w / 2
    for i, height in enumerate(bars):
        h = s * height
        p.rrect(x0 + i * (w + gap) - w / 2, cy - h / 2, w, h, w / 2, fill=color)


def icon_ellipsis_circle(p, cx, cy, s, color):
    p.circle(cx, cy, s * 0.46, outline=color, width=s * 0.085)
    for dx in (-0.19, 0, 0.19):
        p.circle(cx + dx * s, cy, s * 0.062, fill=color)


def icon_chevron(p, cx, cy, s, color, direction="right", width=None):
    w = width or s * 0.17
    if direction == "updown":
        p.line([(cx - s * 0.38, cy - s * 0.14), (cx, cy - s * 0.46), (cx + s * 0.38, cy - s * 0.14)], fill=color, width=w, cap=True)
        p.line([(cx - s * 0.38, cy + s * 0.14), (cx, cy + s * 0.46), (cx + s * 0.38, cy + s * 0.14)], fill=color, width=w, cap=True)
        return
    if direction == "right":
        pts = [(cx - s * 0.22, cy - s * 0.42), (cx + s * 0.22, cy), (cx - s * 0.22, cy + s * 0.42)]
    elif direction == "left":
        pts = [(cx + s * 0.22, cy - s * 0.42), (cx - s * 0.22, cy), (cx + s * 0.22, cy + s * 0.42)]
    elif direction == "down":
        pts = [(cx - s * 0.42, cy - s * 0.2), (cx, cy + s * 0.22), (cx + s * 0.42, cy - s * 0.2)]
    else:
        pts = [(cx - s * 0.42, cy + s * 0.2), (cx, cy - s * 0.22), (cx + s * 0.42, cy + s * 0.2)]
    p.line(pts, fill=color, width=w, cap=True)


def heart_points(cx, cy, s, n=56):
    pts = []
    for i in range(n):
        angle = 2 * math.pi * i / n
        x = 16 * math.sin(angle) ** 3
        y = -(13 * math.cos(angle) - 5 * math.cos(2 * angle) - 2 * math.cos(3 * angle) - math.cos(4 * angle))
        pts.append((cx + x * s / 33.0, cy + y * s / 33.0 + s * 0.05))
    return pts


def icon_heart(p, cx, cy, s, color, filled=True):
    pts = heart_points(cx, cy, s)
    if filled:
        p.poly(pts, fill=color)
    else:
        p.line(pts + [pts[0]], fill=color, width=max(1.1, s * 0.11))


def icon_headphones(p, cx, cy, s, color):
    w = s * 0.12
    r = s * 0.42
    p.arc(cx, cy + s * 0.02, r, r, 180, 360, fill=color, width=w)
    for sign in (-1, 1):
        p.rrect(cx + sign * r - s * 0.09, cy - s * 0.03, s * 0.18, s * 0.40, s * 0.08, fill=color)


def icon_clock(p, cx, cy, s, color, fill_bg=None):
    if fill_bg is not None:
        p.circle(cx, cy, s * 0.46, fill=color)
        hand = fill_bg
    else:
        p.circle(cx, cy, s * 0.44, outline=color, width=max(1.3, s * 0.10))
        hand = color
    p.line([(cx, cy - s * 0.24), (cx, cy), (cx + s * 0.19, cy + s * 0.11)], fill=hand, width=max(1.4, s * 0.11), cap=True)


def icon_mic(p, cx, cy, s, color):
    w = max(1.2, s * 0.11)
    p.rrect(cx - s * 0.15, cy - s * 0.46, s * 0.30, s * 0.52, s * 0.15, fill=color)
    p.arc(cx, cy - s * 0.08, s * 0.29, s * 0.29, 0, 180, fill=color, width=w)
    p.line([(cx, cy + s * 0.21), (cx, cy + s * 0.40)], fill=color, width=w, cap=True)
    p.line([(cx - s * 0.19, cy + s * 0.42), (cx + s * 0.19, cy + s * 0.42)], fill=color, width=w, cap=True)


def icon_search(p, cx, cy, s, color):
    w = max(1.3, s * 0.125)
    p.circle(cx - s * 0.10, cy - s * 0.10, s * 0.29, outline=color, width=w)
    p.line([(cx + s * 0.12, cy + s * 0.12), (cx + s * 0.40, cy + s * 0.40)], fill=color, width=w, cap=True)


def icon_person(p, cx, cy, s, color, fill_bg=None):
    if fill_bg is not None:
        p.circle(cx, cy - s * 0.20, s * 0.21, fill=color)
        p.pieslice(cx, cy + s * 0.42, s * 0.42, s * 0.36, 180, 360, fill=color)
    else:
        w = max(1.3, s * 0.11)
        p.circle(cx, cy - s * 0.20, s * 0.20, outline=color, width=w)
        p.arc(cx, cy + s * 0.36, s * 0.40, s * 0.36, 180, 360, fill=color, width=w)


def icon_house(p, cx, cy, s, color, fill_bg=None):
    if fill_bg is not None:
        roof = [
            (cx, cy - s * 0.48), (cx + s * 0.48, cy - s * 0.02), (cx + s * 0.36, cy - s * 0.02),
            (cx + s * 0.36, cy + s * 0.44), (cx - s * 0.36, cy + s * 0.44), (cx - s * 0.36, cy - s * 0.02),
            (cx - s * 0.48, cy - s * 0.02),
        ]
        p.poly(roof, fill=color)
        p.rrect(cx - s * 0.09, cy + s * 0.14, s * 0.18, s * 0.30, s * 0.03, fill=fill_bg)
    else:
        w = max(1.3, s * 0.11)
        p.line([(cx - s * 0.46, cy - s * 0.02), (cx, cy - s * 0.44), (cx + s * 0.46, cy - s * 0.02)], fill=color, width=w, cap=True)
        p.line([
            (cx - s * 0.34, cy - s * 0.05), (cx - s * 0.34, cy + s * 0.42),
            (cx + s * 0.34, cy + s * 0.42), (cx + s * 0.34, cy - s * 0.05),
        ], fill=color, width=w, cap=True)


def icon_chart(p, cx, cy, s, color):
    w = max(1.3, s * 0.11)
    p.line([(cx - s * 0.42, cy - s * 0.40), (cx - s * 0.42, cy + s * 0.40), (cx + s * 0.44, cy + s * 0.40)], fill=color, width=w, cap=True)
    p.line([
        (cx - s * 0.26, cy + s * 0.16), (cx - s * 0.04, cy - s * 0.08),
        (cx + s * 0.12, cy + s * 0.04), (cx + s * 0.36, cy - s * 0.26),
    ], fill=color, width=w, cap=True)
    p.line([(cx + s * 0.16, cy - s * 0.30), (cx + s * 0.40, cy - s * 0.30), (cx + s * 0.40, cy - s * 0.08)], fill=color, width=w, cap=True)


def star4(cx, cy, r, inner=0.30):
    pts = []
    for i in range(8):
        angle = i * math.pi / 4
        radius = r if i % 2 == 0 else r * inner
        pts.append((cx + math.cos(angle) * radius, cy + math.sin(angle) * radius))
    return pts


def icon_sparkles(p, cx, cy, s, color):
    p.poly(star4(cx - s * 0.08, cy - s * 0.02, s * 0.46), fill=color)
    p.poly(star4(cx + s * 0.34, cy - s * 0.32, s * 0.17), fill=color)
    p.poly(star4(cx + s * 0.30, cy + s * 0.30, s * 0.13), fill=color)


def icon_music_list(p, cx, cy, s, color):
    w = max(1.3, s * 0.11)
    for yy in (-0.28, 0.0, 0.28):
        p.line([(cx - s * 0.42, cy + yy * s), (cx - s * 0.14, cy + yy * s)], fill=color, width=w, cap=True)
    p.rrect(cx + s * 0.20, cy - s * 0.40, s * 0.09, s * 0.52, s * 0.04, fill=color)
    p.poly([
        (cx + s * 0.20, cy - s * 0.40), (cx + s * 0.44, cy - s * 0.30),
        (cx + s * 0.44, cy - s * 0.16), (cx + s * 0.20, cy - s * 0.26),
    ], fill=color)
    p.ellipse(cx + s * 0.15, cy + s * 0.16, s * 0.16, s * 0.12, fill=color)


def icon_info(p, cx, cy, s, color):
    w = max(1.3, s * 0.10)
    p.circle(cx, cy, s * 0.44, outline=color, width=w)
    p.circle(cx, cy - s * 0.20, s * 0.065, fill=color)
    p.line([(cx, cy - s * 0.04), (cx, cy + s * 0.24)], fill=color, width=max(1.5, s * 0.12), cap=True)


def icon_wifi(p, cx, cy, s, color):
    w = max(1.2, s * 0.11)
    p.circle(cx, cy + s * 0.30, s * 0.09, fill=color)
    for r in (0.36, 0.66):
        p.arc(cx, cy + s * 0.32, s * r, s * r, 225, 315, fill=color, width=w)


def icon_speaker(p, cx, cy, s, color):
    p.rrect(cx - s * 0.44, cy - s * 0.16, s * 0.20, s * 0.32, s * 0.05, fill=color)
    p.poly([
        (cx - s * 0.26, cy - s * 0.16), (cx - s * 0.04, cy - s * 0.36),
        (cx - s * 0.04, cy + s * 0.36), (cx - s * 0.26, cy + s * 0.16),
    ], fill=color)
    w = max(1.1, s * 0.09)
    p.arc(cx + s * 0.0, cy, s * 0.28, s * 0.28, -48, 48, fill=color, width=w)
    p.arc(cx + s * 0.0, cy, s * 0.48, s * 0.48, -48, 48, fill=color, width=w)


def icon_check(p, cx, cy, s, color):
    p.line([(cx - s * 0.36, cy), (cx - s * 0.10, cy + s * 0.28), (cx + s * 0.40, cy - s * 0.30)], fill=color, width=max(1.5, s * 0.16), cap=True)


# ---------------------------------------------------------------------------
# Widget chrome (header, cards, mini player, tab bar)
# ---------------------------------------------------------------------------

def draw_live_badge(p: Painter, t, x, y, height=19.0, size=9.2):
    label = "В ЭФИРЕ"
    tw = p.tw(label, size, weight="bold")
    width = 7 + 5 + 4 + tw + 7
    p.rrect(x, y, width, height, height / 2, fill=t["live"])
    p.circle(x + 9.5, y + height / 2, 2.2, fill=rgba("#FFFFFF"))
    p.text(x + 16, y + height / 2, label, size, rgba("#FFFFFF"), weight="bold", anchor="lm")


def draw_pill_button(p: Painter, t, x, y, w, h, label, icon="heart"):
    p.rrect(x, y, w, h, h / 2, fill=t["field"], outline=t["border"], width=0.8)
    cy = y + h / 2
    tw = p.tw(label, 12.5, weight="semibold")
    content_w = 12 + 5 + tw
    sx = x + (w - content_w) / 2
    if icon == "heart":
        icon_heart(p, sx + 6, cy, 11.5, t["text"], filled=False)
    else:
        icon_headphones(p, sx + 6, cy, 12.5, t["text"])
    p.text(sx + 17, cy, label, 12.5, t["text"], weight="semibold", anchor="lm")


def pill_width(p: Painter, label: str, minimum: float = 0.0):
    return max(minimum, 12 + 5 + p.tw(label, 12.5, weight="semibold") + 24)


def draw_chip(p: Painter, t, x, y, w, h, label, selected):
    if selected:
        p.rrect(x, y, w, h, h / 2, fill=t["accent"])
        color = t["on_accent"]
    else:
        p.rrect(x, y, w, h, h / 2, fill=t["field"], outline=t["border"], width=0.9)
        color = t["text"]
    p.text(x + w / 2, y + h / 2, label, 13.5, color, weight="semibold", anchor="mm")


def draw_header(p: Painter, t, title=None):
    for i, color in enumerate(("#FF5F57", "#FEBC2E", "#28C840")):
        p.circle(21 + i * 20, 24, 6.2, fill=rgba(color), outline=(0, 0, 0, 55), width=0.7)
    if title is None:
        draw_logo_tile(p, 66, 11, 26, 8, pad=4.2, border=None)
        p.text(98, 24, "Radio Medved", 20.5, t["text"], family="fig", weight="ExtraBold", anchor="lm")
        icon_waveform(p, 330, 24, 17, t["accent_text"])
        icon_ellipsis_circle(p, 374, 24, 17, t["text"])
    else:
        icon_chevron(p, 74, 24, 15, t["accent_text"], "left", width=2.0)
        if title.isascii():
            p.text(94, 24, title, 20.5, t["text"], family="fig", weight="ExtraBold", anchor="lm")
        else:
            p.text(94, 24, title, 20.0, t["text"], weight="bold", anchor="lm")
        if title != "Эквалайзер":
            icon_waveform(p, 374, 24, 17, t["accent_text"])


def draw_miniplayer(p: Painter, t):
    y = 657
    p.rect(0, y, WW, 54, fill=t["elev"])
    p.rect(0, y, WW, 1, fill=t["border"])
    draw_logo_tile(p, 16, y + 9, 36, 10, pad=6, border=None)
    p.text(62, y + 19, "Blood In Your Eyes", 13.8, t["text"], weight="semibold", anchor="lm")
    p.text(62, y + 36, "TOVE LO", 11.5, t["sub"], weight="regular", anchor="lm")
    icon_pause(p, 374, y + 27, 14, t["text"])


def draw_tabbar(p: Painter, t, selected="home"):
    y = 711
    p.rect(0, y, WW, 57, fill=t["elev"])
    p.rect(0, y, WW, 1, fill=t["border"])
    tabs = [("home", "Главная"), ("history", "История"), ("podcasts", "Подкасты"), ("search", "Поиск"), ("profile", "Профиль")]
    for i, (key, label) in enumerate(tabs):
        cx = WW / 5 * (i + 0.5)
        sel = key == selected
        color = t["accent_text"] if sel else t["sub"]
        iy = y + 19
        s = 17
        if key == "home":
            icon_house(p, cx, iy, s, color, fill_bg=t["elev"] if sel else None)
        elif key == "history":
            icon_clock(p, cx, iy, s, color, fill_bg=t["elev"] if sel else None)
        elif key == "podcasts":
            icon_mic(p, cx, iy, s * 0.95, color)
        elif key == "search":
            icon_search(p, cx, iy, s, color)
        else:
            icon_person(p, cx, iy, s, color, fill_bg=t["elev"] if sel else None)
        p.text(cx, y + 40, label, 10.8, color, weight="semibold" if sel else "medium", anchor="mm")


# ---------------------------------------------------------------------------
# Screens
# ---------------------------------------------------------------------------

def draw_home(p: Painter, t):
    draw_header(p, t, None)
    x0, w0 = 16, 372

    # Live card
    card_y, card_h = 50, 240
    p.rrect(x0, card_y, w0, card_h, 20, fill=t["elev"], outline=t["border"], width=1)

    sx, sy, sw, sh = 30, 62, 344, 40
    p.rrect(sx, sy, sw, sh, 11, fill=t["field"], outline=t["border"], width=1)
    half = (sw - 4) / 2
    if not t["dark"]:
        shadow = Image.new("RGBA", p.img.size, (0, 0, 0, 0))
        sd = ImageDraw.Draw(shadow)
        sd.rounded_rectangle([p.x(sx + 2), p.y(sy + 3.5), p.x(sx + 2 + half), p.y(sy + sh - 0.5)], radius=p.p(9), fill=(0, 0, 0, 42))
        shadow = shadow.filter(ImageFilter.GaussianBlur(p.p(2.2)))
        p.img.alpha_composite(shadow)
    p.rrect(sx + 2, sy + 2, half, sh - 4, 9, fill=t["seg"])
    p.text(sx + 2 + half / 2, sy + sh / 2, "Radio Medved", 13.5, t["text"], weight="semibold", anchor="mm")
    p.text(sx + 2 + half + half / 2, sy + sh / 2, "Zoomer Radio", 13.5, t["sub"], weight="semibold", anchor="mm")

    draw_logo_tile(p, 30, 112, 96, 18, pad=11, border=None)
    draw_live_badge(p, t, 36, 118)

    ix = 138
    p.text(ix, 105, "Blood In Your Eyes", 20, t["text"], family="fig", weight="ExtraBold", anchor="la")
    p.text(ix, 135, "TOVE LO", 13.5, t["sub"], weight="regular", anchor="la")
    p.circle(ix + 22, 176, 22, fill=t["accent"])
    icon_play(p, ix + 23.5, 176, 15, t["on_accent"])
    p.text(ix + 52, 176, "Слушать эфир", 13.5, t["sub"], weight="semibold", anchor="lm")
    fav_w = pill_width(p, "В избранное", minimum=112)
    prev_w = pill_width(p, "Превью", minimum=82)
    draw_pill_button(p, t, ix, 201, fav_w, 34, "В избранное", "heart")
    draw_pill_button(p, t, ix + fav_w + 8, 201, prev_w, 34, "Превью", "headphones")

    # Quality menu row
    q_text = "Качество: AAC 320"
    p.text(30, 262, q_text, 13.5, t["accent_text"], weight="semibold", anchor="lm")
    qw = p.tw(q_text, 13.5, weight="semibold")
    icon_chevron(p, 30 + qw + 10, 262, 8, t["accent_text"], "updown", width=1.8)

    # Sections
    p.text(18, 305, "Разделы", 20, t["text"], weight="bold", anchor="la")
    tiles = [
        ("История", "clock"), ("Чарт", "chart"), ("Новинки", "sparkles"), ("Подкасты", "mic"),
        ("Избранное", "heart"), ("Тест треков", "music_list"), ("Эквалайзер", "waveform"), ("О проекте", "info"),
    ]
    grid_y, tile_h, gap = 337, 52, 8
    for i, (label, icon) in enumerate(tiles):
        col, row = i % 2, i // 2
        tx = 16 + col * (182 + 8)
        ty = grid_y + row * (tile_h + gap)
        p.rrect(tx, ty, 182, tile_h, 16, fill=t["elev"], outline=t["border"], width=1)
        p.rrect(tx + 10, ty + 11, 30, 30, 9, fill=t["field"])
        icx, icy = tx + 25, ty + 26
        if icon == "clock":
            icon_clock(p, icx, icy, 15, t["accent_text"])
        elif icon == "chart":
            icon_chart(p, icx, icy, 15, t["accent_text"])
        elif icon == "sparkles":
            icon_sparkles(p, icx, icy, 15, t["accent_text"])
        elif icon == "mic":
            icon_mic(p, icx, icy, 14, t["accent_text"])
        elif icon == "heart":
            icon_heart(p, icx, icy, 14, t["accent_text"], filled=True)
        elif icon == "music_list":
            icon_music_list(p, icx, icy, 15, t["accent_text"])
        elif icon == "waveform":
            icon_waveform(p, icx, icy, 14, t["accent_text"])
        else:
            icon_info(p, icx, icy, 15, t["accent_text"])
        p.text(tx + 48, ty + tile_h / 2, label, 13.5, t["text"], weight="semibold", anchor="lm")

    # LAN Sync card (compact)
    lx, ly, lw, lh = 16, 582, 372, 64
    p.rrect(lx, ly, lw, lh, 16, fill=t["elev"], outline=t["border"], width=1)
    p.rrect(lx + 10, ly + 16, 32, 32, 10, fill=t["field"])
    icon_wifi(p, lx + 26, ly + 31, 15, t["accent_text"])
    p.text(lx + 52, ly + 16, "Локальная сеть", 14.5, t["text"], weight="semibold", anchor="lm")
    p.text(lx + 52, ly + 33, "Синхронизация включена · 2 устройства рядом", 11.2, t["sub"], anchor="lm")
    p.text(lx + 52, ly + 48, "Pixel 6 (Android) · iPhone 15 (iOS) · без шифрования", 10.6, t["muted"], anchor="lm")
    # count badge
    bx, by, bw, bh = lx + lw - 12 - 26, ly + 11, 26, 22
    p.rrect(bx, by, bw, bh, 11, fill=t["tint"])
    p.text(bx + bw / 2, by + bh / 2, "2", 11.8, t["accent_text"], weight="bold", anchor="mm")

    draw_miniplayer(p, t)
    draw_tabbar(p, t, "home")


def draw_player(p: Painter, t):
    draw_header(p, t, "Плеер")
    cx = 202

    draw_logo_tile(p, cx - 86, 62, 172, 26, pad=24, border=t["border"])
    draw_live_badge(p, t, cx - 76, 72, height=20, size=9.6)

    p.text(cx, 246, "Blood In Your Eyes", 23, t["text"], family="fig", weight="ExtraBold", anchor="ma")
    p.text(cx, 280, "TOVE LO", 13.5, t["sub"], weight="regular", anchor="ma")
    p.text(cx, 299, "Radio Medved · AAC 320", 12.5, t["accent_text"], weight="semibold", anchor="ma")

    cy = 364
    icon_prev(p, 128, cy, 18, t["text"])
    p.circle(cx, cy, 34, fill=t["accent"])
    icon_pause(p, cx, cy, 25, t["on_accent"])
    icon_next(p, 276, cy, 18, t["text"])

    chip_y, chip_h = 414, 44
    w1 = p.tw("Radio Medved", 13.5, weight="semibold") + 34
    w2 = p.tw("Zoomer Radio", 13.5, weight="semibold") + 34
    start_x = (WW - (w1 + 10 + w2)) / 2
    draw_chip(p, t, start_x, chip_y, w1, chip_h, "Radio Medved", True)
    draw_chip(p, t, start_x + w1 + 10, chip_y, w2, chip_h, "Zoomer Radio", False)

    # Volume card
    vx, vy, vw, vh = 20, 472, 364, 96
    p.rrect(vx, vy, vw, vh, 16, fill=t["elev"], outline=t["border"], width=1)
    row_y = vy + 27
    icon_speaker(p, vx + 20, row_y, 15, t["sub"])
    sx0, sx1 = vx + 44, vx + 284
    p.rrect(sx0, row_y - 2, sx1 - sx0, 4, 2, fill=t["track"])
    frac = 0.8
    p.rrect(sx0, row_y - 2, (sx1 - sx0) * frac, 4, 2, fill=t["accent"])
    p.circle(sx0 + (sx1 - sx0) * frac, row_y, 8.5, fill=rgba("#FFFFFF"))
    p.text(vx + vw - 14, row_y, "80%", 11.5, t["sub"], weight="medium", anchor="rm")
    p.text(vx + 12, vy + 52, "Уровень радио синхронизируется с аккаунтом. Системная", 11.0, t["sub"], anchor="la")
    p.text(vx + 12, vy + 67, "громкость и аудиовыход — в Пункте управления macOS.", 11.0, t["sub"], anchor="la")

    # Equalizer button
    by, bh = 582, 46
    p.rrect(20, by, 364, bh, bh / 2, fill=t["field"], outline=t["border"], width=1)
    label = "Открыть эквалайзер"
    tw = p.tw(label, 15, weight="semibold")
    content_w = 17 + 8 + tw
    sx = cx - content_w / 2
    icon_waveform(p, sx + 8.5, by + bh / 2, 17, t["text"])
    p.text(sx + 25.5, by + bh / 2, label, 15, t["text"], weight="semibold", anchor="lm")

    p.text(cx, 646, "Системная громкость, вывод звука и экран блокировки Mac", 11.0, t["sub"], anchor="ma")
    p.text(cx, 660, "управляются в Пункте управления macOS.", 11.0, t["sub"], anchor="ma")

    draw_tabbar(p, t, "home")


def draw_equalizer(p: Painter, t):
    draw_header(p, t, "Эквалайзер")
    x, w = 16, 372
    inner_x = x + 14
    cursor = 46.0

    p.text(x + 4, cursor, "Обработка звука", 12.8, t["sub"], weight="semibold", anchor="la")
    cursor += 18
    card_h = 62
    p.rrect(x, cursor, w, card_h, 18, fill=t["elev"], outline=t["border"], width=1)
    label_y = cursor + 19
    p.text(inner_x, label_y, "Эквалайзер", 15, t["text"], weight="semibold", anchor="lm")
    tx, ty, tw_, th_ = x + w - 14 - 44, label_y - 12, 44, 24
    p.rrect(tx, ty, tw_, th_, 12, fill=t["accent"])
    p.circle(tx + tw_ - 12, ty + 12, 9.5, fill=rgba("#FFFFFF"))
    np_y = cursor + 43
    icon_speaker(p, inner_x + 6, np_y, 12.5, t["accent_text"])
    p.text(inner_x + 18, np_y, "Сейчас играет: Blood In Your Eyes", 12, t["sub"], anchor="lm")
    cursor += card_h + 4

    cursor = draw_footnote(
        p, t, x + 4, cursor, w - 8,
        "10-полосный эквалайзер в реальном времени для эфира, подкастов и превью. "
        "Настройки сохраняются на устройстве и синхронизируются с устройствами Radio Medved в локальной сети.",
        size=11.0, line_h=13.4,
    )
    cursor += 8

    p.text(x + 4, cursor, "Пресет", 12.8, t["sub"], weight="semibold", anchor="la")
    cursor += 18
    p.rrect(x, cursor, w, 40, 16, fill=t["elev"], outline=t["border"], width=1)
    p.text(inner_x, cursor + 20, "Пресет", 15, t["text"], anchor="lm")
    preset = "Bass Boost"
    pw = p.tw(preset, 13.5, weight="semibold")
    p.text(x + w - 14 - 18, cursor + 20, preset, 13.5, t["accent_text"], weight="semibold", anchor="rm")
    icon_chevron(p, x + w - 14 - 5, cursor + 20, 8, t["accent_text"], "updown", width=1.8)
    cursor += 40 + 8

    p.text(x + 4, cursor, "Полосы, Гц", 12.8, t["sub"], weight="semibold", anchor="la")
    cursor += 18
    bands_h = 164
    p.rrect(x, cursor, w, bands_h, 18, fill=t["elev"], outline=t["border"], width=1)
    gains = [7.0, 6.0, 4.5, 2.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
    labels = ["32", "64", "125", "250", "500", "1K", "2K", "4K", "8K", "16K"]
    col_w = (w - 16) / 10
    track_top, track_h = cursor + 30, 102
    y_zero = track_top + track_h * 0.5
    for i, (gain, label) in enumerate(zip(gains, labels)):
        ccx = x + 8 + col_w * (i + 0.5)
        db_text = f"{gain:+.1f}" if abs(gain) >= 0.05 else "+0.0"
        p.text(ccx, cursor + 15, db_text, 10.4, t["accent_text"] if abs(gain) > 0.05 else t["sub"], weight="semibold", anchor="mm")
        frac = (gain + 12.0) / 24.0
        y_knob = track_top + (1 - frac) * track_h
        p.rrect(ccx - 2.5, track_top, 5, track_h, 2.5, fill=t["track"])
        top, bottom = min(y_knob, y_zero), max(y_knob, y_zero)
        if bottom - top > 1.0:
            p.rrect(ccx - 2.5, top, 5, bottom - top, 2.5, fill=t["accent"])
        p.circle(ccx, y_knob, 9.0, fill=t["accent"])
        p.circle(ccx, y_knob, 3.3, fill=t["elev"])
        p.text(ccx, cursor + bands_h - 15, label, 10.4, t["sub"], weight="medium", anchor="mm")
    cursor += bands_h + 4

    cursor = draw_footnote(
        p, t, x + 4, cursor, w - 8,
        "Потяните ползунок вверх или вниз. Доступны значения от −12 до +12 дБ.",
        size=11.0, line_h=13.4,
    )
    cursor += 8

    p.text(x + 4, cursor, "Уровень", 12.8, t["sub"], weight="semibold", anchor="la")
    cursor += 18
    p.rrect(x, cursor, w, 52, 16, fill=t["elev"], outline=t["border"], width=1)
    p.text(inner_x, cursor + 16, "Предусилитель", 15, t["text"], anchor="lm")
    p.text(x + w - 14, cursor + 16, "-2.0", 13.5, t["sub"], weight="semibold", anchor="rm")
    sy = cursor + 37
    sx0, sx1 = inner_x, x + w - 14
    p.rrect(sx0, sy - 2, sx1 - sx0, 4, 2, fill=t["track"])
    frac = (-2.0 + 12.0) / 18.0
    p.rrect(sx0, sy - 2, (sx1 - sx0) * frac, 4, 2, fill=t["accent"])
    p.circle(sx0 + (sx1 - sx0) * frac, sy, 8.2, fill=rgba("#FFFFFF"))
    cursor += 52 + 4

    cursor = draw_footnote(
        p, t, x + 4, cursor, w - 8,
        "Уменьшите уровень, если после подъёма полос звук искажается.",
        size=11.0, line_h=13.4,
    )
    cursor += 8

    p.rrect(x, cursor, w, 42, 16, fill=t["elev"], outline=t["border"], width=1)
    p.text(202, cursor + 21, "Сбросить настройки эквалайзера", 15, t["accent_text"], weight="semibold", anchor="mm")
    cursor += 42 + 2

    cursor = draw_footnote(
        p, t, x + 4, cursor, w - 8,
        "Сброс выключит эквалайзер и вернёт пресет Flat.",
        size=11.0, line_h=13.4,
    )
    assert cursor <= 650, f"Equalizer content overflows: {cursor}"

    draw_miniplayer(p, t)
    draw_tabbar(p, t, "home")


def draw_history(p: Painter, t):
    draw_header(p, t, "История")
    x, w = 16, 372

    # Controls card
    cy, ch = 50, 148
    p.rrect(x, cy, w, ch, 18, fill=t["elev"], outline=t["border"], width=1)
    sx, sy, sw, sh = 28, 62, 344, 40
    p.rrect(sx, sy, sw, sh, 11, fill=t["field"], outline=t["border"], width=1)
    half = (sw - 4) / 2
    p.rrect(sx + 2, sy + 2, half, sh - 4, 9, fill=t["seg"])
    p.text(sx + 2 + half / 2, sy + sh / 2, "Radio Medved", 13.5, t["text"], weight="semibold", anchor="mm")
    p.text(sx + 2 + half + half / 2, sy + sh / 2, "Zoomer Radio", 13.5, t["sub"], weight="semibold", anchor="mm")

    dy = 128
    icon_chevron(p, 41, dy, 13, t["sub"], "left", width=2.0)
    p.text(202, dy - 9, "Сегодня", 15, t["text"], weight="semibold", anchor="mm")
    p.text(202, dy + 8, "2026-12-28", 11.5, t["sub"], anchor="mm")
    icon_chevron(p, 363, dy, 13, t["sub"], "right", width=2.0)

    hy = 179
    h_text = "Время: Весь день"
    p.text(30, hy, h_text, 13.5, t["accent_text"], weight="semibold", anchor="lm")
    hw = p.tw(h_text, 13.5, weight="semibold")
    icon_chevron(p, 30 + hw + 10, hy, 8, t["accent_text"], "updown", width=1.8)

    # History rows (real recent Radio Medved tracks, Moscow time, 28.12.2026)
    tracks = [
        ("02:10", "We Are Legends", "HARDWELL/KAAZE"),
        ("02:08", "I Want You", "LA FUENTE/2026"),
        ("02:06", "Won't Look Back", "DUKE DUMONT"),
        ("02:05", "blackout blackout", "ALL THINGS BREAK"),
        ("02:03", "Blue Moon", "ZARA LARSSON/OSKAR ANDERSSON"),
        ("02:01", "Party", "TROYE SIVAN"),
        ("01:59", "Lullaby", "REPIET"),
    ]
    ly, row_h = 208, 58
    lh = len(tracks) * row_h + 8
    p.rrect(x, ly, w, lh, 18, fill=t["elev"], outline=t["border"], width=1)
    for i, (time, title, artist) in enumerate(tracks):
        ry = ly + 4 + i * row_h
        p.text(24, ry + row_h / 2, time, 11.4, t["accent_text"], weight="semibold", anchor="lm")
        p.cover(64, ry + 8, 42, (len(title) + i * 3) % len(COVER_PAIRS), radius=10)
        tx = 116
        p.text(tx, ry + 21, fit_text(p, title, 13.8, "semibold", max_w=200), 13.8, t["text"], weight="semibold", anchor="lm")
        p.text(tx, ry + 38, fit_text(p, artist, 12.0, "regular", max_w=200), 12.0, t["sub"], weight="regular", anchor="lm")
        icon_play(p, 336, ry + row_h / 2, 12, t["accent_text"])
        icon_chevron(p, 363, ry + row_h / 2, 9.5, t["muted"], "right", width=1.7)
        if i < len(tracks) - 1:
            p.rect(tx, ry + row_h - 0.4, w - 116 - 12, 0.8, fill=t["border"])

    list_bottom = ly + lh
    draw_footnote(p, t, x + 4, list_bottom + 10, w - 8, "7 треков · Сегодня · Europe/Moscow", size=11.2, line_h=13.5)

    draw_miniplayer(p, t)
    draw_tabbar(p, t, "history")


# ---------------------------------------------------------------------------
# Desktop, menu bar, widget frame
# ---------------------------------------------------------------------------

def vertical_gradient(w, h, stops):
    strip = Image.new("RGB", (1, h))
    px = strip.load()
    parsed = [(pos, rgba(color)) for pos, color in stops]
    for yy in range(h):
        t = yy / max(1, h - 1)
        for i in range(len(parsed) - 1):
            p0, c0 = parsed[i]
            p1, c1 = parsed[i + 1]
            if p0 <= t <= p1 or i == len(parsed) - 2:
                f = min(max((t - p0) / max(1e-6, p1 - p0), 0.0), 1.0)
                px[0, yy] = (
                    int(c0[0] + (c1[0] - c0[0]) * f),
                    int(c0[1] + (c1[1] - c0[1]) * f),
                    int(c0[2] + (c1[2] - c0[2]) * f),
                )
                break
    return strip.resize((w, h), Image.BICUBIC)


def add_blob(img, cx, cy, radius, color, strength, blur=0.0):
    d = int(radius * 2)
    grad = radial_mask().resize((d, d), Image.BICUBIC)
    alpha = grad.point(lambda v: int(v * strength))
    if blur > 0:
        alpha = alpha.filter(ImageFilter.GaussianBlur(blur))
    overlay = Image.new("RGBA", (d, d), (0, 0, 0, 0))
    overlay.paste(Image.new("RGBA", (d, d), color[:3] + (255,)), (0, 0), alpha)
    alpha_paste(img, overlay, cx - radius, cy - radius)


def make_backdrop(dark: bool):
    canvas_w, canvas_h = W * SS, H * SS
    if dark:
        base = vertical_gradient(canvas_w, canvas_h, [(0.0, "#0d1422"), (0.45, "#19152e"), (1.0, "#0b1018")])
    else:
        base = vertical_gradient(canvas_w, canvas_h, [(0.0, "#d5e0f1"), (0.5, "#ede8e2"), (1.0, "#d9e2ee")])
    canvas = base.convert("RGBA")
    if dark:
        add_blob(canvas, 790 * SS, 170 * SS, 440 * SS, rgba("#FF8A00"), 0.34)
        add_blob(canvas, 170 * SS, 820 * SS, 540 * SS, rgba("#5B3FD6"), 0.46)
        add_blob(canvas, 880 * SS, 910 * SS, 400 * SS, rgba("#1D6F8A"), 0.34)
        add_blob(canvas, 130 * SS, 120 * SS, 320 * SS, rgba("#3B82F6"), 0.24)
    else:
        add_blob(canvas, 810 * SS, 160 * SS, 470 * SS, rgba("#FFC48A"), 0.62)
        add_blob(canvas, 130 * SS, 840 * SS, 540 * SS, rgba("#A9BBFF"), 0.58)
        add_blob(canvas, 890 * SS, 930 * SS, 410 * SS, rgba("#FFC7D6"), 0.55)
    return canvas


def draw_menubar(canvas, dark: bool):
    p = Painter(canvas, offset=(0, 0), scale=SS)
    bar_h = 28
    if dark:
        p.rect(0, 0, W, bar_h, fill=rgba("#15151c"))
        p.rect(0, bar_h, W, 0.8, fill=rgba("#2f2f37"))
        text_col = rgba("#F2F2F6")
        highlight = rgba("#34343d")
    else:
        p.rect(0, 0, W, bar_h, fill=rgba("#f5f5f8"))
        p.rect(0, bar_h, W, 0.8, fill=rgba("#d3d3d9"))
        text_col = rgba("#1C1C1E")
        highlight = rgba("#e0e0e5")

    p.text(20, 14, "Radio Medved", 12.8, text_col, weight="bold", anchor="lm")
    mx = 20 + p.tw("Radio Medved", 12.8, weight="bold") + 20
    for item in ("Эфир", "Вид", "Окно", "Справка"):
        p.text(mx, 14, item, 12.8, text_col, anchor="lm")
        mx += p.tw(item, 12.8) + 20

    rx = W - 18
    time_text = "Пн, 28 дек. 02:10"
    p.text(rx, 14, time_text, 12.8, text_col, weight="medium", anchor="rm")
    rx -= p.tw(time_text, 12.8, weight="medium") + 16

    bx, by = rx - 24, 8
    p.rrect(bx, by, 22, 11, 3, outline=text_col, width=1.2)
    p.rrect(bx + 2.2, by + 2.2, 15, 6.6, 1.5, fill=text_col)
    p.rect(bx + 22.7, by + 3.2, 1.8, 4.6, fill=text_col)
    rx = bx - 16
    icon_wifi(p, rx - 8, 13, 13, text_col)
    rx = rx - 8 - 22
    # Menu bar extra (Radio Medved waveform) highlighted.
    cx = rx - 8
    p.rrect(cx - 14, 3, 28, 22, 6, fill=highlight)
    icon_waveform(p, cx, 14, 14, text_col)


def add_window_shadow(canvas, dark: bool):
    wx, wy, w, h = WIDGET_X, WIDGET_Y, WIDGET_W, WIDGET_H
    radius = 20 * ZOOM
    big = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    bd = ImageDraw.Draw(big)
    bd.rounded_rectangle(
        [(wx + 2) * SS, (wy + 18) * SS, (wx + w - 2) * SS, (wy + h + 26) * SS],
        radius=radius * SS, fill=(0, 0, 0, 150 if dark else 72),
    )
    big = big.filter(ImageFilter.GaussianBlur(34 * SS))
    canvas.alpha_composite(big)
    near = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    nd = ImageDraw.Draw(near)
    nd.rounded_rectangle(
        [(wx + 1) * SS, (wy + 5) * SS, (wx + w - 1) * SS, (wy + h + 8) * SS],
        radius=radius * SS, fill=(0, 0, 0, 88 if dark else 42),
    )
    near = near.filter(ImageFilter.GaussianBlur(9 * SS))
    canvas.alpha_composite(near)


def render_widget(canvas, theme, draw_fn):
    wx, wy, w, h = WIDGET_X, WIDGET_Y, WIDGET_W, WIDGET_H
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    p = Painter(layer, offset=(wx * SS, wy * SS), scale=ZOOM * SS)
    p.rrect(0, 0, WW, WH, 20, fill=theme["bg"])
    p.glow(202, -36, 310, rgba("#FF8A00"), 0.36 if theme["dark"] else 0.15)
    draw_fn(p, theme)

    mask = Image.new("L", canvas.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [wx * SS, wy * SS, (wx + w) * SS, (wy + h) * SS],
        radius=20 * ZOOM * SS, fill=255,
    )
    layer.putalpha(ImageChops.multiply(layer.getchannel("A"), mask))
    canvas.alpha_composite(layer)

    border_painter = Painter(canvas, offset=(wx * SS, wy * SS), scale=ZOOM * SS)
    border_color = rgba("#3a3a40") if theme["dark"] else rgba("#d2d2d8")
    border_painter.rrect(0, 0, WW, WH, 20, outline=border_color, width=0.85)


def render_mockup(filename: str, dark: bool, draw_fn):
    theme = make_theme(dark)
    canvas = make_backdrop(dark)
    add_window_shadow(canvas, dark)
    render_widget(canvas, theme, draw_fn)
    draw_menubar(canvas, dark)
    final = canvas.convert("RGB").resize((W, H), Image.LANCZOS)
    os.makedirs(OUT_DIR, exist_ok=True)
    path = os.path.join(OUT_DIR, filename)
    final.save(path, optimize=True)
    print(f"wrote {path} ({final.size[0]}x{final.size[1]})")


def main():
    render_mockup("macos-home-dark.png", True, draw_home)
    render_mockup("macos-home-light.png", False, draw_home)
    render_mockup("macos-player.png", True, draw_player)
    render_mockup("macos-equalizer.png", True, draw_equalizer)
    render_mockup("macos-history.png", True, draw_history)


if __name__ == "__main__":
    main()

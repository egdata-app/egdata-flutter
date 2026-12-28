use gpui::{Hsla, hsla};

/// Convert CSS `hsl(H S% L% / A)` directly into GPUI `Hsla`.
pub fn css_hsla(h_deg: f32, s_pct: f32, l_pct: f32, a: f32) -> Hsla {
    hsla(h_deg / 360.0, s_pct / 100.0, l_pct / 100.0, a)
}

pub fn css_hsl(h_deg: f32, s_pct: f32, l_pct: f32) -> Hsla {
    css_hsla(h_deg, s_pct, l_pct, 1.0)
}

/// Convert `#RRGGBB` + alpha into `Hsla`.
pub fn hex_alpha(hex: u32, a: f32) -> Hsla {
    let rgba = gpui::Rgba {
        r: ((hex >> 16) & 0xff) as f32 / 255.0,
        g: ((hex >> 8) & 0xff) as f32 / 255.0,
        b: (hex & 0xff) as f32 / 255.0,
        a,
    };
    rgba.into()
}

pub fn hex(h: u32) -> Hsla {
    hex_alpha(h, 1.0)
}

// Font family names matching the embedded TTF files.
pub const FONT_SANS: &str = "Plus Jakarta Sans";
pub const FONT_DISPLAY: &str = "Sora";
pub const FONT_MONO: &str = "JetBrains Mono";

// Exact egdata.app dark palette from desktop/src/renderer/styles.css
pub fn background() -> Hsla {
    css_hsl(224.0, 18.0, 9.0)
}

pub fn foreground() -> Hsla {
    css_hsl(220.0, 20.0, 95.0)
}

pub fn muted() -> Hsla {
    css_hsl(224.0, 14.0, 16.0)
}

pub fn muted_foreground() -> Hsla {
    css_hsl(220.0, 12.0, 64.0)
}

pub fn popover() -> Hsla {
    css_hsl(224.0, 16.0, 12.0)
}

pub fn card() -> Hsla {
    css_hsla(224.0, 16.0, 12.5, 0.85)
}

pub fn card_solid() -> Hsla {
    css_hsl(224.0, 16.0, 12.5)
}

pub fn card_header() -> Hsla {
    css_hsla(224.0, 16.0, 11.0, 0.7)
}

pub fn card_subsurface() -> Hsla {
    css_hsl(224.0, 16.0, 10.5)
}

pub fn border() -> Hsla {
    css_hsla(224.0, 14.0, 20.0, 0.6)
}

pub fn border_subtle() -> Hsla {
    css_hsla(224.0, 14.0, 20.0, 0.45)
}

pub fn border_strong() -> Hsla {
    css_hsl(224.0, 14.0, 22.0)
}

pub fn border_hover() -> Hsla {
    css_hsl(224.0, 14.0, 28.0)
}

pub fn primary() -> Hsla {
    css_hsl(204.0, 100.0, 52.0)
}

pub fn primary_hover() -> Hsla {
    css_hsl(204.0, 100.0, 58.0)
}

pub fn primary_foreground() -> Hsla {
    css_hsl(224.0, 22.0, 8.0)
}

pub fn primary_soft() -> Hsla {
    css_hsla(204.0, 100.0, 52.0, 0.14)
}

pub fn primary_tint() -> Hsla {
    css_hsla(204.0, 100.0, 52.0, 0.08)
}

pub fn primary_border() -> Hsla {
    css_hsla(204.0, 100.0, 52.0, 0.35)
}

pub fn secondary() -> Hsla {
    css_hsl(224.0, 14.0, 18.0)
}

pub fn accent() -> Hsla {
    css_hsl(224.0, 14.0, 19.0)
}

pub fn sidebar() -> Hsla {
    css_hsl(224.0, 16.0, 11.0)
}

pub fn sidebar_nav_bg() -> Hsla {
    css_hsla(224.0, 16.0, 11.0, 0.92)
}

pub fn sidebar_accent() -> Hsla {
    css_hsl(224.0, 14.0, 18.0)
}

pub fn group_header_bg() -> Hsla {
    css_hsla(224.0, 14.0, 15.0, 0.55)
}

pub fn row_hover() -> Hsla {
    css_hsla(224.0, 14.0, 18.0, 0.45)
}

pub fn icon_tile_bg() -> Hsla {
    css_hsla(224.0, 16.0, 16.0, 0.8)
}

pub fn icon_tile_border() -> Hsla {
    hex_alpha(0xffffff, 0.10)
}

// Semantic status colors
pub fn emerald() -> Hsla {
    hex(0x34d399)
}

pub fn emerald_bg() -> Hsla {
    hex_alpha(0x10b981, 0.14)
}

pub fn emerald_border() -> Hsla {
    hex_alpha(0x10b981, 0.35)
}

pub fn amber() -> Hsla {
    hex(0xfcd34d)
}

pub fn amber_bg() -> Hsla {
    hex_alpha(0xf59e0b, 0.13)
}

pub fn amber_border() -> Hsla {
    hex_alpha(0xf59e0b, 0.35)
}

pub fn danger_text() -> Hsla {
    hex(0xfca5a5)
}

pub fn danger_bg() -> Hsla {
    hex_alpha(0xde3535, 0.14)
}

pub fn danger_bg_hover() -> Hsla {
    hex_alpha(0xde3535, 0.24)
}

pub fn danger_panel_bg() -> Hsla {
    css_hsla(0.0, 72.0, 54.0, 0.06)
}

pub fn danger_border() -> Hsla {
    hex_alpha(0xde3535, 0.38)
}

pub fn destructive() -> Hsla {
    css_hsl(0.0, 72.0, 54.0)
}

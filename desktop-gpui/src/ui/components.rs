use std::cell::Cell;
use std::rc::Rc;

use gpui::prelude::FluentBuilder;
use gpui::{
    AnyElement, Bounds, ClickEvent, Corners, DispatchPhase, Div, ElementId, FontWeight, Hsla,
    InteractiveElement, IntoElement, MouseButton, MouseDownEvent, MouseMoveEvent, MouseUpEvent,
    ParentElement, Pixels, ScrollHandle, SharedString, StatefulInteractiveElement, Styled, Window,
    canvas, div, fill, point, px, size, svg,
};

use crate::app_state::{ResultSummary, format_timestamp_short};
use crate::theme;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ButtonTone {
    Primary,
    Quiet,
    Danger,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DotState {
    Good,
    Busy,
    Warn,
    Bad,
}

pub fn icon_svg(name: &'static str, size_px: f32, color: Hsla) -> impl IntoElement {
    let path: SharedString = format!("icons/{name}.svg").into();
    svg()
        .path(path)
        .w(px(size_px))
        .h(px(size_px))
        .flex_none()
        .text_color(color)
}

pub fn icon_tile(name: &'static str, danger: bool) -> Div {
    let (bg, border, fg) = if danger {
        (theme::danger_bg(), theme::danger_border(), theme::danger_text())
    } else {
        (
            theme::icon_tile_bg(),
            theme::icon_tile_border(),
            theme::primary(),
        )
    };
    div()
        .w(px(34.0))
        .h(px(34.0))
        .flex_none()
        .flex()
        .items_center()
        .justify_center()
        .rounded(px(8.0))
        .border_1()
        .border_color(border)
        .bg(bg)
        .child(icon_svg(name, 16.0, fg))
}

pub fn status_dot(state: DotState) -> Div {
    let (core, halo) = match state {
        DotState::Good => (theme::emerald(), theme::hex_alpha(0x34d399, 0.18)),
        DotState::Busy => (theme::primary(), theme::css_hsla(204.0, 100.0, 52.0, 0.24)),
        DotState::Warn => (theme::amber(), theme::hex_alpha(0xfcd34d, 0.18)),
        DotState::Bad => (theme::destructive(), theme::hex_alpha(0xde3535, 0.22)),
    };
    div()
        .w(px(14.0))
        .h(px(14.0))
        .flex_none()
        .flex()
        .items_center()
        .justify_center()
        .rounded_full()
        .bg(halo)
        .child(div().w(px(8.0)).h(px(8.0)).rounded_full().bg(core))
}

pub fn action_button(
    id: impl Into<ElementId>,
    label: impl Into<SharedString>,
    icon: Option<&'static str>,
    tone: ButtonTone,
    disabled: bool,
    count_badge: Option<usize>,
    on_click: impl Fn(&ClickEvent, &mut Window, &mut gpui::App) + 'static,
) -> AnyElement {
    let (bg, hover_bg, border, hover_border, fg, weight) = match tone {
        ButtonTone::Primary => (
            theme::primary(),
            theme::primary_hover(),
            gpui::transparent_black(),
            gpui::transparent_black(),
            theme::primary_foreground(),
            FontWeight::SEMIBOLD,
        ),
        ButtonTone::Quiet => (
            theme::css_hsla(224.0, 16.0, 12.5, 0.8),
            theme::accent(),
            theme::border_strong(),
            theme::border_hover(),
            theme::foreground(),
            FontWeight::MEDIUM,
        ),
        ButtonTone::Danger => (
            theme::danger_bg(),
            theme::danger_bg_hover(),
            theme::danger_border(),
            theme::danger_border(),
            theme::danger_text(),
            FontWeight::MEDIUM,
        ),
    };

    let mut btn = div()
        .id(id)
        .h(px(32.0))
        .px(px(12.0))
        .flex()
        .flex_none()
        .items_center()
        .justify_center()
        .gap(px(6.0))
        .rounded(px(6.0))
        .border_1()
        .border_color(border)
        .bg(bg)
        .text_color(fg)
        .text_size(px(12.0))
        .font_weight(weight)
        .whitespace_nowrap();

    if let Some(ic) = icon {
        btn = btn.child(icon_svg(ic, 14.0, fg));
    }
    btn = btn.child(label.into());
    if let Some(count) = count_badge {
        btn = btn.child(
            div()
                .min_w(px(18.0))
                .h(px(18.0))
                .px(px(5.0))
                .flex()
                .items_center()
                .justify_center()
                .rounded_full()
                .bg(theme::css_hsla(224.0, 22.0, 8.0, 0.25))
                .text_size(px(11.0))
                .font_weight(FontWeight::BOLD)
                .child(count.to_string()),
        );
    }

    if disabled {
        btn.opacity(0.45).into_any_element()
    } else {
        btn.cursor_pointer()
            .hover(move |s| s.bg(hover_bg).border_color(hover_border))
            .on_click(on_click)
            .into_any_element()
    }
}

pub fn eyebrow(text: &'static str) -> Div {
    div()
        .mb(px(6.0))
        .font_family(theme::FONT_DISPLAY)
        .text_size(px(11.0))
        .font_weight(FontWeight::SEMIBOLD)
        .text_color(theme::primary())
        .child(text.to_uppercase())
}

pub fn page_heading(
    eyebrow_text: &'static str,
    title: impl Into<SharedString>,
    description: impl Into<SharedString>,
    actions: Vec<AnyElement>,
) -> Div {
    let mut row = div()
        .w_full()
        .flex_none()
        .flex()
        .items_end()
        .justify_between()
        .gap(px(20.0))
        .child(
            div()
                .flex_1()
                .min_w_0()
                .flex()
                .flex_col()
                .child(eyebrow(eyebrow_text))
                .child(
                    div()
                        .font_family(theme::FONT_DISPLAY)
                        .text_size(px(28.0))
                        .line_height(px(32.0))
                        .font_weight(FontWeight::BOLD)
                        .text_color(theme::foreground())
                        .child(title.into()),
                )
                .child(
                    div()
                        .mt(px(6.0))
                        .max_w(px(660.0))
                        .text_size(px(13.0))
                        .line_height(px(19.5))
                        .text_color(theme::muted_foreground())
                        .child(description.into()),
                ),
        );

    if !actions.is_empty() {
        row = row.child(
            div()
                .flex()
                .flex_none()
                .items_center()
                .gap(px(8.0))
                .children(actions),
        );
    }
    row
}

pub fn result_ledger(summary: Option<&ResultSummary>) -> Div {
    let uploaded = summary.map(|s| s.uploaded).unwrap_or(0);
    let already = summary.map(|s| s.already_present).unwrap_or(0);
    let skipped = summary.map(|s| s.skipped).unwrap_or(0);
    let failed = summary.map(|s| s.failed).unwrap_or(0);
    let ts = format_timestamp_short(summary.and_then(|s| s.finished_at.as_deref()));

    div()
        .w_full()
        .flex_none()
        .flex()
        .rounded(px(12.0))
        .border_1()
        .border_color(theme::border())
        .bg(theme::card())
        .overflow_hidden()
        .child(
            div()
                .w(px(210.0))
                .flex_none()
                .flex()
                .flex_col()
                .justify_center()
                .gap(px(3.0))
                .px(px(14.0))
                .py(px(10.0))
                .bg(theme::card_header())
                .border_r_1()
                .border_color(theme::border_subtle())
                .child(
                    div()
                        .text_size(px(12.0))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(theme::foreground())
                        .child("Latest result"),
                )
                .child(
                    div()
                        .text_size(px(11.0))
                        .text_color(theme::muted_foreground())
                        .child(ts),
                ),
        )
        .child(ledger_cell(uploaded, "Uploaded", theme::emerald(), true))
        .child(ledger_cell(already, "Already present", theme::foreground(), true))
        .child(ledger_cell(skipped, "Skipped", theme::amber(), true))
        .child(ledger_cell(failed, "Failed", theme::danger_text(), false))
}

fn ledger_cell(value: usize, label: &'static str, color: Hsla, right_border: bool) -> Div {
    let mut cell = div()
        .flex_1()
        .flex()
        .flex_col()
        .justify_center()
        .gap(px(2.0))
        .px(px(14.0))
        .py(px(10.0))
        .child(
            div()
                .font_family(theme::FONT_DISPLAY)
                .text_size(px(20.0))
                .line_height(px(23.0))
                .font_weight(FontWeight::BOLD)
                .text_color(color)
                .child(value.to_string()),
        )
        .child(
            div()
                .text_size(px(11.0))
                .font_weight(FontWeight::MEDIUM)
                .text_color(theme::muted_foreground())
                .child(label),
        );
    if right_border {
        cell = cell.border_r_1().border_color(theme::border_subtle());
    }
    cell
}

pub fn consent_banner(
    message: &'static str,
    on_review: impl Fn(&ClickEvent, &mut Window, &mut gpui::App) + 'static,
) -> Div {
    div()
        .w_full()
        .flex_none()
        .flex()
        .items_center()
        .gap(px(10.0))
        .px(px(14.0))
        .py(px(10.0))
        .rounded(px(8.0))
        .border_1()
        .border_color(theme::css_hsla(204.0, 100.0, 52.0, 0.28))
        .bg(theme::primary_tint())
        .child(icon_svg("shield", 16.0, theme::primary()))
        .child(
            div()
                .flex_1()
                .text_size(px(12.0))
                .text_color(theme::foreground())
                .child(message),
        )
        .child(action_button(
            "consent-review-btn",
            "Review privacy settings",
            None,
            ButtonTone::Quiet,
            false,
            None,
            on_review,
        ))
}

pub fn error_banner(title: &'static str, detail: String) -> Div {
    div()
        .w_full()
        .flex_none()
        .flex()
        .items_center()
        .gap(px(10.0))
        .px(px(14.0))
        .py(px(10.0))
        .rounded(px(8.0))
        .border_1()
        .border_color(theme::danger_border())
        .bg(theme::danger_bg())
        .text_color(theme::danger_text())
        .text_size(px(12.0))
        .child(div().font_weight(FontWeight::SEMIBOLD).child(title))
        .child(div().flex_1().child(detail))
}

pub fn checkbox_box(
    id: impl Into<ElementId>,
    checked: bool,
    indeterminate: bool,
    disabled: bool,
    on_toggle: impl Fn(&ClickEvent, &mut Window, &mut gpui::App) + 'static,
) -> AnyElement {
    let active = checked || indeterminate;
    let (bg, border) = if active {
        (theme::primary(), theme::primary())
    } else {
        (
            theme::css_hsla(224.0, 14.0, 16.0, 0.6),
            theme::css_hsl(224.0, 14.0, 30.0),
        )
    };

    let mut bx = div()
        .id(id)
        .w(px(16.0))
        .h(px(16.0))
        .flex_none()
        .flex()
        .items_center()
        .justify_center()
        .rounded(px(4.0))
        .border_1()
        .border_color(border)
        .bg(bg);

    if checked {
        bx = bx.child(icon_svg("check", 11.0, theme::primary_foreground()));
    } else if indeterminate {
        bx = bx.child(
            div()
                .text_size(px(11.0))
                .font_weight(FontWeight::BOLD)
                .text_color(theme::primary_foreground())
                .child("−"),
        );
    }

    if disabled {
        bx.opacity(0.4).into_any_element()
    } else {
        bx.cursor_pointer().on_click(on_toggle).into_any_element()
    }
}

pub fn toggle_switch(
    id: impl Into<ElementId>,
    selected: bool,
    disabled: bool,
    on_toggle: impl Fn(&ClickEvent, &mut Window, &mut gpui::App) + 'static,
) -> AnyElement {
    let (track_bg, track_border, knob_bg) = if selected {
        (
            theme::primary(),
            theme::primary(),
            theme::primary_foreground(),
        )
    } else {
        (
            theme::muted(),
            theme::css_hsl(224.0, 14.0, 28.0),
            theme::foreground(),
        )
    };

    let track = div()
        .id(id)
        .w(px(38.0))
        .h(px(22.0))
        .flex_none()
        .flex()
        .items_center()
        .px(px(2.0))
        .rounded_full()
        .border_1()
        .border_color(track_border)
        .bg(track_bg)
        .when(selected, |d| d.justify_end())
        .when(!selected, |d| d.justify_start())
        .child(div().w(px(16.0)).h(px(16.0)).rounded_full().bg(knob_bg));

    if disabled {
        track.opacity(0.5).into_any_element()
    } else {
        track.cursor_pointer().on_click(on_toggle).into_any_element()
    }
}

pub fn state_panel(
    icon: &'static str,
    title: impl Into<SharedString>,
    message: impl Into<SharedString>,
    action: Option<AnyElement>,
) -> Div {
    let mut panel = div()
        .max_w(px(480.0))
        .mx_auto()
        .my(px(48.0))
        .px(px(28.0))
        .py(px(36.0))
        .flex()
        .flex_col()
        .items_center()
        .justify_center()
        .gap(px(14.0))
        .rounded(px(12.0))
        .border_1()
        .border_color(theme::border())
        .bg(theme::card())
        .child(
            div()
                .w(px(48.0))
                .h(px(48.0))
                .flex()
                .items_center()
                .justify_center()
                .rounded_full()
                .bg(theme::muted())
                .border_1()
                .border_color(theme::css_hsla(224.0, 14.0, 24.0, 0.7))
                .child(icon_svg(icon, 20.0, theme::muted_foreground())),
        )
        .child(
            div()
                .flex()
                .flex_col()
                .items_center()
                .gap(px(6.0))
                .child(
                    div()
                        .font_family(theme::FONT_DISPLAY)
                        .text_size(px(16.0))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(theme::foreground())
                        .child(title.into()),
                )
                .child(
                    div()
                        .text_center()
                        .text_size(px(13.0))
                        .line_height(px(19.5))
                        .text_color(theme::muted_foreground())
                        .child(message.into()),
                ),
        );

    if let Some(act) = action {
        panel = panel.child(act);
    }
    panel
}

/// Persistent handle & drag state for a custom GPUI vertical scrollbar.
#[derive(Clone)]
pub struct ScrollbarState {
    pub handle: ScrollHandle,
    drag_grab_y: Rc<Cell<Option<f32>>>,
}

impl ScrollbarState {
    pub fn new() -> Self {
        Self {
            handle: ScrollHandle::new(),
            drag_grab_y: Rc::new(Cell::new(None)),
        }
    }
}

/// Overlay vertical scrollbar matching Electron's 8px rounded-full dark scrollbar.
/// Reads live `ScrollHandle` geometry directly at paint time (120 FPS smooth) and
/// supports click-to-jump and thumb dragging.
pub fn vertical_scrollbar(state: &ScrollbarState) -> AnyElement {
    let handle = state.handle.clone();
    let drag_grab = state.drag_grab_y.clone();

    canvas(
        |_bounds, _window, _cx| (),
        move |bounds: Bounds<Pixels>, _, window: &mut Window, _cx| {
            let max_y = f32::from(handle.max_offset().y);
            if max_y <= 0.5 {
                drag_grab.set(None);
                return;
            }

            let track_top = f32::from(bounds.origin.y) + 3.0;
            let track_h = (f32::from(bounds.size.height) - 6.0).max(1.0);
            let viewport_h = f32::from(handle.bounds().size.height).max(1.0);
            let content_h = viewport_h + max_y;

            let thumb_h = ((viewport_h / content_h) * track_h).clamp(28.0, track_h);
            let travel = (track_h - thumb_h).max(1.0);
            let current_y = (-f32::from(handle.offset().y)).clamp(0.0, max_y);
            let ratio = (current_y / max_y).clamp(0.0, 1.0);
            let thumb_top = track_top + ratio * travel;

            let thumb_w = 6.0;
            let thumb_left = f32::from(bounds.origin.x) + (f32::from(bounds.size.width) - thumb_w) * 0.5;
            let thumb_bounds = Bounds {
                origin: point(px(thumb_left), px(thumb_top)),
                size: size(px(thumb_w), px(thumb_h)),
            };

            let mouse_pos = window.mouse_position();
            let is_dragging = drag_grab.get().is_some();
            let is_hovered = bounds.contains(&mouse_pos);
            let color = if is_dragging || is_hovered {
                theme::css_hsl(224.0, 14.0, 34.0)
            } else {
                theme::css_hsl(224.0, 14.0, 24.0)
            };

            window.paint_quad(
                fill(thumb_bounds, color).corner_radii(Corners::all(px(thumb_w * 0.5))),
            );

            // Mouse down: start thumb drag or jump track
            let handle_down = handle.clone();
            let drag_down = drag_grab.clone();
            window.on_mouse_event(move |ev: &MouseDownEvent, phase, window, _cx| {
                if phase != DispatchPhase::Bubble || ev.button != MouseButton::Left {
                    return;
                }
                if !bounds.contains(&ev.position) {
                    return;
                }
                let click_y = f32::from(ev.position.y);
                if click_y >= thumb_top && click_y <= thumb_top + thumb_h {
                    drag_down.set(Some(click_y - thumb_top));
                } else {
                    let target_thumb_top = (click_y - thumb_h * 0.5).clamp(track_top, track_top + travel);
                    let new_ratio = ((target_thumb_top - track_top) / travel).clamp(0.0, 1.0);
                    let cur_x = handle_down.offset().x;
                    handle_down.set_offset(point(cur_x, px(-(new_ratio * max_y))));
                    drag_down.set(Some(thumb_h * 0.5));
                }
                window.refresh();
            });

            // Mouse move: drag thumb smoothly
            let handle_move = handle.clone();
            let drag_move = drag_grab.clone();
            window.on_mouse_event(move |ev: &MouseMoveEvent, phase, window, _cx| {
                if phase != DispatchPhase::Bubble {
                    return;
                }
                if let Some(grab) = drag_move.get() {
                    if ev.pressed_button != Some(MouseButton::Left) {
                        drag_move.set(None);
                        return;
                    }
                    let y = f32::from(ev.position.y);
                    let target_thumb_top = (y - grab).clamp(track_top, track_top + travel);
                    let new_ratio = ((target_thumb_top - track_top) / travel).clamp(0.0, 1.0);
                    let cur_x = handle_move.offset().x;
                    handle_move.set_offset(point(cur_x, px(-(new_ratio * max_y))));
                    window.refresh();
                }
            });

            // Mouse up: end drag
            let drag_up = drag_grab.clone();
            window.on_mouse_event(move |ev: &MouseUpEvent, phase, window, _cx| {
                if phase == DispatchPhase::Bubble && ev.button == MouseButton::Left && drag_up.get().is_some() {
                    drag_up.set(None);
                    window.refresh();
                }
            });
        },
    )
    .absolute()
    .top_0()
    .right_0()
    .bottom_0()
    .w(px(12.0))
    .into_any_element()
}

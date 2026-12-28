use gpui::prelude::FluentBuilder;
use gpui::{
    Context, Div, FontWeight, InteractiveElement, IntoElement, ParentElement, Render,
    StatefulInteractiveElement, Styled, Window, WindowControlArea, div, img, px,
};

use crate::app_state::{AppState, Route};
use crate::theme;
use crate::ui::components::icon_svg;
use crate::ui::{about, cloud, local, onboarding, settings};

impl Render for AppState {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let content = match self.route {
            Route::Onboarding => onboarding::render_onboarding(self, cx),
            Route::Local => local::render_local(self, cx),
            Route::Cloud => cloud::render_cloud(self, cx),
            Route::Settings => settings::render_settings(self, cx),
            Route::About => about::render_about(self, cx),
        };

        let is_onboarding = self.route == Route::Onboarding;

        div()
            .size_full()
            .flex()
            .flex_col()
            .bg(theme::sidebar())
            .text_color(theme::foreground())
            .font_family(theme::FONT_SANS)
            .child(render_titlebar(window))
            .child(
                div()
                    .flex_1()
                    .min_h_0()
                    .w_full()
                    .flex()
                    .flex_col()
                    .bg(theme::background())
                    .overflow_hidden()
                    .when(!is_onboarding, |d| d.child(render_top_nav(self, cx)))
                    .child(
                        div()
                            .relative()
                            .flex_1()
                            .min_h_0()
                            .w_full()
                            .overflow_hidden()
                            .bg(theme::background())
                            .child(content),
                    ),
            )
    }
}

fn render_titlebar(window: &Window) -> Div {
    let is_maximized = window.is_maximized();

    let bar = div()
        .h(px(32.0))
        .w_full()
        .flex_none()
        .flex()
        .items_center()
        .justify_between()
        .bg(theme::sidebar())
        .border_b_1()
        .border_color(theme::css_hsla(224.0, 14.0, 20.0, 0.55));

    // Left/center drag region
    let drag_region = div()
        .flex_1()
        .h_full()
        .window_control_area(WindowControlArea::Drag);

    #[cfg(target_os = "windows")]
    {
        bar.child(drag_region).child(
            div()
                .h_full()
                .flex()
                .items_center()
                .flex_none()
                .child(
                    div()
                        .id("win-ctrl-min")
                        .w(px(46.0))
                        .h_full()
                        .flex()
                        .items_center()
                        .justify_center()
                        .window_control_area(WindowControlArea::Min)
                        .text_color(theme::muted_foreground())
                        .hover(|s| s.bg(theme::accent()).text_color(theme::foreground()))
                        .on_click(|_, window, _| window.minimize_window())
                        .child(div().w(px(10.0)).h(px(1.0)).bg(theme::foreground())),
                )
                .child(
                    div()
                        .id("win-ctrl-max")
                        .w(px(46.0))
                        .h_full()
                        .flex()
                        .items_center()
                        .justify_center()
                        .window_control_area(WindowControlArea::Max)
                        .text_color(theme::muted_foreground())
                        .hover(|s| s.bg(theme::accent()).text_color(theme::foreground()))
                        .on_click(|_, window, _| window.zoom_window())
                        .child(if is_maximized {
                            div()
                                .w(px(10.0))
                                .h(px(10.0))
                                .border_1()
                                .border_color(theme::foreground())
                                .rounded(px(1.5))
                        } else {
                            div()
                                .w(px(10.0))
                                .h(px(10.0))
                                .border_1()
                                .border_color(theme::foreground())
                                .rounded(px(1.5))
                        }),
                )
                .child(
                    div()
                        .id("win-ctrl-close")
                        .w(px(46.0))
                        .h_full()
                        .flex()
                        .items_center()
                        .justify_center()
                        .window_control_area(WindowControlArea::Close)
                        .text_color(theme::muted_foreground())
                        .hover(|s| {
                            s.bg(theme::hex(0xc42b1c))
                                .text_color(gpui::white())
                        })
                        .on_click(|_, window, _| window.remove_window())
                        .child(icon_svg("cancel", 12.0, theme::foreground())),
                ),
        )
    }

    #[cfg(not(target_os = "windows"))]
    {
        let _ = is_maximized;
        bar.child(drag_region)
    }
}

fn render_top_nav(state: &AppState, cx: &mut Context<AppState>) -> Div {
    let route = state.route;

    div()
        .h(px(52.0))
        .w_full()
        .flex_none()
        .flex()
        .items_center()
        .gap(px(20.0))
        .px(px(24.0))
        .bg(theme::sidebar_nav_bg())
        .border_b_1()
        .border_color(theme::css_hsla(224.0, 14.0, 20.0, 0.55))
        // Brand
        .child(
            div()
                .id("nav-brand")
                .flex()
                .items_center()
                .gap(px(9.0))
                .py(px(4.0))
                .cursor_pointer()
                .hover(|s| s.opacity(0.9))
                .on_click(cx.listener(|this, _, _, cx| this.navigate(Route::Local, cx)))
                .child(
                    img("icon.png")
                        .w(px(28.0))
                        .h(px(28.0))
                        .rounded(px(6.0))
                        .flex_none(),
                )
                .child(
                    div()
                        .flex()
                        .items_center()
                        .gap(px(7.0))
                        .child(
                            div()
                                .font_family(theme::FONT_DISPLAY)
                                .text_size(px(15.0))
                                .font_weight(FontWeight::BOLD)
                                .text_color(theme::foreground())
                                .child("egdata.app"),
                        )
                        .child(
                            div()
                                .px(px(7.0))
                                .py(px(2.0))
                                .rounded_full()
                                .bg(theme::primary_soft())
                                .text_size(px(10.0))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(theme::primary())
                                .child("Desktop"),
                        ),
                ),
        )
        // Task Nav (Local / Cloud)
        .child(
            div()
                .flex()
                .items_center()
                .gap(px(3.0))
                .p(px(3.0))
                .rounded(px(8.0))
                .border_1()
                .border_color(theme::border())
                .bg(theme::css_hsla(224.0, 18.0, 9.0, 0.7))
                .child(task_nav_item(
                    "nav-local",
                    "Local",
                    "archive",
                    route == Route::Local,
                    Route::Local,
                    cx,
                ))
                .child(task_nav_item(
                    "nav-cloud",
                    "Cloud",
                    "cloud",
                    route == Route::Cloud,
                    Route::Cloud,
                    cx,
                )),
        )
        // Utility Nav (Settings / About)
        .child(
            div()
                .ml_auto()
                .flex()
                .items_center()
                .gap(px(4.0))
                .child(utility_nav_item(
                    "nav-settings",
                    "Settings",
                    "settings",
                    route == Route::Settings,
                    Route::Settings,
                    cx,
                ))
                .child(utility_nav_item(
                    "nav-about",
                    "About",
                    "info",
                    route == Route::About,
                    Route::About,
                    cx,
                )),
        )
}

fn task_nav_item(
    id: &'static str,
    label: &'static str,
    icon: &'static str,
    active: bool,
    target: Route,
    cx: &mut Context<AppState>,
) -> impl IntoElement {
    let fg = if active {
        theme::primary_foreground()
    } else {
        theme::muted_foreground()
    };
    let bg = if active {
        theme::primary()
    } else {
        gpui::transparent_black()
    };
    let hover_bg = if active {
        theme::css_hsl(204.0, 100.0, 56.0)
    } else {
        theme::css_hsla(224.0, 14.0, 18.0, 0.65)
    };
    let hover_fg = if active {
        theme::primary_foreground()
    } else {
        theme::foreground()
    };

    div()
        .id(id)
        .h(px(30.0))
        .px(px(12.0))
        .flex()
        .items_center()
        .gap(px(7.0))
        .rounded(px(6.0))
        .bg(bg)
        .text_color(fg)
        .text_size(px(12.0))
        .font_weight(if active {
            FontWeight::SEMIBOLD
        } else {
            FontWeight::MEDIUM
        })
        .cursor_pointer()
        .hover(move |s| s.bg(hover_bg).text_color(hover_fg))
        .on_click(cx.listener(move |this, _, _, cx| this.navigate(target, cx)))
        .child(icon_svg(icon, 15.0, fg))
        .child(label)
}

fn utility_nav_item(
    id: &'static str,
    label: &'static str,
    icon: &'static str,
    active: bool,
    target: Route,
    cx: &mut Context<AppState>,
) -> impl IntoElement {
    let fg = if active {
        theme::foreground()
    } else {
        theme::muted_foreground()
    };
    let icon_color = if active {
        theme::primary()
    } else {
        theme::muted_foreground()
    };
    let bg = if active {
        theme::sidebar_accent()
    } else {
        gpui::transparent_black()
    };
    let border = if active {
        theme::css_hsla(224.0, 14.0, 24.0, 0.7)
    } else {
        gpui::transparent_black()
    };

    div()
        .id(id)
        .h(px(32.0))
        .px(px(10.0))
        .flex()
        .items_center()
        .gap(px(7.0))
        .rounded(px(6.0))
        .border_1()
        .border_color(border)
        .bg(bg)
        .text_color(fg)
        .text_size(px(12.0))
        .font_weight(FontWeight::MEDIUM)
        .cursor_pointer()
        .hover(|s| {
            s.bg(theme::css_hsla(224.0, 14.0, 18.0, 0.65))
                .text_color(theme::foreground())
        })
        .on_click(cx.listener(move |this, _, _, cx| this.navigate(target, cx)))
        .child(icon_svg(icon, 15.0, icon_color))
        .child(label)
}

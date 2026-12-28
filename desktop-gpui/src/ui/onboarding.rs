use gpui::{
    AnyElement, Context, Div, FontWeight, InteractiveElement, IntoElement, ParentElement,
    StatefulInteractiveElement, Styled, div, img, px,
};

use crate::app_state::AppState;
use crate::theme;
use crate::ui::components::{
    ButtonTone, action_button, checkbox_box, eyebrow, icon_tile, vertical_scrollbar,
};

pub fn render_onboarding(state: &AppState, cx: &mut Context<AppState>) -> AnyElement {
    let consent = state.onboarding_consent_checked;

    div()
        .relative()
        .size_full()
        .child(
            div()
                .id("onboarding-scroll")
                .size_full()
                .overflow_y_scroll()
                .track_scroll(&state.scroll_onboarding.handle)
                .child(
            div()
                .w_full()
                .max_w(px(1080.0))
                .min_h_full()
                .mx_auto()
                .px(px(40.0))
                .pt(px(36.0))
                .pb(px(32.0))
                .flex()
                .flex_col()
                // Brand header
                .child(
                    div()
                        .flex()
                        .items_center()
                        .gap(px(10.0))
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
                                .flex_col()
                                .items_start()
                                .gap(px(2.0))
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
                // Copy hero
                .child(
                    div()
                        .mt(px(38.0))
                        .flex()
                        .flex_col()
                        .child(eyebrow("A small file. A better catalog."))
                        .child(
                            div()
                                .font_family(theme::FONT_DISPLAY)
                                .text_size(px(44.0))
                                .line_height(px(47.0))
                                .font_weight(FontWeight::BOLD)
                                .text_color(theme::foreground())
                                .child("Contribute what Epic"),
                        )
                        .child(
                            div()
                                .font_family(theme::FONT_DISPLAY)
                                .text_size(px(44.0))
                                .line_height(px(47.0))
                                .font_weight(FontWeight::BOLD)
                                .text_color(theme::foreground())
                                .child("doesn’t publish."),
                        )
                        .child(
                            div()
                                .mt(px(14.0))
                                .max_w(px(580.0))
                                .text_size(px(15.0))
                                .line_height(px(24.0))
                                .text_color(theme::muted_foreground())
                                .child(
                                    "Manifests describe game builds. Sharing them helps egdata.app track versions and history without uploading your games, saves, or personal files.",
                                ),
                        ),
                )
                // Three mode cards
                .child(
                    div()
                        .mt(px(32.0))
                        .flex()
                        .gap(px(14.0))
                        .child(mode_card_local())
                        .child(mode_card(
                            "cloud",
                            "Cloud source",
                            "Optionally connect Epic to find manifests for your complete library. Credentials never enter this page.",
                        ))
                        .child(mode_card(
                            "shield",
                            "You decide",
                            "Review discoveries before upload. Only manifest metadata and binary manifest files are contributed.",
                        )),
                )
                // Consent footer pushed to bottom
                .child(
                    div()
                        .mt_auto()
                        .pt(px(28.0))
                        .child(
                            div()
                                .w_full()
                                .flex()
                                .items_center()
                                .justify_between()
                                .gap(px(20.0))
                                .px(px(20.0))
                                .py(px(18.0))
                                .rounded(px(12.0))
                                .border_1()
                                .border_color(theme::border())
                                .bg(theme::card())
                                .child(
                                    div()
                                        .id("onboarding-consent-row")
                                        .flex()
                                        .items_center()
                                        .gap(px(10.0))
                                        .cursor_pointer()
                                        .on_click(cx.listener(|this, _, _, cx| {
                                            this.onboarding_consent_checked =
                                                !this.onboarding_consent_checked;
                                            cx.notify();
                                        }))
                                        .child(checkbox_box(
                                            "onboarding-consent-check",
                                            consent,
                                            false,
                                            false,
                                            cx.listener(|this, _, _, cx| {
                                                this.onboarding_consent_checked =
                                                    !this.onboarding_consent_checked;
                                                cx.notify();
                                            }),
                                        ))
                                        .child(
                                            div()
                                                .text_size(px(13.0))
                                                .text_color(theme::foreground())
                                                .child("I understand and allow manifest contributions. This can be changed in Settings."),
                                        ),
                                )
                                .child(
                                    div()
                                        .flex()
                                        .flex_none()
                                        .items_center()
                                        .gap(px(10.0))
                                        .child(action_button(
                                            "onboarding-skip",
                                            "Continue without consent",
                                            None,
                                            ButtonTone::Quiet,
                                            false,
                                            None,
                                            cx.listener(|this, _, _, cx| {
                                                this.complete_onboarding(false, cx);
                                            }),
                                        ))
                                        .child(action_button(
                                            "onboarding-start",
                                            "Start contributing",
                                            Some("chevron"),
                                            ButtonTone::Primary,
                                            !consent,
                                            None,
                                            cx.listener(|this, _, _, cx| {
                                                this.complete_onboarding(true, cx);
                                            }),
                                        )),
                                ),
                        ),
                ),
            ),
        )
        .child(vertical_scrollbar(&state.scroll_onboarding))
        .into_any_element()
}

fn mode_card(icon: &'static str, title: &'static str, body: &'static str) -> Div {
    div()
        .flex_1()
        .min_w_0()
        .p(px(20.0))
        .flex()
        .flex_col()
        .gap(px(10.0))
        .rounded(px(12.0))
        .border_1()
        .border_color(theme::border())
        .bg(theme::card())
        .child(icon_tile(icon, false))
        .child(
            div()
                .mt(px(2.0))
                .font_family(theme::FONT_DISPLAY)
                .text_size(px(15.0))
                .font_weight(FontWeight::SEMIBOLD)
                .text_color(theme::foreground())
                .child(title),
        )
        .child(
            div()
                .text_size(px(13.0))
                .line_height(px(20.0))
                .text_color(theme::muted_foreground())
                .child(body),
        )
}

fn mode_card_local() -> Div {
    div()
        .flex_1()
        .min_w_0()
        .p(px(20.0))
        .flex()
        .flex_col()
        .gap(px(10.0))
        .rounded(px(12.0))
        .border_1()
        .border_color(theme::border())
        .bg(theme::card())
        .child(icon_tile("archive", false))
        .child(
            div()
                .mt(px(2.0))
                .font_family(theme::FONT_DISPLAY)
                .text_size(px(15.0))
                .font_weight(FontWeight::SEMIBOLD)
                .text_color(theme::foreground())
                .child("Local source"),
        )
        .child(
            div()
                .text_size(px(13.0))
                .line_height(px(20.0))
                .text_color(theme::muted_foreground())
                .child("Reads Epic Launcher .item records and their matching binary manifests from expected folders."),
        )
}

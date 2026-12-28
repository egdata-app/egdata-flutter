use gpui::{
    AnyElement, Context, Div, FontWeight, InteractiveElement, IntoElement, ParentElement,
    SharedString, StatefulInteractiveElement, Styled, div, img, px,
};

use crate::app_state::{APP_VERSION, AppState};
use crate::services::settings::UpdateChannel;
use crate::services::updates::{UpdateDelivery, UpdateStateKind};
use crate::theme;
use crate::ui::components::{
    ButtonTone, DotState, action_button, error_banner, eyebrow, icon_svg, icon_tile, page_heading,
    status_dot, vertical_scrollbar,
};

const LINKS: &[(&str, &str, &str, &str)] = &[
    (
        "Release notes",
        "What changed in this version",
        "https://github.com/egdata-app/egdata-flutter/releases",
        "files",
    ),
    (
        "Privacy policy",
        "How contribution and account data are handled",
        "https://egdata.app/privacy",
        "shield",
    ),
    (
        "Open-source licenses",
        "Libraries that make egdata.app possible",
        "https://egdata.app/licenses",
        "info",
    ),
];

pub fn render_about(state: &AppState, cx: &mut Context<AppState>) -> AnyElement {
    let update = &state.update_status;
    let update_active = matches!(
        update.state,
        UpdateStateKind::Checking | UpdateStateKind::Downloading | UpdateStateKind::Installing
    );

    let dot = match update.state {
        UpdateStateKind::Error => DotState::Bad,
        UpdateStateKind::Available | UpdateStateKind::Downloading | UpdateStateKind::Downloaded => {
            DotState::Warn
        }
        UpdateStateKind::Checking | UpdateStateKind::Installing => DotState::Busy,
        _ => DotState::Good,
    };

    let subtitle = update.message.clone().unwrap_or_else(|| {
        if let Some(avail) = &update.available_version {
            format!("Version {avail} is ready")
        } else {
            format!("Version {} is installed", update.current_version)
        }
    });

    let channel_label = match update.channel {
        UpdateChannel::Beta => "Beta channel",
        UpdateChannel::Stable => "Stable channel",
    };

    let mut update_actions: Vec<AnyElement> = Vec::new();
    if let Some(url) = update.release_notes_url.clone() {
        update_actions.push(action_button(
            "about-open-release",
            "Open release",
            Some("external"),
            ButtonTone::Quiet,
            false,
            None,
            move |_, _, _| {
                let _ = open::that(&url);
            },
        ));
    }
    if update.delivery == UpdateDelivery::Managed && update.state == UpdateStateKind::Downloaded {
        update_actions.push(action_button(
            "about-install-update",
            "Install update",
            None,
            ButtonTone::Primary,
            update_active,
            None,
            cx.listener(|this, _, _, cx| this.request_install_update(false, cx)),
        ));
    }
    if update.delivery == UpdateDelivery::Managed
        && update.state == UpdateStateKind::Error
        && update.available_version.is_some()
    {
        update_actions.push(action_button(
            "about-retry-download",
            "Retry download",
            Some("retry"),
            ButtonTone::Quiet,
            update_active,
            None,
            cx.listener(|this, _, _, cx| this.download_update(cx)),
        ));
    }
    if update.delivery != UpdateDelivery::Store {
        update_actions.push(action_button(
            "about-check-updates",
            if update.state == UpdateStateKind::Checking {
                "Checking…"
            } else {
                "Check for updates"
            },
            Some("refresh"),
            ButtonTone::Quiet,
            update_active,
            None,
            cx.listener(|this, _, _, cx| this.check_updates(cx)),
        ));
    }

    let mut update_panel = div()
        .w_full()
        .px(px(20.0))
        .py(px(18.0))
        .rounded(px(12.0))
        .border_1()
        .border_color(theme::border())
        .bg(theme::card())
        .flex()
        .flex_col()
        .gap(px(14.0))
        .child(
            div()
                .w_full()
                .flex()
                .items_center()
                .justify_between()
                .gap(px(16.0))
                .child(
                    div()
                        .flex()
                        .items_center()
                        .gap(px(12.0))
                        .child(status_dot(dot))
                        .child(
                            div()
                                .flex()
                                .flex_col()
                                .gap(px(2.0))
                                .child(
                                    div()
                                        .text_size(px(14.0))
                                        .font_weight(FontWeight::SEMIBOLD)
                                        .text_color(theme::foreground())
                                        .child(update.state.title()),
                                )
                                .child(
                                    div()
                                        .text_size(px(12.0))
                                        .text_color(theme::muted_foreground())
                                        .child(subtitle),
                                )
                                .child(
                                    div()
                                        .text_size(px(11.0))
                                        .text_color(theme::primary())
                                        .child(channel_label),
                                ),
                        ),
                )
                .child(
                    div()
                        .flex()
                        .flex_none()
                        .items_center()
                        .gap(px(8.0))
                        .children(update_actions),
                ),
        );

    if update.state == UpdateStateKind::Downloading {
        let pct = update.progress_percent.unwrap_or(0);
        update_panel = update_panel.child(
            div()
                .w_full()
                .flex()
                .items_center()
                .gap(px(10.0))
                .child(
                    div()
                        .flex_1()
                        .h(px(6.0))
                        .rounded_full()
                        .bg(theme::muted())
                        .overflow_hidden()
                        .child(
                            div()
                                .h_full()
                                .w(gpui::relative(pct as f32 / 100.0))
                                .rounded_full()
                                .bg(theme::primary()),
                        ),
                )
                .child(
                    div()
                        .text_size(px(11.0))
                        .text_color(theme::muted_foreground())
                        .child(format!("{pct}%")),
                ),
        );
    }

    let mut links_card = div()
        .w_full()
        .rounded(px(12.0))
        .border_1()
        .border_color(theme::border())
        .bg(theme::card())
        .overflow_hidden()
        .flex()
        .flex_col();

    for (idx, &(title, desc, url, icon)) in LINKS.iter().enumerate() {
        let is_last = idx + 1 == LINKS.len();
        let row_id: SharedString = format!("about-link-{idx}").into();
        let mut row = div()
            .id(row_id)
            .w_full()
            .px(px(18.0))
            .py(px(14.0))
            .flex()
            .items_center()
            .gap(px(14.0))
            .cursor_pointer()
            .hover(|s| s.bg(theme::css_hsla(224.0, 14.0, 18.0, 0.55)))
            .on_click(move |_, _, _| {
                let _ = open::that(url);
            })
            .child(icon_tile(icon, false))
            .child(
                div()
                    .flex_1()
                    .min_w_0()
                    .flex()
                    .flex_col()
                    .gap(px(2.0))
                    .child(
                        div()
                            .text_size(px(13.0))
                            .font_weight(FontWeight::SEMIBOLD)
                            .text_color(theme::foreground())
                            .child(title),
                    )
                    .child(
                        div()
                            .text_size(px(12.0))
                            .text_color(theme::muted_foreground())
                            .child(desc),
                    ),
            )
            .child(icon_svg("external", 16.0, theme::muted_foreground()));

        if !is_last {
            row = row.border_b_1().border_color(theme::border_subtle());
        }
        links_card = links_card.child(row);
    }

    let mut page = div()
        .w_full()
        .max_w(px(820.0))
        .mx_auto()
        .px(px(28.0))
        .pt(px(20.0))
        .pb(px(32.0))
        .flex()
        .flex_col()
        .gap(px(14.0))
        .child(page_heading(
            "Application",
            "About egdata.app",
            "A focused desktop tool for preserving Epic game build history.",
            Vec::new(),
        ))
        // Hero card
        .child(
            div()
                .w_full()
                .p(px(24.0))
                .rounded(px(12.0))
                .border_1()
                .border_color(theme::border())
                .bg(theme::card())
                .flex()
                .items_center()
                .gap(px(20.0))
                .child(
                    img("icon.png")
                        .w(px(68.0))
                        .h(px(68.0))
                        .rounded(px(12.0))
                        .flex_none(),
                )
                .child(
                    div()
                        .flex_1()
                        .min_w_0()
                        .flex()
                        .flex_col()
                        .child(eyebrow("egdata.app Desktop"))
                        .child(
                            div()
                                .font_family(theme::FONT_DISPLAY)
                                .text_size(px(22.0))
                                .font_weight(FontWeight::BOLD)
                                .text_color(theme::foreground())
                                .child("Manifest Contributor"),
                        )
                        .child(
                            div()
                                .mt(px(4.0))
                                .text_size(px(13.0))
                                .text_color(theme::muted_foreground())
                                .child(format!(
                                    "Version {APP_VERSION} · {}",
                                    state.platform.as_str()
                                )),
                        ),
                )
                .child(
                    div()
                        .flex_none()
                        .px(px(14.0))
                        .py(px(8.0))
                        .rounded(px(8.0))
                        .border_1()
                        .border_color(theme::border())
                        .bg(theme::card_subsurface())
                        .flex()
                        .flex_col()
                        .items_end()
                        .gap(px(2.0))
                        .child(
                            div()
                                .text_size(px(10.0))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(theme::muted_foreground())
                                .child("BUILD"),
                        )
                        .child(
                            div()
                                .font_family(theme::FONT_MONO)
                                .text_size(px(14.0))
                                .font_weight(FontWeight::BOLD)
                                .text_color(theme::primary())
                                .child(APP_VERSION),
                        ),
                ),
        )
        .child(update_panel);

    if let Some(err) = &state.update_error {
        page = page.child(error_banner("Update action failed.", err.clone()));
    }

    page = page.child(links_card).child(
        div()
            .w_full()
            .pt(px(16.0))
            .border_t_1()
            .border_color(theme::border_subtle())
            .flex()
            .items_center()
            .gap(px(10.0))
            .child(icon_svg("shield", 16.0, theme::primary()))
            .child(
                div()
                    .text_size(px(12.0))
                    .text_color(theme::muted_foreground())
                    .child("Built to keep credentials encrypted and personal game files on your device."),
            ),
    );

    let mut wrapper = div()
        .relative()
        .size_full()
        .child(
            div()
                .id("about-scroll")
                .size_full()
                .overflow_y_scroll()
                .track_scroll(&state.scroll_about.handle)
                .child(page),
        )
        .child(vertical_scrollbar(&state.scroll_about));

    if state.confirm_install_modal {
        wrapper = wrapper.child(render_install_confirm_modal(cx));
    }

    wrapper.into_any_element()
}

fn render_install_confirm_modal(cx: &mut Context<AppState>) -> Div {
    div()
        .absolute()
        .inset_0()
        .bg(theme::hex_alpha(0x000000, 0.78))
        .flex()
        .items_center()
        .justify_center()
        .p(px(20.0))
        .child(
            div()
                .w(px(460.0))
                .p(px(24.0))
                .rounded(px(12.0))
                .border_1()
                .border_color(theme::border_strong())
                .bg(theme::popover())
                .flex()
                .flex_col()
                .gap(px(10.0))
                .child(eyebrow("Update ready"))
                .child(
                    div()
                        .font_family(theme::FONT_DISPLAY)
                        .text_size(px(18.0))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(theme::foreground())
                        .child("Cancel active work and install?"),
                )
                .child(
                    div()
                        .text_size(px(13.0))
                        .line_height(px(19.5))
                        .text_color(theme::foreground())
                        .child("egdata.app will stop active scans, uploads, and sync work before opening the verified installer."),
                )
                .child(
                    div()
                        .text_size(px(12.0))
                        .line_height(px(18.0))
                        .text_color(theme::muted_foreground())
                        .child("Completed contribution results stay saved. Interrupted items remain retryable after the update."),
                )
                .child(
                    div()
                        .mt(px(8.0))
                        .flex()
                        .justify_end()
                        .gap(px(8.0))
                        .child(action_button(
                            "modal-keep-working",
                            "Keep working",
                            None,
                            ButtonTone::Quiet,
                            false,
                            None,
                            cx.listener(|this, _, _, cx| {
                                this.confirm_install_modal = false;
                                cx.notify();
                            }),
                        ))
                        .child(action_button(
                            "modal-cancel-and-install",
                            "Cancel work and install",
                            None,
                            ButtonTone::Primary,
                            false,
                            None,
                            cx.listener(|this, _, _, cx| {
                                this.request_install_update(true, cx);
                            }),
                        )),
                ),
        )
}

use gpui::prelude::FluentBuilder;
use gpui::{
    AnyElement, Context, Div, FontWeight, InteractiveElement, IntoElement, ParentElement,
    SharedString, StatefulInteractiveElement, Styled, div, px,
};

use crate::app_state::{AppState, OpenDropdown};
use crate::services::settings::{
    UPLOAD_INTERVAL_OPTIONS, UpdateChannel, upload_interval_label,
};
use crate::services::updates::UpdateDelivery;
use crate::theme;
use crate::ui::components::{
    ButtonTone, action_button, error_banner, icon_svg, icon_tile, page_heading, toggle_switch,
    vertical_scrollbar,
};

pub fn render_settings(state: &AppState, cx: &mut Context<AppState>) -> AnyElement {
    let prefs = &state.settings_doc.preferences;
    let is_store = state.update_status.delivery == UpdateDelivery::Store;

    let mut stack = div()
        .w_full()
        .max_w(px(880.0))
        .mx_auto()
        .px(px(28.0))
        .pt(px(20.0))
        .pb(px(36.0))
        .flex()
        .flex_col()
        .gap(px(14.0))
        .child(page_heading(
            "Preferences",
            "Settings",
            "Manage contribution consent, startup behavior, Windows library discovery, updates, and local diagnostics.",
            Vec::new(),
        ));

    if let Some(err) = &state.settings_error {
        stack = stack.child(error_banner("Action failed.", err.clone()));
    }

    // 1. Contribution & privacy
    stack = stack.child(
        settings_section(
            "shield",
            "Contribution & privacy",
            "Credentials and local files stay in the native desktop process.",
            false,
        )
        .child(setting_switch_row(
            "sw-consent",
            "Allow manifest contributions",
            "Enables local and cloud upload actions. Discovery can still run while disabled.",
            prefs.contribution_consent,
            false,
            false,
            cx.listener(|this, _, _, cx| {
                this.settings_doc.preferences.contribution_consent =
                    !this.settings_doc.preferences.contribution_consent;
                this.persist_settings();
                cx.notify();
            }),
        ))
        .child(setting_switch_row(
            "sw-diag-paths",
            "Include complete paths in diagnostic exports",
            "Off by default. Exported logs otherwise redact user directory prefixes.",
            prefs.include_paths_in_diagnostics,
            false,
            true,
            cx.listener(|this, _, _, cx| {
                this.settings_doc.preferences.include_paths_in_diagnostics =
                    !this.settings_doc.preferences.include_paths_in_diagnostics;
                this.persist_settings();
                cx.notify();
            }),
        )),
    );

    // 2. Automatic uploads
    let auto_enabled = prefs.automatic_uploads_enabled;
    stack = stack.child(
        settings_section(
            "upload",
            "Automatic uploads",
            "Low-impact scheduled contribution while egdata.app is running in the tray.",
            false,
        )
        .child(setting_switch_row(
            "sw-auto-uploads",
            "Upload manifests automatically",
            "Requires contribution consent. Cloud uploads also wait for an Epic connection; launch-at-startup remains a separate setting.",
            auto_enabled,
            false,
            false,
            cx.listener(|this, _, _, cx| {
                this.settings_doc.preferences.automatic_uploads_enabled =
                    !this.settings_doc.preferences.automatic_uploads_enabled;
                this.open_dropdown = None;
                this.persist_settings();
                cx.notify();
            }),
        ))
        .child(setting_interval_row(
            "sel-local-interval",
            "Local manifests",
            "Rescans the standard Epic manifest directory and uploads valid new content one item at a time.",
            prefs.automatic_local_upload_interval_minutes,
            !auto_enabled,
            state.open_dropdown == Some(OpenDropdown::LocalInterval),
            OpenDropdown::LocalInterval,
            false,
            true,
            cx,
        ))
        .child(setting_interval_row(
            "sel-cloud-interval",
            "Cloud manifests",
            "Refreshes the connected Epic library, then uploads pending or retryable builds one item at a time.",
            prefs.automatic_cloud_upload_interval_minutes,
            !auto_enabled,
            state.open_dropdown == Some(OpenDropdown::CloudInterval),
            OpenDropdown::CloudInterval,
            true,
            false,
            cx,
        )),
    );

    // 3. Windows library discovery
    stack = stack.child(
        settings_section(
            "drive",
            "Windows library discovery",
            "Recovery candidates always require review and confirmation.",
            false,
        )
        .child(setting_switch_row(
            "sw-win-drives",
            "Automatically scan Windows drives",
            "Scans shortly after startup, when a drive appears, and once a day while egdata.app is open.",
            prefs.automatically_scan_windows_drives,
            false,
            true,
            cx.listener(|this, _, _, cx| {
                this.settings_doc.preferences.automatically_scan_windows_drives =
                    !this.settings_doc.preferences.automatically_scan_windows_drives;
                this.persist_settings();
                cx.notify();
            }),
        )),
    );

    // 4. Startup
    let startup_avail = state.launch_at_startup_available;
    stack = stack.child(
        settings_section(
            "play",
            "Startup",
            "Keep background discovery and sync services available after sign-in.",
            false,
        )
        .child(setting_switch_row(
            "sw-startup",
            "Launch egdata.app at startup",
            if startup_avail {
                "Starts in the system tray without creating an application window."
            } else {
                "Available in installed Windows and macOS builds. AppX is not supported."
            },
            prefs.launch_at_startup,
            !startup_avail,
            true,
            cx.listener(|this, _, _, cx| {
                let next = !this.settings_doc.preferences.launch_at_startup;
                this.set_launch_at_startup_pref(next, cx);
            }),
        )),
    );

    // 5. Updates
    let updates_sec = settings_section(
        "refresh",
        "Updates",
        "Update installation is never started while manifest work is active.",
        false,
    )
    .child(setting_switch_row(
        "sw-auto-updates",
        "Check for updates automatically",
        if is_store {
            "Microsoft Store manages updates for this installation."
        } else {
            "Checks GitHub release metadata once at startup. Windows downloads are verified automatically; you choose when to install."
        },
        prefs.automatically_check_for_updates,
        is_store,
        false,
        cx.listener(|this, _, _, cx| {
            this.settings_doc.preferences.automatically_check_for_updates =
                !this.settings_doc.preferences.automatically_check_for_updates;
            this.persist_settings();
            cx.notify();
        }),
    ))
    .child(setting_channel_row(
        prefs.update_channel,
        is_store,
        state.open_dropdown == Some(OpenDropdown::UpdateChannel),
        cx,
    ));

    stack = stack.child(updates_sec);

    // 6. Diagnostics
    let log_dir_label = format!("{} · 7 day retention", state.logger.log_location_label());
    let mut diag_sec = settings_section(
        "folder",
        "Diagnostics",
        "Logs exclude tokens, authorization codes, cookies, and signed URLs.",
        false,
    )
    .child(
        div()
            .w_full()
            .flex()
            .items_center()
            .justify_between()
            .gap(px(16.0))
            .px(px(20.0))
            .py(px(14.0))
            .child(icon_svg("folder", 20.0, theme::muted_foreground()))
            .child(
                div()
                    .flex_1()
                    .min_w_0()
                    .flex()
                    .flex_col()
                    .gap(px(3.0))
                    .child(
                        div()
                            .text_size(px(13.0))
                            .font_weight(FontWeight::MEDIUM)
                            .text_color(theme::foreground())
                            .child("Diagnostic log location"),
                    )
                    .child(
                        div()
                            .text_size(px(12.0))
                            .text_color(theme::muted_foreground())
                            .truncate()
                            .child(log_dir_label),
                    ),
            )
            .child(action_button(
                "diag-open-location",
                "Open location",
                None,
                ButtonTone::Quiet,
                false,
                None,
                cx.listener(|this, _, _, cx| this.open_log_location(cx)),
            ))
            .child(action_button(
                "diag-export-logs",
                "Export logs",
                Some("upload"),
                ButtonTone::Quiet,
                false,
                None,
                cx.listener(|this, _, _, cx| this.export_diagnostics(cx)),
            )),
    );
    if let Some(fb) = &state.export_feedback {
        diag_sec = diag_sec.child(feedback_bar(fb.clone()));
    }
    stack = stack.child(diag_sec);

    // 7. Epic session (danger)
    let mut danger_sec = settings_section(
        "cancel",
        "Epic session",
        "Remove encrypted tokens and Epic authentication cookies from this device.",
        true,
    )
    .child(
        div()
            .w_full()
            .flex()
            .items_center()
            .justify_between()
            .gap(px(16.0))
            .px(px(20.0))
            .py(px(14.0))
            .child(icon_svg("shield", 20.0, theme::muted_foreground()))
            .child(
                div()
                    .flex_1()
                    .min_w_0()
                    .flex()
                    .flex_col()
                    .gap(px(3.0))
                    .child(
                        div()
                            .text_size(px(13.0))
                            .font_weight(FontWeight::MEDIUM)
                            .text_color(theme::foreground())
                            .child("Clear connected account"),
                    )
                    .child(
                        div()
                            .text_size(px(12.0))
                            .text_color(theme::muted_foreground())
                            .child("Local manifests and contribution settings are not affected."),
                    ),
            )
            .child(action_button(
                "settings-clear-session",
                "Clear session",
                None,
                ButtonTone::Danger,
                false,
                None,
                cx.listener(|this, _, _, cx| this.disconnect_epic(cx)),
            )),
    );
    if let Some(fb) = &state.clear_session_feedback {
        danger_sec = danger_sec.child(feedback_bar(fb.clone()));
    }
    stack = stack.child(danger_sec);

    div()
        .relative()
        .size_full()
        .child(
            div()
                .id("settings-scroll")
                .size_full()
                .overflow_y_scroll()
                .track_scroll(&state.scroll_settings.handle)
                .child(stack),
        )
        .child(vertical_scrollbar(&state.scroll_settings))
        .into_any_element()
}

fn settings_section(
    icon: &'static str,
    title: &'static str,
    subtitle: &'static str,
    danger: bool,
) -> Div {
    let (border, bg) = if danger {
        (theme::danger_border(), theme::css_hsla(0.0, 72.0, 54.0, 0.04))
    } else {
        (theme::border(), theme::card())
    };

    div()
        .w_full()
        .flex()
        .flex_col()
        .rounded(px(12.0))
        .border_1()
        .border_color(border)
        .bg(bg)
        .overflow_hidden()
        .child(
            div()
                .w_full()
                .flex()
                .items_center()
                .gap(px(12.0))
                .px(px(20.0))
                .py(px(16.0))
                .bg(theme::css_hsla(224.0, 16.0, 11.0, 0.55))
                .border_b_1()
                .border_color(theme::border_subtle())
                .child(icon_tile(icon, danger))
                .child(
                    div()
                        .flex()
                        .flex_col()
                        .gap(px(2.0))
                        .child(
                            div()
                                .font_family(theme::FONT_DISPLAY)
                                .text_size(px(15.0))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(theme::foreground())
                                .child(title),
                        )
                        .child(
                            div()
                                .text_size(px(12.0))
                                .text_color(theme::muted_foreground())
                                .child(subtitle),
                        ),
                ),
        )
}

fn setting_switch_row(
    id: &'static str,
    label: &'static str,
    description: &'static str,
    selected: bool,
    disabled: bool,
    is_last: bool,
    on_toggle: impl Fn(&gpui::ClickEvent, &mut gpui::Window, &mut gpui::App) + 'static,
) -> Div {
    let mut row = div()
        .w_full()
        .flex()
        .items_center()
        .justify_between()
        .gap(px(16.0))
        .px(px(20.0))
        .py(px(14.0))
        .child(
            div()
                .flex_1()
                .min_w_0()
                .flex()
                .flex_col()
                .gap(px(3.0))
                .child(
                    div()
                        .text_size(px(13.0))
                        .font_weight(FontWeight::MEDIUM)
                        .text_color(theme::foreground())
                        .child(label),
                )
                .child(
                    div()
                        .text_size(px(12.0))
                        .line_height(px(17.5))
                        .text_color(theme::muted_foreground())
                        .child(description),
                ),
        )
        .child(toggle_switch(id, selected, disabled, on_toggle));

    if !is_last {
        row = row
            .border_b_1()
            .border_color(theme::css_hsla(224.0, 14.0, 20.0, 0.4));
    }
    if disabled {
        row = row.opacity(0.6);
    }
    row
}

#[allow(clippy::too_many_arguments)]
fn setting_interval_row(
    id: &'static str,
    label: &'static str,
    description: &'static str,
    value: u32,
    disabled: bool,
    open: bool,
    dropdown: OpenDropdown,
    is_last: bool,
    is_local: bool,
    cx: &mut Context<AppState>,
) -> Div {
    let mut container = div().w_full().flex().flex_col();
    if !is_last {
        container = container
            .border_b_1()
            .border_color(theme::css_hsla(224.0, 14.0, 20.0, 0.4));
    }

    let trigger = div()
        .id(id)
        .min_w(px(152.0))
        .h(px(32.0))
        .px(px(10.0))
        .flex()
        .flex_none()
        .items_center()
        .justify_between()
        .gap(px(8.0))
        .rounded(px(6.0))
        .border_1()
        .border_color(theme::border_strong())
        .bg(theme::css_hsla(224.0, 14.0, 16.0, 0.6))
        .text_size(px(12.0))
        .font_weight(FontWeight::MEDIUM)
        .text_color(theme::foreground())
        .when(disabled, |d| d.opacity(0.45))
        .when(!disabled, |d| {
            d.cursor_pointer()
                .hover(|s| s.bg(theme::accent()))
                .on_click(cx.listener(move |this, _, _, cx| {
                    this.open_dropdown = if this.open_dropdown == Some(dropdown) {
                        None
                    } else {
                        Some(dropdown)
                    };
                    cx.notify();
                }))
        })
        .child(upload_interval_label(value))
        .child(icon_svg("chevron", 12.0, theme::muted_foreground()));

    container = container.child(
        div()
            .w_full()
            .flex()
            .items_center()
            .justify_between()
            .gap(px(16.0))
            .px(px(20.0))
            .py(px(14.0))
            .child(
                div()
                    .flex_1()
                    .min_w_0()
                    .flex()
                    .flex_col()
                    .gap(px(3.0))
                    .child(
                        div()
                            .text_size(px(13.0))
                            .font_weight(FontWeight::MEDIUM)
                            .text_color(theme::foreground())
                            .child(label),
                    )
                    .child(
                        div()
                            .text_size(px(12.0))
                            .text_color(theme::muted_foreground())
                            .child(description),
                    ),
            )
            .child(trigger),
    );

    if open && !disabled {
        let mut menu = div()
            .mx(px(20.0))
            .mb(px(12.0))
            .p(px(4.0))
            .rounded(px(8.0))
            .border_1()
            .border_color(theme::border_strong())
            .bg(theme::popover())
            .flex()
            .flex_wrap()
            .gap(px(4.0));

        for &(minutes, opt_label) in UPLOAD_INTERVAL_OPTIONS {
            let active = minutes == value;
            let opt_id: SharedString = format!("{id}-{minutes}").into();
            menu = menu.child(
                div()
                    .id(opt_id)
                    .px(px(10.0))
                    .py(px(6.0))
                    .rounded(px(4.0))
                    .text_size(px(12.0))
                    .cursor_pointer()
                    .when(active, |d| {
                        d.bg(theme::accent())
                            .text_color(theme::foreground())
                            .font_weight(FontWeight::SEMIBOLD)
                    })
                    .when(!active, |d| {
                        d.text_color(theme::muted_foreground())
                            .hover(|s| s.bg(theme::accent()).text_color(theme::foreground()))
                    })
                    .on_click(cx.listener(move |this, _, _, cx| {
                        if is_local {
                            this.settings_doc
                                .preferences
                                .automatic_local_upload_interval_minutes = minutes;
                        } else {
                            this.settings_doc
                                .preferences
                                .automatic_cloud_upload_interval_minutes = minutes;
                        }
                        this.open_dropdown = None;
                        this.persist_settings();
                        cx.notify();
                    }))
                    .child(opt_label),
            );
        }
        container = container.child(menu);
    }

    container
}

fn setting_channel_row(
    value: UpdateChannel,
    disabled: bool,
    open: bool,
    cx: &mut Context<AppState>,
) -> Div {
    let mut container = div().w_full().flex().flex_col();

    let trigger = div()
        .id("sel-update-channel")
        .min_w(px(152.0))
        .h(px(32.0))
        .px(px(10.0))
        .flex()
        .flex_none()
        .items_center()
        .justify_between()
        .gap(px(8.0))
        .rounded(px(6.0))
        .border_1()
        .border_color(theme::border_strong())
        .bg(theme::css_hsla(224.0, 14.0, 16.0, 0.6))
        .text_size(px(12.0))
        .font_weight(FontWeight::MEDIUM)
        .text_color(theme::foreground())
        .when(disabled, |d| d.opacity(0.45))
        .when(!disabled, |d| {
            d.cursor_pointer()
                .hover(|s| s.bg(theme::accent()))
                .on_click(cx.listener(|this, _, _, cx| {
                    this.open_dropdown =
                        if this.open_dropdown == Some(OpenDropdown::UpdateChannel) {
                            None
                        } else {
                            Some(OpenDropdown::UpdateChannel)
                        };
                    cx.notify();
                }))
        })
        .child(value.label())
        .child(icon_svg("chevron", 12.0, theme::muted_foreground()));

    container = container.child(
        div()
            .w_full()
            .flex()
            .items_center()
            .justify_between()
            .gap(px(16.0))
            .px(px(20.0))
            .py(px(14.0))
            .child(
                div()
                    .flex_1()
                    .min_w_0()
                    .flex()
                    .flex_col()
                    .gap(px(3.0))
                    .child(
                        div()
                            .text_size(px(13.0))
                            .font_weight(FontWeight::MEDIUM)
                            .text_color(theme::foreground())
                            .child("Release channel"),
                    )
                    .child(
                        div()
                            .text_size(px(12.0))
                            .text_color(theme::muted_foreground())
                            .child("Beta includes stable releases and GitHub prereleases."),
                    ),
            )
            .child(trigger),
    );

    if open && !disabled {
        let mut menu = div()
            .mx(px(20.0))
            .mb(px(12.0))
            .p(px(4.0))
            .rounded(px(8.0))
            .border_1()
            .border_color(theme::border_strong())
            .bg(theme::popover())
            .flex()
            .gap(px(6.0));

        for ch in [UpdateChannel::Stable, UpdateChannel::Beta] {
            let active = ch == value;
            let opt_id: SharedString = format!("ch-{}", ch.label()).into();
            menu = menu.child(
                div()
                    .id(opt_id)
                    .px(px(12.0))
                    .py(px(6.0))
                    .rounded(px(4.0))
                    .text_size(px(12.0))
                    .cursor_pointer()
                    .when(active, |d| {
                        d.bg(theme::accent())
                            .text_color(theme::foreground())
                            .font_weight(FontWeight::SEMIBOLD)
                    })
                    .when(!active, |d| {
                        d.text_color(theme::muted_foreground())
                            .hover(|s| s.bg(theme::accent()).text_color(theme::foreground()))
                    })
                    .on_click(cx.listener(move |this, _, _, cx| {
                        this.set_update_channel(ch, cx);
                    }))
                    .child(ch.label()),
            );
        }
        container = container.child(menu);
    }

    container
}

fn feedback_bar(text: String) -> Div {
    div()
        .w_full()
        .px(px(20.0))
        .py(px(10.0))
        .border_t_1()
        .border_color(theme::border_subtle())
        .bg(theme::emerald_bg())
        .text_size(px(12.0))
        .text_color(theme::emerald())
        .child(text)
}

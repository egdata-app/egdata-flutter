use gpui::prelude::FluentBuilder;
use gpui::{
    AnyElement, Context, Div, FontWeight, InteractiveElement, IntoElement, ParentElement,
    SharedString, StatefulInteractiveElement, Styled, div, px,
};

use crate::app_state::{
    AppState, CloudFilter, CloudQueueRunState, Route, format_duration_ms,
};
use crate::services::epic_auth::AuthStateKind;
use crate::services::manifest_cache::{CloudItemState, CloudQueueRecord};
use crate::theme;
use crate::ui::components::{
    ButtonTone, DotState, action_button, consent_banner, error_banner, eyebrow, icon_svg,
    icon_tile, page_heading, result_ledger, status_dot, vertical_scrollbar,
};

const QUEUE_PAGE_SIZE: usize = 50;

pub fn render_cloud(state: &AppState, cx: &mut Context<AppState>) -> AnyElement {
    if state.auth_status.state != AuthStateKind::SignedIn {
        return render_signed_out(state, cx);
    }
    render_signed_in(state, cx)
}

fn render_signed_out(state: &AppState, cx: &mut Context<AppState>) -> AnyElement {
    let connecting = state.auth_status.state == AuthStateKind::Connecting;

    let mut connect_copy = div()
        .flex_1()
        .min_w_0()
        .flex()
        .flex_col()
        .child(eyebrow("Optional account connection"))
        .child(
            div()
                .font_family(theme::FONT_DISPLAY)
                .text_size(px(24.0))
                .line_height(px(29.0))
                .font_weight(FontWeight::BOLD)
                .text_color(theme::foreground())
                .child("Your library is the index."),
        )
        .child(
            div()
                .font_family(theme::FONT_DISPLAY)
                .text_size(px(24.0))
                .line_height(px(29.0))
                .font_weight(FontWeight::BOLD)
                .text_color(theme::foreground())
                .child("Your credentials stay private."),
        )
        .child(
            div()
                .mt(px(10.0))
                .mb(px(18.0))
                .max_w(px(540.0))
                .text_size(px(13.0))
                .line_height(px(21.0))
                .text_color(theme::muted_foreground())
                .child(
                    "egdata.app asks Epic for your application library, fetches available launcher manifests, and sends only contribution files to egdata.app. Tokens stay encrypted by the operating system and never enter logs.",
                ),
        );

    if state.auth_status.state == AuthStateKind::Expired {
        connect_copy = connect_copy.child(
            div()
                .mb(px(12.0))
                .child(error_banner(
                    "Session expired.",
                    "Your previous session expired. Connect again to continue.".into(),
                )),
        );
    }

    if let Some(err) = &state.auth_error {
        connect_copy = connect_copy.child(
            div()
                .mb(px(12.0))
                .child(error_banner("Connection failed.", err.clone())),
        );
    }

    connect_copy = connect_copy
        .child(div().flex().child(action_button(
            "cloud-connect-epic",
            if connecting {
                "Waiting for Epic…"
            } else {
                "Connect Epic Games"
            },
            Some("external"),
            ButtonTone::Primary,
            connecting,
            None,
            cx.listener(|this, _, _, cx| this.connect_epic(cx)),
        )))
        .child(
            div()
                .mt(px(10.0))
                .text_size(px(12.0))
                .text_color(theme::muted_foreground())
                .child("A dedicated Epic sign-in window will open. Connecting is not required for local contributions."),
        );

    // Concentric radar rings matching .cloud-radar
    let radar = div()
        .w(px(240.0))
        .flex_none()
        .flex()
        .items_center()
        .justify_center()
        .child(
            div()
                .w(px(170.0))
                .h(px(170.0))
                .rounded_full()
                .border_1()
                .border_color(theme::css_hsla(204.0, 100.0, 52.0, 0.22))
                .bg(theme::css_hsla(204.0, 100.0, 52.0, 0.04))
                .flex()
                .items_center()
                .justify_center()
                .child(
                    div()
                        .w(px(114.0))
                        .h(px(114.0))
                        .rounded_full()
                        .border_1()
                        .border_color(theme::css_hsla(204.0, 100.0, 52.0, 0.18))
                        .flex()
                        .items_center()
                        .justify_center()
                        .child(
                            div()
                                .w(px(58.0))
                                .h(px(58.0))
                                .rounded_full()
                                .border_1()
                                .border_color(theme::css_hsla(204.0, 100.0, 52.0, 0.35))
                                .flex()
                                .items_center()
                                .justify_center()
                                .child(
                                    div()
                                        .w(px(16.0))
                                        .h(px(16.0))
                                        .rounded_full()
                                        .bg(theme::primary()),
                                ),
                        ),
                ),
        );

    div()
        .relative()
        .size_full()
        .child(
            div()
                .id("cloud-signed-out-scroll")
                .size_full()
                .overflow_y_scroll()
                .track_scroll(&state.scroll_cloud_page.handle)
                .child(
            div()
                .w_full()
                .max_w(px(1120.0))
                .mx_auto()
                .px(px(28.0))
                .pt(px(20.0))
                .pb(px(32.0))
                .flex()
                .flex_col()
                .gap(px(20.0))
                .child(page_heading(
                    "Epic Cloud",
                    "Cloud manifests",
                    "Contribute builds for games that are not installed on this device.",
                    Vec::new(),
                ))
                .child(
                    div()
                        .w_full()
                        .p(px(32.0))
                        .rounded(px(12.0))
                        .border_1()
                        .border_color(theme::border())
                        .bg(theme::card())
                        .flex()
                        .items_center()
                        .gap(px(28.0))
                        .child(radar)
                        .child(connect_copy),
                )
                .child(
                    div()
                        .w_full()
                        .flex()
                        .gap(px(14.0))
                        .child(trust_card("archive", "Scoped", "Library and manifest access only"))
                        .child(trust_card(
                            "shield",
                            "Encrypted",
                            "Session stored by the operating system",
                        ))
                        .child(trust_card("refresh", "Revocable", "Clear the session at any time")),
                ),
            ),
        )
        .child(vertical_scrollbar(&state.scroll_cloud_page))
        .into_any_element()
}

fn trust_card(icon: &'static str, title: &'static str, body: &'static str) -> Div {
    div()
        .flex_1()
        .min_w_0()
        .p(px(18.0))
        .rounded(px(12.0))
        .border_1()
        .border_color(theme::border())
        .bg(theme::card())
        .flex()
        .flex_col()
        .gap(px(8.0))
        .child(icon_tile(icon, false))
        .child(
            div()
                .font_family(theme::FONT_DISPLAY)
                .text_size(px(14.0))
                .font_weight(FontWeight::SEMIBOLD)
                .text_color(theme::foreground())
                .child(title),
        )
        .child(
            div()
                .text_size(px(12.0))
                .text_color(theme::muted_foreground())
                .child(body),
        )
}

fn render_signed_in(state: &AppState, cx: &mut Context<AppState>) -> AnyElement {
    let total = state.cloud_records.len();
    let completed = state
        .cloud_records
        .iter()
        .filter(|r| r.state.is_completed())
        .count();
    let is_active = state.cloud_run_state.is_active();
    let can_contribute = state.can_contribute();
    let can_retry = state.cloud_records.iter().any(|r| r.state.is_retryable());

    let filtered: Vec<&CloudQueueRecord> = state
        .cloud_records
        .iter()
        .filter(|r| state.cloud_filter.matches(r.state))
        .collect();
    let page_count = filtered.len().div_ceil(QUEUE_PAGE_SIZE).max(1);
    let page_idx = state.cloud_page.min(page_count - 1);
    let start = page_idx * QUEUE_PAGE_SIZE;
    let end = (start + QUEUE_PAGE_SIZE).min(filtered.len());
    let visible = &filtered[start..end];

    let selected = state
        .cloud_selected_id
        .as_deref()
        .and_then(|id| visible.iter().find(|r| r.id == id).copied())
        .or_else(|| visible.first().copied());

    let account_name = state
        .auth_status
        .display_name
        .as_deref()
        .unwrap_or("Epic account");
    let desc = format!("{account_name} connected · {total} applications in your sync list");

    let primary_action = if state.cloud_run_state == CloudQueueRunState::Paused {
        action_button(
            "cloud-resume",
            "Resume",
            Some("play"),
            ButtonTone::Primary,
            !can_contribute,
            None,
            cx.listener(|this, _, _, cx| this.start_or_resume_cloud_sync(cx)),
        )
    } else if is_active {
        action_button(
            "cloud-pause",
            "Pause",
            Some("pause"),
            ButtonTone::Primary,
            state.cloud_run_state != CloudQueueRunState::Running,
            None,
            cx.listener(|this, _, _, cx| this.pause_cloud_sync(cx)),
        )
    } else {
        action_button(
            "cloud-start",
            "Sync pending",
            Some("play"),
            ButtonTone::Primary,
            total == 0 || !can_contribute,
            None,
            cx.listener(|this, _, _, cx| this.start_or_resume_cloud_sync(cx)),
        )
    };

    let progress_pct = if total > 0 {
        (completed as f32 / total as f32).clamp(0.0, 1.0)
    } else {
        0.0
    };

    let dot = match state.cloud_run_state {
        CloudQueueRunState::Running | CloudQueueRunState::Fetching => DotState::Busy,
        CloudQueueRunState::Paused | CloudQueueRunState::Pausing => DotState::Warn,
        _ => DotState::Good,
    };

    let mut page = div()
        .w_full()
        .max_w(px(1120.0))
        .mx_auto()
        .px(px(28.0))
        .pt(px(20.0))
        .pb(px(32.0))
        .flex()
        .flex_col()
        .gap(px(14.0))
        .child(page_heading(
            "Epic Cloud",
            "Cloud sync",
            desc,
            vec![
                action_button(
                    "cloud-refresh",
                    "Refresh library",
                    Some("refresh"),
                    ButtonTone::Quiet,
                    is_active,
                    None,
                    cx.listener(|this, _, _, cx| this.refresh_cloud_library(cx)),
                ),
                action_button(
                    "cloud-disconnect",
                    "Disconnect",
                    None,
                    ButtonTone::Quiet,
                    is_active,
                    None,
                    cx.listener(|this, _, _, cx| this.disconnect_epic(cx)),
                ),
                primary_action,
            ],
        ))
        .child(result_ledger(state.cloud_last_result.as_ref()));

    if !can_contribute {
        page = page.child(consent_banner(
            "Cloud contribution actions are off until consent is enabled.",
            cx.listener(|this, _, _, cx| this.navigate(Route::Settings, cx)),
        ));
    }

    if let Some(err) = &state.cloud_error {
        page = page.child(error_banner("Cloud action failed.", err.clone()));
    }

    // Queue command bar
    page = page.child(
        div()
            .w_full()
            .px(px(18.0))
            .py(px(14.0))
            .rounded(px(12.0))
            .border_1()
            .border_color(theme::border())
            .bg(theme::card())
            .flex()
            .items_center()
            .justify_between()
            .gap(px(20.0))
            .child(
                div()
                    .flex_1()
                    .min_w_0()
                    .flex()
                    .flex_col()
                    .gap(px(7.0))
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap(px(8.0))
                            .child(status_dot(dot))
                            .child(
                                div()
                                    .text_size(px(13.0))
                                    .font_weight(FontWeight::SEMIBOLD)
                                    .text_color(theme::foreground())
                                    .child(state.cloud_run_state.label()),
                            )
                            .child(
                                div()
                                    .ml_auto()
                                    .text_size(px(12.0))
                                    .text_color(theme::muted_foreground())
                                    .child(format!("{completed} / {total}")),
                            ),
                    )
                    .child(
                        div()
                            .w_full()
                            .h(px(6.0))
                            .rounded_full()
                            .bg(theme::muted())
                            .overflow_hidden()
                            .child(
                                div()
                                    .h_full()
                                    .w(gpui::relative(progress_pct))
                                    .rounded_full()
                                    .bg(theme::primary()),
                            ),
                    )
                    .child(
                        div()
                            .text_size(px(11.0))
                            .text_color(theme::muted_foreground())
                            .child(format!(
                                "{} elapsed",
                                format_duration_ms(Some(state.cloud_elapsed_ms))
                            )),
                    ),
            )
            .child(
                div()
                    .flex()
                    .flex_none()
                    .items_center()
                    .gap(px(8.0))
                    .child(action_button(
                        "cloud-retry-all",
                        "Retry eligible",
                        Some("retry"),
                        ButtonTone::Quiet,
                        !can_retry || is_active || !can_contribute,
                        None,
                        cx.listener(|this, _, _, cx| this.retry_cloud_items(None, cx)),
                    ))
                    .child(action_button(
                        "cloud-clear",
                        "Clear completed",
                        None,
                        ButtonTone::Quiet,
                        is_active,
                        None,
                        cx.listener(|this, _, _, cx| this.clear_completed_cloud_items(cx)),
                    ))
                    .child(action_button(
                        "cloud-cancel",
                        "Cancel",
                        Some("cancel"),
                        ButtonTone::Danger,
                        !is_active,
                        None,
                        cx.listener(|this, _, _, cx| this.cancel_cloud_sync(cx)),
                    )),
            ),
    );

    // Filter pills
    let mut filter_bar = div().flex().flex_wrap().gap(px(6.0));
    for &f in CloudFilter::ALL {
        let count = if f == CloudFilter::All {
            None
        } else {
            let n = state
                .cloud_records
                .iter()
                .filter(|r| f.matches(r.state))
                .count();
            if n > 0 { Some(n) } else { None }
        };
        let active = state.cloud_filter == f;
        let id: SharedString = format!("cloud-filter-{}", f.label()).into();
        let mut pill = div()
            .id(id)
            .h(px(26.0))
            .px(px(10.0))
            .flex()
            .items_center()
            .gap(px(5.0))
            .rounded_full()
            .border_1()
            .text_size(px(11.0))
            .cursor_pointer()
            .on_click(cx.listener(move |this, _, _, cx| {
                this.cloud_filter = f;
                this.cloud_page = 0;
                cx.notify();
            }));

        if active {
            pill = pill
                .bg(theme::primary())
                .border_color(gpui::transparent_black())
                .text_color(theme::primary_foreground())
                .font_weight(FontWeight::SEMIBOLD);
        } else {
            pill = pill
                .bg(theme::css_hsla(224.0, 14.0, 16.0, 0.6))
                .border_color(theme::border_strong())
                .text_color(theme::muted_foreground())
                .font_weight(FontWeight::MEDIUM)
                .hover(|s| {
                    s.text_color(theme::foreground())
                        .border_color(theme::css_hsla(204.0, 100.0, 52.0, 0.45))
                });
        }
        pill = pill.child(f.label());
        if let Some(c) = count {
            pill = pill.child(div().text_size(px(10.0)).opacity(0.85).child(c.to_string()));
        }
        filter_bar = filter_bar.child(pill);
    }

    // Table panel
    let mut table_panel = div()
        .flex_1()
        .min_w_0()
        .rounded(px(12.0))
        .border_1()
        .border_color(theme::border())
        .bg(theme::card())
        .overflow_hidden()
        .flex()
        .flex_col()
        .child(
            div()
                .w_full()
                .px(px(16.0))
                .py(px(14.0))
                .bg(theme::card_header())
                .border_b_1()
                .border_color(theme::border_subtle())
                .flex()
                .flex_col()
                .gap(px(10.0))
                .child(
                    div()
                        .font_family(theme::FONT_DISPLAY)
                        .text_size(px(14.0))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(theme::foreground())
                        .child("Sync list"),
                )
                .child(filter_bar),
        );

    if visible.is_empty() {
        table_panel = table_panel.child(
            div()
                .py(px(44.0))
                .px(px(20.0))
                .flex()
                .flex_col()
                .items_center()
                .gap(px(6.0))
                .child(icon_svg("archive", 22.0, theme::muted_foreground()))
                .child(
                    div()
                        .text_size(px(14.0))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(theme::foreground())
                        .child(if state.cloud_filter == CloudFilter::All {
                            "No items".to_string()
                        } else {
                            format!("No {} items", state.cloud_filter.label().to_lowercase())
                        }),
                )
                .child(
                    div()
                        .text_size(px(12.0))
                        .text_color(theme::muted_foreground())
                        .child("Choose another filter or refresh your Epic library."),
                ),
        );
    } else {
        // Header row
        let header = div()
            .w_full()
            .flex()
            .items_center()
            .px(px(14.0))
            .py(px(10.0))
            .bg(theme::card_solid())
            .border_b_1()
            .border_color(theme::border_subtle())
            .text_size(px(11.0))
            .font_weight(FontWeight::MEDIUM)
            .text_color(theme::muted_foreground())
            .child(div().flex_1().child("Application"))
            .child(div().w(px(130.0)).flex_none().child("Status"))
            .child(div().w(px(72.0)).flex_none().child("Attempts"))
            .child(div().w(px(80.0)).flex_none().child("Duration"));

        let mut rows_box = div()
            .id("cloud-table-scroll")
            .max_h(px(420.0))
            .w_full()
            .overflow_y_scroll()
            .track_scroll(&state.scroll_cloud_table.handle)
            .pr(px(8.0))
            .flex()
            .flex_col();

        for item in visible {
            let is_sel = selected.map(|s| s.id == item.id).unwrap_or(false);
            let row_id: SharedString = format!("cloud-row-{}", item.id).into();
            let select_id = item.id.clone();

            rows_box = rows_box.child(
                div()
                    .id(row_id)
                    .w_full()
                    .flex()
                    .items_center()
                    .px(px(14.0))
                    .py(px(10.0))
                    .border_b_1()
                    .border_color(theme::css_hsla(224.0, 14.0, 20.0, 0.4))
                    .cursor_pointer()
                    .when(is_sel, |d| d.bg(theme::primary_tint()))
                    .hover(|s| s.bg(theme::row_hover()))
                    .on_click(cx.listener(move |this, _, _, cx| {
                        this.cloud_selected_id = Some(select_id.clone());
                        cx.notify();
                    }))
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
                                    .font_weight(FontWeight::MEDIUM)
                                    .text_color(theme::foreground())
                                    .truncate()
                                    .child(item.display_name().to_string()),
                            )
                            .child(
                                div()
                                    .font_family(theme::FONT_MONO)
                                    .text_size(px(11.0))
                                    .text_color(theme::muted_foreground())
                                    .truncate()
                                    .child(item.item.app_name.clone()),
                            ),
                    )
                    .child(div().w(px(130.0)).flex_none().child(queue_badge(item.state)))
                    .child(
                        div()
                            .w(px(72.0))
                            .flex_none()
                            .text_size(px(12.0))
                            .text_color(theme::foreground())
                            .child(item.attempts.to_string()),
                    )
                    .child(
                        div()
                            .w(px(80.0))
                            .flex_none()
                            .text_size(px(12.0))
                            .text_color(theme::muted_foreground())
                            .child(format_duration_ms(item.duration_ms())),
                    ),
            );
        }

        let pagination = div()
            .w_full()
            .px(px(16.0))
            .py(px(10.0))
            .border_t_1()
            .border_color(theme::border_subtle())
            .flex()
            .items_center()
            .justify_between()
            .text_size(px(12.0))
            .text_color(theme::muted_foreground())
            .child(format!("{}–{} of {}", start + 1, end, filtered.len()))
            .child(
                div()
                    .flex()
                    .items_center()
                    .gap(px(10.0))
                    .child(action_button(
                        "cloud-prev-page",
                        "Previous",
                        None,
                        ButtonTone::Quiet,
                        page_idx == 0,
                        None,
                        cx.listener(move |this, _, _, cx| {
                            this.cloud_page = page_idx.saturating_sub(1);
                            cx.notify();
                        }),
                    ))
                    .child(format!("Page {} of {}", page_idx + 1, page_count))
                    .child(action_button(
                        "cloud-next-page",
                        "Next",
                        None,
                        ButtonTone::Quiet,
                        page_idx + 1 >= page_count,
                        None,
                        cx.listener(move |this, _, _, cx| {
                            this.cloud_page = (page_idx + 1).min(page_count - 1);
                            cx.notify();
                        }),
                    )),
            );

        table_panel = table_panel
            .child(header)
            .child(
                div()
                    .relative()
                    .w_full()
                    .overflow_hidden()
                    .child(rows_box)
                    .child(vertical_scrollbar(&state.scroll_cloud_table)),
            )
            .child(pagination);
    }

    // Item inspector sidebar
    let inspector = render_inspector(selected, can_contribute, cx);

    page = page.child(
        div()
            .w_full()
            .flex()
            .items_start()
            .gap(px(16.0))
            .child(table_panel)
            .child(inspector),
    );

    div()
        .relative()
        .size_full()
        .child(
            div()
                .id("cloud-signed-in-scroll")
                .size_full()
                .overflow_y_scroll()
                .track_scroll(&state.scroll_cloud_page.handle)
                .child(page),
        )
        .child(vertical_scrollbar(&state.scroll_cloud_page))
        .into_any_element()
}

fn render_inspector(
    item: Option<&CloudQueueRecord>,
    can_contribute: bool,
    cx: &mut Context<AppState>,
) -> Div {
    let Some(item) = item else {
        return div()
            .w(px(320.0))
            .flex_none()
            .px(px(20.0))
            .py(px(36.0))
            .rounded(px(12.0))
            .border_1()
            .border_color(theme::border())
            .bg(theme::card())
            .flex()
            .flex_col()
            .items_center()
            .gap(px(12.0))
            .child(
                div()
                    .w(px(44.0))
                    .h(px(44.0))
                    .rounded_full()
                    .bg(theme::muted())
                    .flex()
                    .items_center()
                    .justify_center()
                    .child(icon_svg("info", 18.0, theme::muted_foreground())),
            )
            .child(eyebrow("Item inspector"))
            .child(
                div()
                    .font_family(theme::FONT_DISPLAY)
                    .text_size(px(16.0))
                    .font_weight(FontWeight::SEMIBOLD)
                    .text_color(theme::foreground())
                    .child("Nothing selected"),
            )
            .child(
                div()
                    .text_center()
                    .text_size(px(12.0))
                    .text_color(theme::muted_foreground())
                    .child("Select a sync-list item to inspect its metadata and safe diagnostic detail."),
            );
    };

    let item_id_retry = item.id.clone();
    let item_id_remove = item.id.clone();

    let mut panel = div()
        .w(px(320.0))
        .flex_none()
        .p(px(18.0))
        .rounded(px(12.0))
        .border_1()
        .border_color(theme::border())
        .bg(theme::card())
        .flex()
        .flex_col()
        .gap(px(16.0))
        .child(
            div()
                .flex()
                .flex_col()
                .gap(px(6.0))
                .child(eyebrow("Item inspector"))
                .child(
                    div()
                        .font_family(theme::FONT_DISPLAY)
                        .text_size(px(17.0))
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(theme::foreground())
                        .child(item.display_name().to_string()),
                )
                .child(div().flex().child(queue_badge(item.state))),
        )
        .child(
            div()
                .px(px(12.0))
                .py(px(10.0))
                .rounded(px(8.0))
                .border_1()
                .border_color(theme::border_subtle())
                .bg(theme::card_subsurface())
                .flex()
                .flex_col()
                .gap(px(5.0))
                .child(
                    div()
                        .text_size(px(11.0))
                        .text_color(theme::muted_foreground())
                        .child("Application ID"),
                )
                .child(
                    div()
                        .font_family(theme::FONT_MONO)
                        .text_size(px(12.0))
                        .text_color(theme::primary())
                        .child(item.item.app_name.clone()),
                ),
        )
        .child(
            div()
                .flex()
                .gap(px(10.0))
                .child(inspector_metric("Attempts", item.attempts.to_string()))
                .child(inspector_metric(
                    "Duration",
                    format_duration_ms(item.duration_ms()),
                )),
        )
        .child(
            div()
                .flex()
                .flex_col()
                .gap(px(8.0))
                .child(
                    div()
                        .flex()
                        .items_center()
                        .justify_between()
                        .child(
                            div()
                                .text_size(px(12.0))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(theme::foreground())
                                .child("Diagnostic"),
                        )
                        .child(
                            div()
                                .text_size(px(11.0))
                                .text_color(theme::muted_foreground())
                                .child(if item.error_code.is_some() {
                                    "Attention needed"
                                } else {
                                    "No issues reported"
                                }),
                        ),
                )
                .child(if let Some(code) = &item.error_code {
                    div()
                        .px(px(12.0))
                        .py(px(10.0))
                        .rounded(px(8.0))
                        .border_1()
                        .border_color(theme::danger_border())
                        .bg(theme::danger_bg())
                        .flex()
                        .flex_col()
                        .gap(px(4.0))
                        .child(
                            div()
                                .flex()
                                .items_center()
                                .gap(px(6.0))
                                .font_family(theme::FONT_MONO)
                                .text_size(px(12.0))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(theme::danger_text())
                                .child(icon_svg("info", 14.0, theme::danger_text()))
                                .child(code.clone()),
                        )
                        .child(
                            div()
                                .text_size(px(12.0))
                                .text_color(theme::danger_text())
                                .child(item.message.clone().unwrap_or_default()),
                        )
                } else {
                    div()
                        .text_size(px(12.0))
                        .text_color(theme::muted_foreground())
                        .child("This item has no diagnostic message.")
                }),
        );

    let mut actions = div().flex().flex_col().gap(px(8.0));
    if item.state.is_retryable() {
        actions = actions.child(action_button(
            "inspector-retry",
            "Retry item",
            Some("retry"),
            ButtonTone::Primary,
            !can_contribute,
            None,
            cx.listener(move |this, _, _, cx| {
                this.retry_cloud_items(Some(&item_id_retry), cx);
            }),
        ));
    }
    if item.state != CloudItemState::Running {
        actions = actions
            .child(action_button(
                "inspector-remove",
                "Remove from sync list",
                None,
                ButtonTone::Danger,
                false,
                None,
                cx.listener(move |this, _, _, cx| {
                    this.remove_cloud_item(&item_id_remove, cx);
                }),
            ))
            .child(
                div()
                    .text_size(px(11.0))
                    .line_height(px(16.0))
                    .text_color(theme::muted_foreground())
                    .child("Removal only affects this sync list. It does not change your Epic library."),
            );
    }
    panel = panel.child(actions);
    panel
}

fn inspector_metric(label: &'static str, value: String) -> Div {
    div()
        .flex_1()
        .px(px(12.0))
        .py(px(10.0))
        .rounded(px(8.0))
        .border_1()
        .border_color(theme::border_subtle())
        .bg(theme::card_subsurface())
        .flex()
        .flex_col()
        .gap(px(4.0))
        .child(
            div()
                .text_size(px(11.0))
                .text_color(theme::muted_foreground())
                .child(label),
        )
        .child(
            div()
                .font_family(theme::FONT_DISPLAY)
                .text_size(px(15.0))
                .font_weight(FontWeight::SEMIBOLD)
                .text_color(theme::foreground())
                .child(value),
        )
}

fn queue_badge(state: CloudItemState) -> Div {
    let (bg, border, fg) = match state {
        CloudItemState::Uploaded => (theme::emerald_bg(), theme::emerald_border(), theme::emerald()),
        CloudItemState::Running | CloudItemState::Pending => (
            theme::primary_soft(),
            theme::primary_border(),
            theme::primary(),
        ),
        CloudItemState::Skipped => (theme::amber_bg(), theme::amber_border(), theme::amber()),
        CloudItemState::Failed => (
            theme::danger_bg(),
            theme::danger_border(),
            theme::danger_text(),
        ),
        _ => (
            theme::secondary(),
            theme::css_hsl(224.0, 14.0, 24.0),
            theme::foreground(),
        ),
    };

    div()
        .h(px(22.0))
        .px(px(8.0))
        .flex()
        .items_center()
        .gap(px(5.0))
        .rounded_full()
        .border_1()
        .border_color(border)
        .bg(bg)
        .text_color(fg)
        .text_size(px(11.0))
        .font_weight(FontWeight::MEDIUM)
        .child(div().w(px(6.0)).h(px(6.0)).rounded_full().bg(fg))
        .child(state.label())
}

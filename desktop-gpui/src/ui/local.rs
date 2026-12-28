use gpui::prelude::FluentBuilder;
use gpui::{
    AnyElement, Context, Div, FontWeight, InteractiveElement, IntoElement, ParentElement,
    SharedString, StatefulInteractiveElement, Styled, div, px,
};

use crate::app_state::{AppState, Route, format_timestamp_short};
use crate::services::local_scanner::{LocalItemKind, LocalManifestItem, SourceHealth};
use crate::theme;
use crate::ui::components::{
    ButtonTone, DotState, action_button, checkbox_box, consent_banner, error_banner, icon_svg,
    page_heading, result_ledger, state_panel, status_dot, vertical_scrollbar,
};

pub fn render_local(state: &AppState, cx: &mut Context<AppState>) -> AnyElement {
    let all_items = state.local_snapshot.all_items();
    let uploadable = state.local_snapshot.uploadable_items();
    let selected_ids: Vec<String> = uploadable
        .iter()
        .filter(|i| state.local_selected_ids.contains(&i.id))
        .map(|i| i.id.clone())
        .collect();
    let uploadable_ids: Vec<String> = uploadable.iter().map(|i| i.id.clone()).collect();
    let selected_count = selected_ids.len();
    let uploadable_count = uploadable.len();
    let total_count = all_items.len();
    let all_selected = uploadable_count > 0 && selected_count == uploadable_count;
    let indeterminate = selected_count > 0 && !all_selected;
    let working = state.local_scanning || state.local_uploading;
    let can_contribute = state.can_contribute();

    let mut page = div()
        .size_full()
        .max_w(px(1120.0))
        .mx_auto()
        .px(px(28.0))
        .pt(px(20.0))
        .pb(px(20.0))
        .flex()
        .flex_col()
        .gap(px(14.0))
        .overflow_hidden();

    // Heading
    let selected_for_upload = selected_ids.clone();
    page = page.child(page_heading(
        "Local device",
        "Local manifests",
        "Review grouped launcher records. Add-ons stay individually selectable and are always included in Upload all.",
        vec![
            action_button(
                "local-scan-again",
                if state.local_scanning { "Scanning…" } else { "Scan again" },
                Some("refresh"),
                ButtonTone::Quiet,
                working,
                None,
                cx.listener(|this, _, _, cx| this.trigger_local_scan(cx)),
            ),
            action_button(
                "local-upload-selected",
                if state.local_uploading { "Uploading…" } else { "Upload selected" },
                Some("upload"),
                ButtonTone::Primary,
                selected_count == 0 || working || !can_contribute,
                Some(selected_count),
                cx.listener(move |this, _, _, cx| {
                    this.upload_local_ids(selected_for_upload.clone(), cx);
                }),
            ),
        ],
    ));

    // Result ledger
    page = page.child(result_ledger(state.local_last_result.as_ref()));

    // Consent banner
    if !can_contribute {
        page = page.child(consent_banner(
            "Manifest upload is off until contribution consent is enabled.",
            cx.listener(|this, _, _, cx| this.navigate(Route::Settings, cx)),
        ));
    }

    // Error banner
    if let Some(err) = &state.local_error {
        page = page.child(error_banner("Local action failed.", err.clone()));
    }

    // Source status strip
    let dot = match state.local_snapshot.health {
        SourceHealth::Healthy => DotState::Good,
        SourceHealth::Scanning => DotState::Busy,
        SourceHealth::Attention => DotState::Warn,
    };
    let status_title = match state.local_snapshot.health {
        SourceHealth::Healthy => "Source healthy",
        SourceHealth::Scanning => "Scanning launcher records",
        SourceHealth::Attention => "Source needs attention",
    };
    let last_scan_str = format_timestamp_short(state.local_snapshot.scanned_at.as_deref());

    page = page.child(
        div()
            .w_full()
            .flex_none()
            .flex()
            .items_center()
            .justify_between()
            .gap(px(18.0))
            .px(px(14.0))
            .py(px(9.0))
            .rounded(px(12.0))
            .border_1()
            .border_color(theme::border())
            .bg(theme::card())
            .child(
                div()
                    .flex()
                    .items_center()
                    .gap(px(10.0))
                    .min_w_0()
                    .child(status_dot(dot))
                    .child(
                        div()
                            .flex()
                            .flex_col()
                            .gap(px(2.0))
                            .min_w_0()
                            .child(
                                div()
                                    .text_size(px(13.0))
                                    .font_weight(FontWeight::SEMIBOLD)
                                    .text_color(theme::foreground())
                                    .child(status_title),
                            )
                            .child(
                                div()
                                    .text_size(px(12.0))
                                    .text_color(theme::muted_foreground())
                                    .child(state.local_snapshot.source_label.clone()),
                            ),
                    ),
            )
            .child(
                div()
                    .flex()
                    .flex_none()
                    .items_center()
                    .child(status_metric("Records", total_count.to_string()))
                    .child(status_metric("Ready", uploadable_count.to_string()))
                    .child(status_metric("Last scan", last_scan_str)),
            ),
    );

    // Main workbench or empty state
    if state.local_snapshot.groups.is_empty() && state.local_snapshot.issues.is_empty() {
        page = page.child(state_panel(
            "files",
            if state.local_scanning {
                "Reading launcher records"
            } else {
                "No launcher manifests found"
            },
            if state.local_scanning {
                "Checking the standard Epic manifest directory…"
            } else {
                "Install or update a game in Epic Games Launcher, then scan again. egdata.app only checks expected launcher folders."
            },
            if state.local_scanning {
                None
            } else {
                Some(action_button(
                    "local-empty-scan",
                    "Scan again",
                    Some("refresh"),
                    ButtonTone::Quiet,
                    false,
                    None,
                    cx.listener(|this, _, _, cx| this.trigger_local_scan(cx)),
                ))
            },
        ));
    } else if !state.local_snapshot.groups.is_empty() {
        let all_for_upload = uploadable_ids.clone();
        let mut groups_list = div()
            .id("local-manifest-groups-scroll")
            .size_full()
            .overflow_y_scroll()
            .track_scroll(&state.scroll_local_groups.handle)
            .pr(px(8.0))
            .flex()
            .flex_col();

        for group in &state.local_snapshot.groups {
            let group_subtitle = if group.addons.is_empty() {
                "Base game".to_string()
            } else if group.addons.len() == 1 {
                "1 add-on".to_string()
            } else {
                format!("{} add-ons", group.addons.len())
            };

            let mut group_el = div()
                .w_full()
                .flex()
                .flex_col()
                .child(
                    div()
                        .w_full()
                        .flex()
                        .items_center()
                        .gap(px(10.0))
                        .px(px(16.0))
                        .py(px(9.0))
                        .bg(theme::group_header_bg())
                        .border_b_1()
                        .border_color(theme::border_subtle())
                        .child(
                            div()
                                .w(px(3.0))
                                .h(px(14.0))
                                .rounded_full()
                                .bg(theme::primary()),
                        )
                        .child(
                            div()
                                .flex_1()
                                .font_family(theme::FONT_DISPLAY)
                                .text_size(px(13.0))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(theme::foreground())
                                .child(group.display_name.clone()),
                        )
                        .child(
                            div()
                                .text_size(px(11.0))
                                .text_color(theme::muted_foreground())
                                .child(group_subtitle),
                        ),
                );

            for item in group.all_items() {
                let is_sel = state.local_selected_ids.contains(&item.id);
                group_el = group_el.child(render_manifest_row(item, is_sel, cx));
            }
            groups_list = groups_list.child(group_el);
        }

        page = page.child(
            div()
                .flex_1()
                .min_h(px(160.0))
                .w_full()
                .flex()
                .flex_col()
                .rounded(px(12.0))
                .border_1()
                .border_color(theme::border())
                .bg(theme::card())
                .overflow_hidden()
                .child(
                    div()
                        .w_full()
                        .flex_none()
                        .flex()
                        .items_center()
                        .gap(px(12.0))
                        .px(px(16.0))
                        .py(px(12.0))
                        .bg(theme::card_header())
                        .border_b_1()
                        .border_color(theme::border_subtle())
                        .child(checkbox_box(
                            "local-select-all",
                            all_selected,
                            indeterminate,
                            uploadable_count == 0,
                            cx.listener(|this, _, _, cx| this.toggle_select_all_local(cx)),
                        ))
                        .child(
                            div()
                                .flex_1()
                                .flex()
                                .flex_col()
                                .gap(px(2.0))
                                .child(
                                    div()
                                        .font_family(theme::FONT_DISPLAY)
                                        .text_size(px(14.0))
                                        .font_weight(FontWeight::SEMIBOLD)
                                        .text_color(theme::foreground())
                                        .child("Discovered records"),
                                )
                                .child(
                                    div()
                                        .text_size(px(12.0))
                                        .text_color(theme::muted_foreground())
                                        .child(format!(
                                            "{selected_count} selected of {uploadable_count} ready"
                                        )),
                                ),
                        )
                        .child(action_button(
                            "local-upload-all",
                            format!("Upload all {uploadable_count}"),
                            Some("upload"),
                            ButtonTone::Quiet,
                            uploadable_count == 0 || working || !can_contribute,
                            None,
                            cx.listener(move |this, _, _, cx| {
                                this.upload_local_ids(all_for_upload.clone(), cx);
                            }),
                        )),
                )
                .child(
                    div()
                        .relative()
                        .flex_1()
                        .min_h_0()
                        .w_full()
                        .overflow_hidden()
                        .child(groups_list)
                        .child(vertical_scrollbar(&state.scroll_local_groups)),
                ),
        );
    }

    // Discovery issues panel
    if !state.local_snapshot.issues.is_empty() {
        let mut issue_rows = div()
            .id("local-issues-scroll")
            .max_h(px(128.0))
            .w_full()
            .overflow_y_scroll()
            .track_scroll(&state.scroll_local_issues.handle)
            .pr(px(8.0))
            .flex()
            .flex_col();

        for (idx, issue) in state.local_snapshot.issues.iter().enumerate() {
            let is_last = idx + 1 == state.local_snapshot.issues.len();
            let mut row = div()
                .w_full()
                .flex()
                .items_center()
                .gap(px(10.0))
                .px(px(16.0))
                .py(px(9.0))
                .text_size(px(12.0))
                .child(
                    div()
                        .px(px(7.0))
                        .py(px(2.0))
                        .rounded(px(4.0))
                        .bg(theme::danger_bg())
                        .text_color(theme::danger_text())
                        .font_family(theme::FONT_MONO)
                        .text_size(px(11.0))
                        .child(issue.code.clone()),
                )
                .child(
                    div()
                        .font_weight(FontWeight::SEMIBOLD)
                        .text_color(theme::foreground())
                        .child(issue.file_name.clone()),
                )
                .child(
                    div()
                        .text_color(theme::muted_foreground())
                        .child(issue.message.clone()),
                );
            if !is_last {
                row = row
                    .border_b_1()
                    .border_color(theme::css_hsla(0.0, 72.0, 54.0, 0.14));
            }
            issue_rows = issue_rows.child(row);
        }

        page = page.child(
            div()
                .w_full()
                .flex_none()
                .flex()
                .flex_col()
                .rounded(px(12.0))
                .border_1()
                .border_color(theme::danger_border())
                .bg(theme::danger_panel_bg())
                .overflow_hidden()
                .child(
                    div()
                        .w_full()
                        .flex()
                        .items_center()
                        .justify_between()
                        .px(px(16.0))
                        .py(px(10.0))
                        .border_b_1()
                        .border_color(theme::css_hsla(0.0, 72.0, 54.0, 0.2))
                        .child(
                            div()
                                .font_family(theme::FONT_DISPLAY)
                                .text_size(px(13.0))
                                .font_weight(FontWeight::SEMIBOLD)
                                .text_color(theme::danger_text())
                                .child("Discovery issues"),
                        )
                        .child(
                            div()
                                .text_size(px(11.0))
                                .font_weight(FontWeight::MEDIUM)
                                .text_color(theme::danger_text())
                                .child(format!(
                                    "{} need attention",
                                    state.local_snapshot.issues.len()
                                )),
                        ),
                )
                .child(
                    div()
                        .relative()
                        .w_full()
                        .overflow_hidden()
                        .child(issue_rows)
                        .child(vertical_scrollbar(&state.scroll_local_issues)),
                ),
        );
    }

    page.into_any_element()
}

fn status_metric(label: &'static str, value: String) -> Div {
    div()
        .min_w(px(96.0))
        .px(px(14.0))
        .border_l_1()
        .border_color(theme::border_subtle())
        .flex()
        .flex_col()
        .gap(px(2.0))
        .child(
            div()
                .text_size(px(11.0))
                .text_color(theme::muted_foreground())
                .child(label),
        )
        .child(
            div()
                .font_family(theme::FONT_DISPLAY)
                .text_size(px(14.0))
                .font_weight(FontWeight::SEMIBOLD)
                .text_color(theme::foreground())
                .child(value),
        )
}

fn render_manifest_row(
    item: &LocalManifestItem,
    selected: bool,
    cx: &mut Context<AppState>,
) -> Div {
    let unavailable = !item.is_uploadable();
    let item_id = item.id.clone();
    let check_id: SharedString = format!("local-check-{}", item.id).into();
    let is_base = item.kind == LocalItemKind::Base;

    let (marker_bg, marker_fg, marker_icon) = if is_base {
        (
            theme::css_hsla(204.0, 100.0, 52.0, 0.12),
            theme::primary(),
            "archive",
        )
    } else {
        (theme::muted(), theme::muted_foreground(), "chevron")
    };

    let (ready_bg, ready_fg, ready_text) = if unavailable {
        let msg = item
            .issue
            .as_ref()
            .map(|(_, m)| m.clone())
            .unwrap_or_else(|| "Binary missing".to_string());
        (theme::danger_bg(), theme::danger_text(), msg)
    } else {
        (theme::emerald_bg(), theme::emerald(), "Ready".to_string())
    };

    let version_text = item.version.clone().unwrap_or_else(|| "—".to_string());
    let version_muted = item.version.is_none();

    let mut row = div()
        .w_full()
        .flex()
        .items_center()
        .gap(px(12.0))
        .px(px(16.0))
        .py(px(10.0))
        .border_b_1()
        .border_color(theme::css_hsla(224.0, 14.0, 20.0, 0.4))
        .hover(|s| s.bg(theme::row_hover()))
        .child(checkbox_box(
            check_id,
            selected,
            false,
            unavailable,
            cx.listener(move |this, _, _, cx| this.toggle_local_select(&item_id, cx)),
        ))
        .child(
            div()
                .w(px(26.0))
                .h(px(26.0))
                .flex_none()
                .flex()
                .items_center()
                .justify_center()
                .rounded(px(6.0))
                .bg(marker_bg)
                .child(icon_svg(marker_icon, 14.0, marker_fg)),
        )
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
                        .child(item.display_name.clone()),
                )
                .child(
                    div()
                        .font_family(theme::FONT_MONO)
                        .text_size(px(11.0))
                        .text_color(theme::muted_foreground())
                        .truncate()
                        .child(format!("{} · {}", item.app_name, item.source_file)),
                ),
        )
        .child(
            div()
                .w(px(72.0))
                .flex_none()
                .flex()
                .justify_center()
                .py(px(2.0))
                .px(px(8.0))
                .rounded_full()
                .border_1()
                .border_color(theme::css_hsl(224.0, 14.0, 24.0))
                .bg(theme::secondary())
                .text_size(px(10.0))
                .font_weight(FontWeight::SEMIBOLD)
                .text_color(theme::foreground())
                .child(if is_base { "BASE" } else { "ADD-ON" }),
        )
        .child(
            div()
                .w(px(130.0))
                .flex_none()
                .font_family(theme::FONT_MONO)
                .text_size(px(11.0))
                .text_color(theme::muted_foreground())
                .when(version_muted, |d| d.opacity(0.45))
                .truncate()
                .child(version_text),
        )
        .child(
            div()
                .flex_none()
                .flex()
                .items_center()
                .gap(px(6.0))
                .px(px(9.0))
                .py(px(3.0))
                .rounded_full()
                .bg(ready_bg)
                .text_color(ready_fg)
                .text_size(px(11.0))
                .font_weight(FontWeight::MEDIUM)
                .child(div().w(px(6.0)).h(px(6.0)).rounded_full().bg(ready_fg))
                .child(ready_text),
        );

    if unavailable {
        row = row.opacity(0.72);
    }
    row
}

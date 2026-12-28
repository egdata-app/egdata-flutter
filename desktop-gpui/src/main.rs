#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod app_state;
mod assets;
mod services;
mod theme;
mod ui;

use std::env;
use std::sync::mpsc;
use std::time::Duration;

use gpui::{
    App, AppContext, Bounds, Entity, QuitMode, TitlebarOptions, WindowBounds, WindowDecorations,
    WindowHandle, WindowOptions, px, size,
};
use gpui_platform::application;
use single_instance::SingleInstance;

use crate::app_state::{AppState, Route};
use crate::assets::EmbeddedAssets;
use crate::services::tray::{AppTray, TrayCommand};

fn parse_cli_route() -> Option<Route> {
    for arg in env::args().skip(1) {
        if let Some(val) = arg.strip_prefix("--route=") {
            return match val {
                "onboarding" => Some(Route::Onboarding),
                "local" => Some(Route::Local),
                "cloud" => Some(Route::Cloud),
                "settings" => Some(Route::Settings),
                "about" => Some(Route::About),
                _ => None,
            };
        }
    }
    None
}

fn has_flag(flag: &str) -> bool {
    env::args().skip(1).any(|a| a == flag)
}

fn open_main_window(
    cx: &mut App,
    state_entity: Entity<AppState>,
) -> gpui::Task<gpui::Result<WindowHandle<AppState>>> {
    let bounds = Bounds::centered(None, size(px(1200.0), px(760.0)), cx);
    cx.open_window(
        WindowOptions {
            window_bounds: Some(WindowBounds::Windowed(bounds)),
            window_min_size: Some(size(px(640.0), px(520.0))),
            titlebar: Some(TitlebarOptions {
                title: Some("egdata.app".into()),
                appears_transparent: true,
                traffic_light_position: Some(gpui::point(px(12.0), px(9.0))),
            }),
            window_decorations: Some(WindowDecorations::Client),
            ..Default::default()
        },
        move |_, _| state_entity.clone(),
    )
}

fn main() {
    if has_flag("--epic-auth-window") {
        services::epic_auth::run_epic_auth_helper_process();
    }

    let allow_multi = has_flag("--allow-multi") || parse_cli_route().is_some();
    let hidden_launch = has_flag("--hidden");
    let _instance_guard = if allow_multi {
        None
    } else {
        let guard = SingleInstance::new("app.egdata.desktop.single-instance")
            .expect("create single instance lock");
        if !guard.is_single() {
            return;
        }
        Some(guard)
    };

    let (tray_tx, tray_rx) = mpsc::channel::<TrayCommand>();
    let _tray = if allow_multi {
        None
    } else {
        AppTray::create(tray_tx).ok()
    };

    let cli_route = parse_cli_route();

    application()
        .with_assets(EmbeddedAssets)
        .with_quit_mode(QuitMode::Explicit)
        .run(move |cx: &mut App| {
            let _ = cx.text_system().add_fonts(EmbeddedAssets::fonts());

            let state_entity = cx.new(|cx| {
                let mut state = AppState::new();
                if let Some(r) = cli_route {
                    state.route = r;
                }
                state.start_background_tasks(cx);
                state
            });

            // Open initial window (unless started --hidden in tray) and poll tray commands
            let state_for_loop = state_entity.clone();
            cx.spawn(async move |cx| {
                let mut main_window: Option<WindowHandle<AppState>> = if hidden_launch {
                    None
                } else {
                    let task = cx.update(|cx| open_main_window(cx, state_for_loop.clone()));
                    task.await.ok()
                };

                loop {
                    cx.background_executor()
                        .timer(Duration::from_millis(80))
                        .await;
                    while let Ok(cmd) = tray_rx.try_recv() {
                        match cmd {
                            TrayCommand::OpenWindow => {
                                let alive = main_window
                                    .as_ref()
                                    .map(|h| {
                                        cx.update(|cx| {
                                            h.update(cx, |_, window, _| {
                                                window.activate_window();
                                            })
                                            .is_ok()
                                        })
                                    })
                                    .unwrap_or(false);
                                if !alive {
                                    let task =
                                        cx.update(|cx| open_main_window(cx, state_for_loop.clone()));
                                    main_window = task.await.ok();
                                }
                            }
                            TrayCommand::Quit => {
                                cx.update(|cx| cx.quit());
                                return;
                            }
                        }
                    }
                }
            })
            .detach();
        });
}

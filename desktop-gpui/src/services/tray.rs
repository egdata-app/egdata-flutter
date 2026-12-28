use std::sync::mpsc;

use muda::{Menu, MenuEvent, MenuItem};
use tray_icon::{Icon, MouseButton, MouseButtonState, TrayIcon, TrayIconBuilder, TrayIconEvent};

use crate::assets::EmbeddedAssets;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TrayCommand {
    OpenWindow,
    Quit,
}

pub struct AppTray {
    _tray: TrayIcon,
}

impl AppTray {
    pub fn create(tx: mpsc::Sender<TrayCommand>) -> anyhow::Result<Self> {
        let img = image::load_from_memory(EmbeddedAssets::app_icon_png())?.to_rgba8();
        let (width, height) = img.dimensions();
        let icon = Icon::from_rgba(img.into_raw(), width, height)?;

        let menu = Menu::new();
        let open_item = MenuItem::new("Open egdata.app", true, None);
        let quit_item = MenuItem::new("Quit", true, None);
        let open_id = open_item.id().clone();
        let quit_id = quit_item.id().clone();

        menu.append(&open_item)?;
        menu.append(&quit_item)?;

        let tray = TrayIconBuilder::new()
            .with_tooltip("egdata.app")
            .with_icon(icon)
            .with_menu(Box::new(menu))
            .build()?;

        let tx_menu = tx.clone();
        std::thread::spawn(move || {
            let menu_rx = MenuEvent::receiver();
            let tray_rx = TrayIconEvent::receiver();
            loop {
                while let Ok(ev) = menu_rx.try_recv() {
                    if ev.id == open_id {
                        let _ = tx_menu.send(TrayCommand::OpenWindow);
                    } else if ev.id == quit_id {
                        let _ = tx_menu.send(TrayCommand::Quit);
                    }
                }
                while let Ok(ev) = tray_rx.try_recv() {
                    if let TrayIconEvent::Click {
                        button: MouseButton::Left,
                        button_state: MouseButtonState::Up,
                        ..
                    } = ev
                    {
                        let _ = tx.send(TrayCommand::OpenWindow);
                    }
                }
                std::thread::sleep(std::time::Duration::from_millis(60));
            }
        });

        Ok(Self { _tray: tray })
    }
}

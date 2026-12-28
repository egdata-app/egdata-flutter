use std::borrow::Cow;

use gpui::{AssetSource, Result, SharedString};

pub struct EmbeddedAssets;

impl EmbeddedAssets {
    pub fn fonts() -> Vec<Cow<'static, [u8]>> {
        vec![
            Cow::Borrowed(include_bytes!(
                "../assets/fonts/PlusJakartaSans-VariableFont_wght.ttf"
            )),
            Cow::Borrowed(include_bytes!("../assets/fonts/Sora-VariableFont_wght.ttf")),
            Cow::Borrowed(include_bytes!("../assets/fonts/JetBrainsMono-Regular.ttf")),
        ]
    }

    pub fn app_icon_png() -> &'static [u8] {
        include_bytes!("../assets/icon.png")
    }
}

impl AssetSource for EmbeddedAssets {
    fn load(&self, path: &str) -> Result<Option<Cow<'static, [u8]>>> {
        let bytes: Option<&'static [u8]> = match path {
            "icon.png" => Some(include_bytes!("../assets/icon.png")),
            "icons/archive.svg" => Some(include_bytes!("../assets/icons/archive.svg")),
            "icons/cloud.svg" => Some(include_bytes!("../assets/icons/cloud.svg")),
            "icons/settings.svg" => Some(include_bytes!("../assets/icons/settings.svg")),
            "icons/info.svg" => Some(include_bytes!("../assets/icons/info.svg")),
            "icons/refresh.svg" => Some(include_bytes!("../assets/icons/refresh.svg")),
            "icons/upload.svg" => Some(include_bytes!("../assets/icons/upload.svg")),
            "icons/pause.svg" => Some(include_bytes!("../assets/icons/pause.svg")),
            "icons/play.svg" => Some(include_bytes!("../assets/icons/play.svg")),
            "icons/cancel.svg" => Some(include_bytes!("../assets/icons/cancel.svg")),
            "icons/retry.svg" => Some(include_bytes!("../assets/icons/retry.svg")),
            "icons/external.svg" => Some(include_bytes!("../assets/icons/external.svg")),
            "icons/folder.svg" => Some(include_bytes!("../assets/icons/folder.svg")),
            "icons/shield.svg" => Some(include_bytes!("../assets/icons/shield.svg")),
            "icons/chevron.svg" => Some(include_bytes!("../assets/icons/chevron.svg")),
            "icons/arrow-right.svg" => Some(include_bytes!("../assets/icons/arrow-right.svg")),
            "icons/files.svg" => Some(include_bytes!("../assets/icons/files.svg")),
            "icons/drive.svg" => Some(include_bytes!("../assets/icons/drive.svg")),
            "icons/check.svg" => Some(include_bytes!("../assets/icons/check.svg")),
            _ => None,
        };
        Ok(bytes.map(Cow::Borrowed))
    }

    fn list(&self, path: &str) -> Result<Vec<SharedString>> {
        let all = [
            "icon.png",
            "icons/archive.svg",
            "icons/cloud.svg",
            "icons/settings.svg",
            "icons/info.svg",
            "icons/refresh.svg",
            "icons/upload.svg",
            "icons/pause.svg",
            "icons/play.svg",
            "icons/cancel.svg",
            "icons/retry.svg",
            "icons/external.svg",
            "icons/folder.svg",
            "icons/shield.svg",
            "icons/chevron.svg",
            "icons/arrow-right.svg",
            "icons/files.svg",
            "icons/drive.svg",
            "icons/check.svg",
        ];
        Ok(all
            .iter()
            .filter(|entry| entry.starts_with(path))
            .map(|entry| SharedString::from(*entry))
            .collect())
    }
}

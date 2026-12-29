use gtk4::gdk::Display;
use gtk4::gio::{self, FileMonitorFlags};
use gtk4::prelude::*;
use gtk4::{CssProvider, STYLE_PROVIDER_PRIORITY_USER};
use libadwaita as adw;
use phonelink_core::paths::colors_json_path;
use phonelink_core::theme::{compile_css, MaterialPalette};

pub struct StyleWatcher {
    provider: CssProvider,
    _monitor: Option<gio::FileMonitor>,
}

impl StyleWatcher {
    pub fn install() -> Self {
        let provider = CssProvider::new();
        if let Some(display) = Display::default() {
            // Beat ~/.config/gtk-4.0/gtk.css (loaded at STYLE_PROVIDER_PRIORITY_USER = 800)
            gtk4::style_context_add_provider_for_display(
                &display,
                &provider,
                STYLE_PROVIDER_PRIORITY_USER + 20,
            );
        }

        apply_palette(&provider);

        let path = colors_json_path();
        let file = gio::File::for_path(&path);
        let monitor = file
            .monitor_file(FileMonitorFlags::NONE, gio::Cancellable::NONE)
            .ok();
        if let Some(ref mon) = monitor {
            let prov = provider.clone();
            mon.connect_changed(move |_, _, _, event_type| {
                if matches!(
                    event_type,
                    gio::FileMonitorEvent::Changed
                        | gio::FileMonitorEvent::ChangesDoneHint
                        | gio::FileMonitorEvent::Created
                        | gio::FileMonitorEvent::Renamed
                ) {
                    apply_palette(&prov);
                }
            });
        }

        Self {
            provider,
            _monitor: monitor,
        }
    }

    pub fn reload(&self) {
        apply_palette(&self.provider);
    }
}

fn apply_palette(provider: &CssProvider) {
    let palette = MaterialPalette::load();
    let scheme = if palette.darkmode {
        adw::ColorScheme::ForceDark
    } else {
        adw::ColorScheme::ForceLight
    };
    adw::StyleManager::default().set_color_scheme(scheme);
    let css = compile_css(&palette);
    provider.load_from_string(&css);
}

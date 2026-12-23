// SPDX-License-Identifier: GPL-3.0-or-later
//! What the Graphics tab holds: the layer's options in groups, each a list row of named values, and every text the
//! title shows for them. An option the launcher gives no value for has `Default` first (what the layer uses when
//! nothing is chosen). Adapted from earlier GPL-3.0-or-later projects (see NOTICE).

use std::cell::UnsafeCell;
use std::ffi::c_void;
use std::sync::LazyLock;

use super::{joaat_lower, text};
use crate::settings::options::{SETTINGS, Setting, When};

pub const CONTROLS_TAB: u32 = 0x1b24_3adf;
pub const DISPLAY_TAB: u32 = 0x8cb1_18f1;
/// The title maps this tab to its graphics settings page, which a console build never shows.
pub const GRAPHICS_TAB: u32 = 0x7a62_ca2d;
pub const UI_TAB: u32 = 0xe1fa_e40b;
pub const GRAPHICS_LABEL_KEY: u32 = joaat_lower("SAKE_TAB_GRAPHICS");

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Group {
    Display,
    Upscaling,
    Quality,
    PostProcessing,
    Camera,
}

impl Group {
    pub const ALL: [Self; 5] = [Self::Display, Self::Upscaling, Self::Quality, Self::PostProcessing, Self::Camera];

    pub const fn title(self) -> &'static str {
        match self {
            Self::Display => "Display",
            Self::Upscaling => "Upscaling & Frame Generation",
            Self::Quality => "Quality & Ray Tracing",
            Self::PostProcessing => "Post-Processing",
            Self::Camera => "Camera",
        }
    }

    pub fn text_key(self) -> u32 {
        joaat_lower(&format!("SAKE_GROUP_{self:?}"))
    }
}

pub struct Row {
    /// The option's key in the settings file.
    pub key: &'static str,
    pub group: Group,
    /// The name shown, where it differs from the F10 menu's.
    pub label: Option<&'static str>,
}

const fn row(key: &'static str, group: Group, label: Option<&'static str>) -> Row {
    Row { key, group, label }
}

pub const ROWS: &[Row] = &[
    row("output_size", Group::Display, Some("Resolution")),
    row("frame_rate", Group::Display, Some("Frame Rate Limit")),
    row("shadow_brightness", Group::Display, Some("Shadow Brightness")),
    row("present_filter", Group::Display, Some("Window Scaling")),
    row("render_quality", Group::Upscaling, Some("Render Quality")),
    row("upscaler", Group::Upscaling, Some("MetalFX Upscaler")),
    row("frame_generation", Group::Upscaling, Some("Frame Generation")),
    row("frame_generation_cleanup", Group::Upscaling, Some("Frame Generation Clean-Up")),
    row("texture_detail", Group::Quality, Some("Texture Detail")),
    row("ray_tracing", Group::Quality, Some("Ray-Traced Lighting")),
    row("metal_api", Group::Quality, Some("Metal Version")),
    row("draw_distance", Group::Quality, Some("Draw Distance")),
    row("crowd_density", Group::Quality, Some("Pedestrian Density")),
    row("traffic_density", Group::Quality, Some("Traffic Density")),
    row("scenery_fix", Group::Quality, Some("Scenery Pop-In Fix")),
    row("prepare_pipelines", Group::Quality, Some("Build Pipelines Before Play")),
    row("motion_blur", Group::PostProcessing, Some("Motion Blur")),
    row("depth_of_field", Group::PostProcessing, Some("Depth of Field")),
    row("heat_haze", Group::PostProcessing, Some("Heat Haze")),
    row("vignette", Group::PostProcessing, Some("Vignette")),
    row("aim_vignette", Group::PostProcessing, Some("Aim & Speed Vignette")),
    row("dark_edges", Group::PostProcessing, Some("Dark Screen Edges")),
    row("first_person", Group::Camera, Some("First-Person View")),
];

/// A value as the title shows it.
fn shown(text: &str) -> String {
    match text {
        "on" => "On".into(),
        "off" => "Off".into(),
        "4k" => "4K".into(),
        "1440p" => "1440p (2K)".into(),
        "metal3" => "Metal 3".into(),
        "metal4" => "Metal 4".into(),
        "metalfx" => "MetalFX".into(),
        _ if text.parse::<u32>().is_ok() => format!("{text} FPS"),
        _ => {
            let mut chars = text.chars();
            chars.next().map_or_else(String::new, |c| c.to_uppercase().chain(chars).collect())
        }
    }
}

/// Everything about a row fixed at start: its option, whether `Default` leads its values, their names and keys.
pub struct Info {
    pub setting: &'static Setting,
    pub with_default: bool,
    pub values: Vec<String>,
    pub label_key: u32,
    pub description_key: u32,
    pub value_keys: Vec<u32>,
    pub caption_keys: Vec<u32>,
}

fn info(row: &Row, with_default: bool) -> Info {
    let setting = SETTINGS.iter().find(|s| s.key == row.key).expect("every row is an option");
    let mut values: Vec<String> = with_default.then(|| "Default".to_owned()).into_iter().collect();
    values.extend(setting.choices.iter().map(|c| shown(c.text)));
    let key = |what: &str| joaat_lower(&format!("SAKE_SETTINGS_{}_{what}", row.key));
    Info {
        setting,
        with_default,
        label_key: key("NAME"),
        description_key: key("DESC"),
        value_keys: (0..values.len()).map(|i| key(&format!("VALUE_{i}"))).collect(),
        caption_keys: (0..values.len()).map(|i| key(&format!("CAPTION_{i}"))).collect(),
        values,
    }
}

/// Fixed when first asked (the launcher's switches are set by then).
pub static INFO: LazyLock<Vec<Info>> = LazyLock::new(|| {
    ROWS.iter()
        .map(|row| {
            let setting = SETTINGS.iter().find(|s| s.key == row.key).expect("every row is an option");
            info(row, crate::settings::launcher_choice(setting).is_none())
        })
        .collect()
});

impl Row {
    pub fn label(&self, info: &Info) -> &'static str {
        self.label.unwrap_or(info.setting.label)
    }
}

/// Index of a row's value that is option pick `pick` (`None`: default), or the launcher's value when at default.
pub fn value_of(info: &Info, pick: Option<usize>) -> Option<u32> {
    let offset = usize::from(info.with_default);
    match pick {
        Some(choice) => Some((choice + offset) as u32),
        None if info.with_default => Some(0),
        None => crate::settings::launcher_choice(info.setting).map(|c| c as u32),
    }
}

/// The settings-file text of a row's value `index`.
pub fn file_text(info: &Info, index: u32) -> Option<&'static str> {
    let index = index as usize;
    if info.with_default {
        return if index == 0 { Some("default") } else { info.setting.choices.get(index - 1).map(|c| c.text) };
    }
    info.setting.choices.get(index).map(|c| c.text)
}

pub fn restarts(info: &Info) -> bool {
    info.setting.when == When::NextLaunch
}

fn for_each_text(rows: &[Info], mut f: impl FnMut(u32, &str) -> Result<(), &'static str>) -> Result<(), &'static str> {
    f(GRAPHICS_LABEL_KEY, "Graphics")?;
    for group in Group::ALL {
        f(group.text_key(), group.title())?;
    }
    for (row, info) in ROWS.iter().zip(rows) {
        let label = row.label(info);
        // Said in the row itself: a value that changes nothing on screen looks broken otherwise.
        f(info.label_key, &if restarts(info) { format!("{label} (Next Start)") } else { label.to_owned() })?;
        let when = if restarts(info) { "Applies the next time the game starts." } else { "Applies at once." };
        f(info.description_key, &format!("{} {when}", info.setting.about))?;
        for (index, value) in info.values.iter().enumerate() {
            f(info.value_keys[index], value)?;
            f(info.caption_keys[index], &format!("{label}: {value}"))?;
        }
    }
    Ok(())
}

pub fn register_text() -> Result<(), &'static str> {
    for_each_text(&INFO, text::register)
}

/// One row's value as the title's list row keeps it: the index of the value shown.
struct Cell(UnsafeCell<u32>);

// SAFETY: only the title's UI thread reads or writes these, through the unsafe accessors below.
unsafe impl Sync for Cell {}

static CELLS: [Cell; ROWS.len()] = [const { Cell(UnsafeCell::new(0)) }; ROWS.len()];

/// The row whose cell is exactly at `ptr`.
pub fn cell_index(ptr: *const c_void) -> Option<usize> {
    let offset = (ptr as usize).checked_sub(CELLS.as_ptr() as usize)?;
    let index = offset / size_of::<Cell>();
    let cell = CELLS.get(index)?;
    std::ptr::eq(ptr, cell.0.get().cast_const().cast()).then_some(index)
}

pub fn cell_address(index: usize) -> *mut c_void {
    CELLS[index].0.get().cast()
}

/// # Safety
/// Serialized with the title's UI thread.
pub unsafe fn cell(index: usize) -> u32 {
    unsafe { CELLS[index].0.get().read() }
}

/// Puts `value` in row `index`'s cell, wrapped into its values (the title steps past either end).
///
/// # Safety
/// Serialized with the title's UI thread.
pub unsafe fn set_cell(index: usize, value: u32) {
    let count = INFO[index].values.len() as i64;
    unsafe { CELLS[index].0.get().write(i64::from(value as i32).rem_euclid(count) as u32) };
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::HashSet;

    #[test]
    fn every_row_is_an_option_once_and_every_text_key_is_its_own() {
        let keys: HashSet<_> = ROWS.iter().map(|r| r.key).collect();
        assert_eq!(keys.len(), ROWS.len());
        let infos: Vec<Info> = ROWS.iter().map(|r| info(r, false)).collect();
        let mut seen = HashSet::new();
        for_each_text(&infos, |key, text| {
            assert!(seen.insert(key), "{text} ({key:#x}) collides");
            assert!(!text.is_empty() && !text.contains('\0'));
            Ok(())
        })
        .unwrap();
        for group in Group::ALL {
            assert!(ROWS.iter().any(|r| r.group == group), "{group:?} is empty");
        }
    }

    #[test]
    fn values_read_like_a_pc_menu_and_map_back_to_the_file() {
        let row = ROWS.iter().find(|r| r.key == "metal_api").unwrap();
        let plain = info(row, false);
        assert_eq!(plain.values, ["Metal 3", "Metal 4"]);
        assert_eq!(file_text(&plain, 1), Some("metal4"));
        assert_eq!(value_of(&plain, Some(1)), Some(1));
        let open = info(row, true);
        assert_eq!(open.values, ["Default", "Metal 3", "Metal 4"]);
        assert_eq!(file_text(&open, 0), Some("default"));
        assert_eq!(file_text(&open, 2), Some("metal4"));
        assert_eq!(file_text(&open, 3), None);
        assert_eq!(value_of(&open, None), Some(0));
        assert_eq!(value_of(&open, Some(0)), Some(1));
        let rate = info(ROWS.iter().find(|r| r.key == "frame_rate").unwrap(), false);
        assert_eq!(rate.values[2], "30 FPS");
        assert_eq!(shown("4k"), "4K");
        assert_eq!(shown("balanced"), "Balanced");
    }

    #[test]
    fn only_exact_cell_addresses_are_ours() {
        assert_eq!(cell_index(std::ptr::null()), None);
        for index in 0..ROWS.len() {
            let ptr = cell_address(index).cast_const();
            assert_eq!(cell_index(ptr), Some(index));
            assert_eq!(cell_index(ptr.wrapping_byte_add(1)), None);
        }
    }
}

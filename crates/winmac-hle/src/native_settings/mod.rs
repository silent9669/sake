// SPDX-License-Identifier: GPL-3.0-or-later
//! A **Graphics** tab in the title's own Settings screen (Pause → Settings), after Display, on the supported build
//! (RVAs from preferred base `0x140000000`). Its rows are the layer's own options ([`crate::settings::options`]):
//! a change goes through [`crate::settings::set`], as the F10 menu's would, so both and the settings file agree.
//! Adapted from earlier GPL-3.0-or-later projects (see NOTICE).
//!
//! Four pieces, each installed only when every byte it replaces is the one expected:
//!
//! - [`text`]: the title's text lookup and text-object finder answer the keys registered here (tab, group, row,
//!   value and description names); every other key goes to the title.
//! - [`tabs`]: the tab builder adds Graphics after Display.
//! - [`rows`]: the row builder fills the Graphics tab with rows cloned from a stock row of the title's, each
//!   pointing at a cell of ours; the title's apply call for one of our cells commits the option instead.
//! - [`catalog`]: which options, in which groups, with what text.
//!
//! `WINMAC_NATIVE_SETTINGS=0` leaves the title's Settings screen alone.

#![cfg_attr(not(windows), allow(dead_code))]

pub mod catalog;
pub mod text;
mod tabs;
#[cfg(windows)]
mod rows;

/// The title's lower-case Jenkins one-at-a-time hash, which names its text keys and tabs.
pub const fn joaat_lower(text: &str) -> u32 {
    let bytes = text.as_bytes();
    let mut hash = 0u32;
    let mut index = 0;
    while index < bytes.len() {
        hash = hash.wrapping_add(bytes[index].to_ascii_lowercase() as u32);
        hash = hash.wrapping_add(hash << 10);
        hash ^= hash >> 6;
        index += 1;
    }
    hash = hash.wrapping_add(hash << 3);
    hash ^= hash >> 11;
    hash.wrapping_add(hash << 15)
}

fn wanted(value: Option<&str>) -> bool {
    !matches!(value.map(|v| v.trim().to_ascii_lowercase()).as_deref(), Some("0" | "off" | "false" | "no"))
}

/// Puts the Graphics tab in place, before the title runs.
///
/// # Safety
/// `base` is the mapped title and no title thread runs yet.
#[cfg(windows)]
pub unsafe fn install(base: usize) {
    if !wanted(std::env::var("WINMAC_NATIVE_SETTINGS").ok().as_deref()) {
        tracing::info!("native settings: the title's Settings screen left alone (WINMAC_NATIVE_SETTINGS=0)");
        return;
    }
    // SAFETY: the caller's promise; each hook checks its bytes first.
    if let Err(why) = unsafe { text::install(base) } {
        tracing::warn!(why, "native settings: the title's text is not the one expected, Graphics tab left out");
        return;
    }
    if let Err(why) = catalog::register_text() {
        tracing::warn!(why, "native settings: text not registered, Graphics tab left out");
        return;
    }
    // Rows first: a Graphics tab without them would show the title's own (empty) graphics page.
    // SAFETY: as above.
    if !unsafe { rows::install(base) } {
        return;
    }
    // SAFETY: as above.
    let tab = unsafe { tabs::install(base) };
    tracing::info!(tab, "native settings: Graphics tab in the title's Settings screen");
}

/// One detour of the title's function at `rva`, whose first bytes are `prologue`.
///
/// # Safety
/// As [`winmac_loader::detour`]; `hook` has the function's signature.
#[cfg(windows)]
unsafe fn hook(base: usize, rva: usize, prologue: &[u8], hook: usize, original: &std::sync::atomic::AtomicUsize) -> bool {
    // SAFETY: the caller's promise; `detour` compares the bytes before writing.
    match unsafe { winmac_loader::detour(base + rva, prologue, &[], hook, original) } {
        Ok(()) => true,
        Err(error) => {
            tracing::warn!(rva = format_args!("{rva:#x}"), %error, "native settings: hook left out");
            false
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_hash_is_the_titles() {
        // `joaat("exit_game")`, the pause menu's event (crate::modules::exit_game).
        assert_eq!(joaat_lower("EXIT_GAME"), 0xF352_993A);
        assert_eq!(joaat_lower("graphics"), joaat_lower("Graphics"));
    }

    #[test]
    fn on_unless_switched_off() {
        for on in [None, Some(""), Some("1"), Some("on"), Some("yes")] {
            assert!(wanted(on), "{on:?}");
        }
        for off in [Some("0"), Some(" off "), Some("FALSE"), Some("no")] {
            assert!(!wanted(off), "{off:?}");
        }
    }
}

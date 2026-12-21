// SPDX-License-Identifier: GPL-3.0-or-later
//! The Settings screen's tabs: the title adds each with `AddTab(provider, &tab_hash, label, style, …)`
//! (`0x1423a5790`). After it adds Display, Graphics goes in with the same call. Adapted from earlier
//! GPL-3.0-or-later projects (see NOTICE).

use std::cell::Cell;

use super::catalog::{DISPLAY_TAB, GRAPHICS_LABEL_KEY, GRAPHICS_TAB};
use super::joaat_lower;

/// Eight register pushes but two, then `sub rsp,40h`.
#[cfg_attr(not(windows), allow(dead_code))]
pub const ADD_TAB: usize = 0x023a_5790;
#[cfg_attr(not(windows), allow(dead_code))]
pub const ADD_TAB_PROLOGUE: [u8; 14] = [0x41, 0x57, 0x41, 0x56, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xec, 0x40];

const GRAPHICS_ID: u32 = joaat_lower("graphics");
/// The style the title's own tabs use.
const TAB_STYLE: u32 = 0xe4df_46d5;

thread_local! {
    static ADDING: Cell<bool> = const { Cell::new(false) };
}

/// After `tab`, calls `append` for Graphics if `tab` is Display (never again from inside that call).
fn after(tab: u32, mut append: impl FnMut(u32, u32, u32, u32)) {
    if tab != DISPLAY_TAB || ADDING.with(|adding| adding.replace(true)) {
        return;
    }
    append(GRAPHICS_TAB, GRAPHICS_ID, GRAPHICS_LABEL_KEY, TAB_STYLE);
    ADDING.with(|adding| adding.set(false));
}

#[cfg(windows)]
mod hook {
    use std::ffi::c_void;
    use std::sync::atomic::{AtomicUsize, Ordering};

    type AddTab = unsafe extern "system" fn(*mut c_void, *const u32, u32, u32, u32);
    static ORIGINAL: AtomicUsize = AtomicUsize::new(0);

    unsafe extern "system" fn add_tab(provider: *mut c_void, tab: *const u32, a: u32, b: u32, c: u32) {
        // SAFETY: the detour publishes the original with this five-argument ABI before the first call.
        let original = unsafe { std::mem::transmute::<usize, AddTab>(ORIGINAL.load(Ordering::Acquire)) };
        // SAFETY: the title's own call.
        unsafe { original(provider, tab, a, b, c) };
        if tab.is_null() {
            return;
        }
        // SAFETY: the builder holds the hash in its frame for the call; the constructor copies it.
        super::after(unsafe { tab.read_unaligned() }, |id, a, b, c| unsafe { original(provider, &id, a, b, c) });
    }

    /// # Safety
    /// As [`super::super::install`].
    pub unsafe fn install(base: usize) -> bool {
        // SAFETY: the caller's promise; the bytes are checked.
        unsafe { super::super::hook(base, super::ADD_TAB, &super::ADD_TAB_PROLOGUE, add_tab as *const () as usize, &ORIGINAL) }
    }
}

#[cfg(windows)]
pub use hook::install;

#[cfg(test)]
mod tests {
    use super::super::catalog::{CONTROLS_TAB, UI_TAB};
    use super::*;

    #[test]
    fn graphics_follows_display_only() {
        let mut tabs = Vec::new();
        for id in [CONTROLS_TAB, DISPLAY_TAB, UI_TAB, DISPLAY_TAB] {
            tabs.push(id);
            after(id, |id, _, _, _| {
                tabs.push(id);
                after(DISPLAY_TAB, |_, _, _, _| panic!("Graphics added from inside its own addition"));
            });
        }
        assert_eq!(tabs, [CONTROLS_TAB, DISPLAY_TAB, GRAPHICS_TAB, UI_TAB, DISPLAY_TAB, GRAPHICS_TAB]);
    }
}

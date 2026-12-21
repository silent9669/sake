// SPDX-License-Identifier: GPL-3.0-or-later
//! The title's text, answering the keys registered here first. Two of the title's functions look text up: a plain
//! lookup (`0x14375d280`, key and policy → C string) and the finder of text objects that menu rows and tab labels
//! hold (`0x1437580d0`). A registered string lives as long as the process, so the title may keep its pointer.
//! Adapted from earlier GPL-3.0-or-later projects (see NOTICE).

use std::collections::HashMap;
use std::collections::hash_map::Entry;
use std::ffi::{CStr, CString, c_char};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{LazyLock, RwLock};

/// The plain lookup: `push rsi; push rdi; push rbx; sub rsp,40h`.
pub const LOOKUP: usize = 0x0375_d280;
pub const LOOKUP_PROLOGUE: [u8; 7] = [0x56, 0x57, 0x53, 0x48, 0x83, 0xec, 0x40];
/// The text-object finder: eight pushes and `sub rsp,78h`, ending before its first RIP-relative instruction.
pub const ENTRY: usize = 0x0375_80d0;
pub const ENTRY_PROLOGUE: [u8; 16] = [
    0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xec, 0x78,
];
/// Releases the text handle the finder was given, when ours answers instead.
pub const HANDLE_RELEASE: usize = 0x009b_31b0;

type LookupText = unsafe extern "system" fn(*mut u8, u32, u32) -> *const c_char;
#[cfg(windows)]
type FindEntry = unsafe extern "system" fn(*mut u64, u32, u8, *mut u64) -> *mut TextEntry;
#[cfg(windows)]
type ReleaseHandle = unsafe extern "system" fn(*mut u64);

static ORIGINAL: AtomicUsize = AtomicUsize::new(0);
#[cfg(windows)]
static ORIGINAL_ENTRY: AtomicUsize = AtomicUsize::new(0);
#[cfg(windows)]
static RELEASE: AtomicUsize = AtomicUsize::new(0);

#[repr(C)]
struct EntryVtable {
    release: unsafe extern "system" fn(*mut TextEntry, u32) -> *mut TextEntry,
    text: unsafe extern "system" fn(*const TextEntry, u8, *mut u8) -> u8,
    flags: [unsafe extern "system" fn(*const TextEntry) -> u32; 4],
}

/// The title's string-table entry interface, answering with one of our strings.
#[repr(C)]
pub struct TextEntry {
    vtable: &'static EntryVtable,
    text: &'static CStr,
}

unsafe extern "system" fn entry_release(this: *mut TextEntry, _: u32) -> *mut TextEntry {
    this
}

/// Writes the string where the title's record keeps it (`+0x18`).
unsafe extern "system" fn entry_text(this: *const TextEntry, _: u8, out: *mut u8) -> u8 {
    // SAFETY: the title hands a record of at least 0x20 bytes; `this` is one of ours.
    unsafe { out.add(0x18).cast::<*const c_char>().write_unaligned((*this).text.as_ptr()) };
    1
}

unsafe extern "system" fn entry_none(_: *const TextEntry) -> u32 {
    0
}

static ENTRY_VTABLE: EntryVtable =
    EntryVtable { release: entry_release, text: entry_text, flags: [entry_none; 4] };

/// One immutable entry per string, valid on any thread for the process's life.
static ENTRIES: LazyLock<RwLock<HashMap<usize, &'static TextEntry>>> = LazyLock::new(Default::default);
static TEXT: LazyLock<RwLock<HashMap<u32, &'static CStr>>> = LazyLock::new(Default::default);

fn entry_for(text: &'static CStr) -> *mut TextEntry {
    let key = text.as_ptr() as usize;
    if let Some(entry) = ENTRIES.read().unwrap_or_else(|e| e.into_inner()).get(&key) {
        return std::ptr::from_ref(*entry).cast_mut();
    }
    let mut entries = ENTRIES.write().unwrap_or_else(|e| e.into_inner());
    let entry = entries.entry(key).or_insert_with(|| Box::leak(Box::new(TextEntry { vtable: &ENTRY_VTABLE, text })));
    std::ptr::from_ref(*entry).cast_mut()
}

/// Registers `text` under `key`. The same text again is fine; other text under a taken key is refused.
pub fn register(key: u32, text: &str) -> Result<(), &'static str> {
    let mut registry = TEXT.write().unwrap_or_else(|e| e.into_inner());
    match registry.entry(key) {
        Entry::Vacant(slot) => {
            let owned = CString::new(text).map_err(|_| "text holds a NUL")?;
            slot.insert(Box::leak(owned.into_boxed_c_str()));
            Ok(())
        }
        Entry::Occupied(slot) if slot.get().to_bytes() == text.as_bytes() => Ok(()),
        Entry::Occupied(_) => Err("text key already registered with other text"),
    }
}

fn resolved(key: u32) -> Option<&'static CStr> {
    TEXT.read().unwrap_or_else(|e| e.into_inner()).get(&key).copied()
}

unsafe extern "system" fn lookup_text(cache: *mut u8, key: u32, policy: u32) -> *const c_char {
    if let Some(text) = resolved(key) {
        return text.as_ptr();
    }
    // SAFETY: the detour publishes the original with this ABI before the first call.
    let original = unsafe { std::mem::transmute::<usize, LookupText>(ORIGINAL.load(Ordering::Acquire)) };
    unsafe { original(cache, key, policy) }
}

#[cfg(windows)]
unsafe extern "system" fn find_entry(handle: *mut u64, key: u32, raw: u8, holder: *mut u64) -> *mut TextEntry {
    if let Some(text) = resolved(key) {
        if !holder.is_null() {
            // SAFETY: the title's release for the handle it passed; set before the hook went in.
            unsafe { std::mem::transmute::<usize, ReleaseHandle>(RELEASE.load(Ordering::Acquire))(holder) };
        }
        return entry_for(text);
    }
    // SAFETY: as in `lookup_text`.
    unsafe { std::mem::transmute::<usize, FindEntry>(ORIGINAL_ENTRY.load(Ordering::Acquire))(handle, key, raw, holder) }
}

/// Hooks both text paths; the tab and its rows need both.
///
/// # Safety
/// `base` is the mapped title and no title thread runs yet.
#[cfg(windows)]
pub unsafe fn install(base: usize) -> Result<(), &'static str> {
    // SAFETY: the caller's promise; `detour` checks the bytes it replaces.
    unsafe {
        if !super::hook(base, LOOKUP, &LOOKUP_PROLOGUE, lookup_text as *const () as usize, &ORIGINAL) {
            return Err("text lookup differs");
        }
        RELEASE.store(base + HANDLE_RELEASE, Ordering::Release);
        if !super::hook(base, ENTRY, &ENTRY_PROLOGUE, find_entry as *const () as usize, &ORIGINAL_ENTRY) {
            return Err("text object finder differs");
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    unsafe extern "system" fn stock(_: *mut u8, key: u32, policy: u32) -> *const c_char {
        if (key, policy) == (4, 8) { c"stock".as_ptr() } else { std::ptr::null() }
    }

    #[test]
    fn registered_keys_answer_and_others_go_to_the_title() {
        let key = 0x5a4e_0001;
        assert_eq!(register(key, "Sake"), Ok(()));
        assert_eq!(register(key, "Sake"), Ok(()));
        assert!(register(key, "other").is_err());
        ORIGINAL.store(stock as *const () as usize, Ordering::Release);
        assert_eq!(unsafe { CStr::from_ptr(lookup_text(std::ptr::null_mut(), key, 0)) }, c"Sake");
        assert_eq!(unsafe { lookup_text(std::ptr::null_mut(), 4, 8) }, c"stock".as_ptr());
        assert!(unsafe { lookup_text(std::ptr::null_mut(), 4, 9) }.is_null());
    }

    #[test]
    fn a_text_object_puts_the_string_where_the_title_reads_it() {
        let text: &'static CStr = c"Graphics";
        let entry = entry_for(text);
        assert_eq!(entry, entry_for(text));
        let mut record = [0u8; 0x20];
        unsafe {
            assert_eq!(((*entry).vtable.release)(entry, 1), entry);
            assert_eq!(((*entry).vtable.text)(entry, 0, record.as_mut_ptr()), 1);
        }
        assert_eq!(usize::from_le_bytes(record[0x18..].try_into().unwrap()), text.as_ptr() as usize);
    }
}

// SPDX-License-Identifier: GPL-3.0-or-later
//! The Graphics tab's rows. The title builds a tab's rows with `BuildRows(rows, &tab)` (`0x14239d470`): for
//! Graphics the title's own rows are cleared and ours added, each a list row cloned from one of the title's
//! (its member, sub and data words give the factory what a row needs), with copies of the list row class's
//! vtables whose init, condition and publish slots are ours. A row's data points at one of our cells
//! ([`catalog::cell_address`]); when the title applies a change to data that is one of our cells
//! (`ApplyChange`, `0x1423a7a20`) the option is set instead, as the F10 menu would. Adapted from earlier
//! GPL-3.0-or-later projects (see NOTICE).

use std::ffi::c_void;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

use super::catalog::{self, GRAPHICS_TAB, Group, INFO, ROWS};

pub const BUILD_ROWS: usize = 0x0239_d470;
pub const BUILD_ROWS_PROLOGUE: [u8; 12] = [0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53];
pub const APPLY_CHANGE: usize = 0x023a_7a20;
pub const APPLY_CHANGE_PROLOGUE: [u8; 19] = [
    0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x81, 0xec, 0x38, 0x07, 0, 0,
];
/// The info panel's description for a focused row's data (`lea rax,[rdx+248h]`).
pub const FOCUSED_DESCRIPTION: usize = 0x0224_70e0;
pub const FOCUSED_DESCRIPTION_PROLOGUE: [u8; 7] = [0x48, 0x8d, 0x82, 0x48, 0x02, 0, 0];
pub const POST_CHANGE: usize = 0x023a_3420;
const ROW_FACTORY: usize = 0x023a_1050;
const GROUP_FOR: usize = 0x0239_e120;
const GROW_ITEMS: usize = 0x022b_e480;
const GROUP_VISIBLE: usize = 0x0239_c710;
const PUBLISH_TOTAL: usize = 0x0230_f020;
const PUBLISH_SETTING_COUNT: usize = 0x05a0_eca0;
const PUBLISH_U8: usize = 0x0239_eee0;
const PUBLISH_U32: usize = 0x023a_38e0;
const REFRESH_ROWS: usize = 0x023a_cc70;
const ROW_POOL: usize = 0x0752_77b8;

/// The list row class: its primary and commit vtables, the commit entry slot 1 holds and the row template.
const CHOICE_PRIMARY: usize = 0x061c_60a0;
const CHOICE_COMMIT: usize = 0x061c_60f0;
const CHOICE_COMMIT_SLOTS: usize = 5;
const CHOICE_COMMIT_ENTRY: usize = 0x023a_50a0;
const CHOICE_TEMPLATE: u32 = 0xcfc5_4ad4;
const ROW_DESTRUCTOR: usize = 0x0239_f170;
/// The interface that names a focused list row, and the entry its slot 1 holds.
const NAME_VTABLE: usize = 0x061c_5df0;
const NAME_ENTRY: usize = 0x0239_eca0;
/// Stock rows of these classes have the words a cloned row needs.
const DONOR_VTABLES: [usize; 4] = [0x061c_ae80, 0x061c_ad60, 0x061c_ae20, 0x061c_60a0];

/// In the Settings provider's rows block: the groups, the count published and the tab built.
const GROUP_LIST: usize = 0x218;
const SETTING_COUNT_FIELD: usize = 0x228;
const BUILT_TAB: usize = 0x22c;
const GROUP_BYTES: usize = 0x20;
const GROUP_SUB_BASE: u32 = 0xf000_0000;
const INFO_REFRESH: usize = 0x1b8c;
const POOL_EXHAUSTED: u32 = 0x1fffe;
const MIN_ROW_BYTES: u32 = 0x80;

// A row's fields.
const ORDER: usize = 0x18;
const NAME: usize = 0x1c;
const DESC: usize = 0x20;
const TEMPLATE: usize = 0x34;
const STATE: usize = 0x38;
const ENABLED: usize = 0x39;
const LOCKED_BADGE: usize = 0x3a;
const MEMBER: usize = 0x40;
const DATA: usize = 0x50;
const EXTRA: usize = 0x58;
const COMMIT: usize = 0x60;
const FIELDS: usize = 0x68;
const FIELDS_END: usize = 0x80;
const NAME_INTERFACE: usize = 8;

// The UI leaves a published field binds to.
const LEAF_LOCKED: u32 = 0x654f_7df1;
const LEAF_ENABLED: u32 = 0x769b_5cd3;
const LEAF_VALUE: u32 = 0xf4e5_3011;
const LEAF_NAME: u32 = 0xacec_22be;
const LEAF_DISPLAY: u32 = 0x8add_e3cc;

const ENABLED_STATE: u8 = 0;
const HIDDEN_STATE: u8 = 2;
/// The title asks for the same tab again and again while it settles; one build in this long is enough.
const SAME_BUILD: Duration = Duration::from_millis(900);

#[derive(Clone, Copy)]
struct Natives {
    factory: unsafe extern "system" fn(*const Donor) -> *mut u8,
    group_for: unsafe extern "system" fn(*mut u8, *const [u32; 2]) -> *mut u8,
    grow_items: unsafe extern "system" fn(*mut u8, u32),
    group_visible: unsafe extern "system" fn(*mut u8) -> i32,
    publish_total: unsafe extern "system" fn(*mut u8, u32),
    publish_setting_count: unsafe extern "system" fn(*mut u8, u32, u32),
    publish_u8: unsafe extern "system" fn(*mut u8, u8, *mut c_void, u32),
    publish_u32: unsafe extern "system" fn(*mut u8, u32, *mut c_void, u32),
    post_change: unsafe extern "system" fn(*const c_void),
    refresh: unsafe extern "system" fn(*mut u8),
    pool: *const *const u64,
    donors: [usize; DONOR_VTABLES.len()],
    primary: &'static [usize; PRIMARY_SLOTS],
    commit: &'static [usize; CHOICE_COMMIT_SLOTS],
    name: &'static [usize; 5],
}

// SAFETY: plain addresses in the mapped title and in our statics.
unsafe impl Send for Natives {}
unsafe impl Sync for Natives {}

const PRIMARY_SLOTS: usize = 10;

#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Donor {
    member: usize,
    sub: usize,
    data: usize,
}

static NATIVES: OnceLock<Natives> = OnceLock::new();
static ORIGINAL_BUILD: AtomicUsize = AtomicUsize::new(0);
static ORIGINAL_APPLY: AtomicUsize = AtomicUsize::new(0);
static ORIGINAL_DESCRIPTION: AtomicUsize = AtomicUsize::new(0);
static LAST_BUILD: Mutex<Option<(usize, u32, Instant)>> = Mutex::new(None);

unsafe fn read<T: Copy>(base: *const u8, offset: usize) -> T {
    unsafe { base.add(offset).cast::<T>().read_unaligned() }
}

unsafe fn write<T>(base: *mut u8, offset: usize, value: T) {
    unsafe { base.add(offset).cast::<T>().write_unaligned(value) }
}

unsafe fn pool_ready(pool: *const *const u64) -> bool {
    let pool = unsafe { pool.read() };
    if pool.is_null() {
        return false;
    }
    unsafe {
        let base = pool.read();
        let stride = pool.add(1).read() as u32;
        let head = pool.add(4).read() as u32;
        base != 0 && stride >= MIN_ROW_BYTES && head != POOL_EXHAUSTED
    }
}

unsafe fn groups(rows: *mut u8) -> impl Iterator<Item = *mut u8> {
    let (count, items): (u32, usize) = unsafe { (read(rows, GROUP_LIST + 4), read(rows, GROUP_LIST + 8)) };
    let count = if items == 0 { 0 } else { count as usize };
    (0..count).map(move |index| (items + index * GROUP_BYTES) as *mut u8)
}

unsafe fn group_rows(group: *mut u8) -> impl Iterator<Item = *mut u8> {
    let (count, items): (u32, usize) = unsafe { (read(group, 4), read(group, 8)) };
    let count = if items == 0 { 0 } else { count as usize };
    (0..count).map(move |index| unsafe { read::<*mut u8>(items as *const u8, index * 8) })
}

/// A stock row to clone from: one of the plain classes with data and a member.
unsafe fn harvest(rows: *mut u8, donors: &[usize]) -> Option<Donor> {
    unsafe {
        groups(rows).flat_map(|group| group_rows(group)).filter(|row| !row.is_null()).find_map(|row| {
            let vtable: usize = read(row, 0);
            let donor = Donor { member: read(row, MEMBER), sub: read(row, MEMBER + 8), data: read(row, DATA) };
            (donors.contains(&vtable) && donor.data != 0 && (donor.member != 0 || donor.sub != 0)).then_some(donor)
        })
    }
}

/// Items (each shown group counts its header and footer) and settings shown.
unsafe fn totals(rows: *mut u8) -> (u32, u32) {
    let (mut items, mut settings) = (0, 0);
    for group in unsafe { groups(rows) } {
        let shown = unsafe { group_rows(group) }
            .filter(|row| !row.is_null() && unsafe { read::<u8>(*row, STATE) } != HIDDEN_STATE)
            .count() as u32;
        if shown != 0 {
            items += 2 + shown;
            settings += shown;
        }
    }
    (items, settings)
}

fn published_total(items: u32) -> u32 {
    items.wrapping_sub(1).wrapping_add(u32::from(items < 2))
}

fn row_of(row: *const u8) -> Option<usize> {
    catalog::cell_index(unsafe { read::<*const c_void>(row, DATA) })
}

/// The cell's value as the row shows it: its value text, the index and the caption naming both.
unsafe fn fields(index: usize) -> [(usize, u32, Published); 5] {
    let info = &INFO[index];
    let value = unsafe { catalog::cell(index) } as usize;
    [
        (LOCKED_BADGE, LEAF_LOCKED, Published::U8(0)),
        (ENABLED, LEAF_ENABLED, Published::U8(1)),
        (FIELDS, LEAF_DISPLAY, Published::U32(info.value_keys[value])),
        (FIELDS + 4, LEAF_VALUE, Published::U32(value as u32)),
        (NAME, LEAF_NAME, Published::U32(info.caption_keys[value])),
    ]
}

#[derive(Clone, Copy)]
enum Published {
    U8(u8),
    U32(u32),
}

unsafe fn write_layout(row: *mut u8, index: usize) {
    unsafe {
        write(row, DESC, INFO[index].description_key);
        write(row, STATE, ENABLED_STATE);
        write(row, FIELDS + 8, 0u32);
        write(row, FIELDS + 0xc, (INFO[index].values.len() as u32).saturating_sub(1));
        write(row, FIELDS + 0x10, 1u32);
    }
}

unsafe extern "system" fn row_init(row: *mut u8) {
    if let Some(index) = row_of(row) {
        unsafe {
            write_layout(row, index);
            for (offset, _, value) in fields(index) {
                match value {
                    Published::U8(v) => write(row, offset, v),
                    Published::U32(v) => write(row, offset, v),
                }
            }
        }
    }
}

unsafe extern "system" fn row_condition(row: *mut u8) -> u8 {
    match row_of(row) {
        Some(_) => {
            unsafe { write(row, STATE, ENABLED_STATE) };
            1
        }
        None => 0,
    }
}

unsafe extern "system" fn row_publish(row: *mut u8, context: *mut c_void) {
    let (Some(natives), Some(index)) = (NATIVES.get(), row_of(row)) else {
        return;
    };
    unsafe {
        write_layout(row, index);
        for (offset, leaf, value) in fields(index) {
            match value {
                Published::U8(v) => (natives.publish_u8)(row.add(offset), v, context, leaf),
                Published::U32(v) => (natives.publish_u32)(row.add(offset), v, context, leaf),
            }
        }
    }
}

/// The row's commit interface: the edited index goes into our cell, then the title's change path runs, which
/// reaches [`apply_change`].
unsafe extern "system" fn row_commit(commit: *mut u8) {
    let row = unsafe { commit.sub(COMMIT) };
    let (Some(natives), Some(index)) = (NATIVES.get(), row_of(row)) else {
        return;
    };
    unsafe {
        catalog::set_cell(index, read(row, FIELDS + 4));
        (natives.post_change)(catalog::cell_address(index));
    }
}

/// The focused list row's plain name.
unsafe extern "system" fn row_name(interface: *const u8, out: *mut u32) -> *mut u32 {
    let row = unsafe { interface.sub(NAME_INTERFACE) };
    let key = row_of(row).map_or_else(|| unsafe { read(row, NAME) }, |index| INFO[index].label_key);
    unsafe { out.write(key) };
    out
}

unsafe fn build_row(natives: &Natives, donor: &Donor, index: usize, order: u32) -> Option<*mut u8> {
    if !unsafe { pool_ready(natives.pool) } {
        tracing::warn!("native settings: the title's row pool is full, rows left out");
        return None;
    }
    let row = unsafe { (natives.factory)(donor) };
    if row.is_null() {
        return None;
    }
    unsafe {
        write(row, 0, natives.primary.as_ptr());
        write(row, NAME_INTERFACE, natives.name.as_ptr());
        write(row, COMMIT, natives.commit.as_ptr());
        write(row, ORDER, order);
        write(row, NAME, INFO[index].label_key);
        write(row, DESC, INFO[index].description_key);
        for offset in (0x24..TEMPLATE).step_by(4) {
            write(row, offset, 0u32);
        }
        write(row, TEMPLATE, CHOICE_TEMPLATE);
        write(row, STATE, ENABLED_STATE);
        write(row, ENABLED, 1u8);
        write(row, LOCKED_BADGE, 0u8);
        write(row, DATA, catalog::cell_address(index));
        write(row, EXTRA, 0u32);
        write(row, EXTRA + 4, 0u32);
        for offset in (FIELDS..FIELDS_END).step_by(4) {
            write(row, offset, 0u32);
        }
        row_init(row);
        row_condition(row);
    }
    Some(row)
}

unsafe fn free_row(row: *mut u8) {
    unsafe {
        let vtable: *const usize = read(row, 0);
        std::mem::transmute::<usize, unsafe extern "system" fn(*mut u8, u32)>(vtable.read())(row, 1);
    }
}

unsafe fn push(natives: &Natives, group: *mut u8, row: *mut u8) -> bool {
    unsafe {
        let count: u32 = read(group, 4);
        if count == read::<u32>(group, 0) {
            (natives.grow_items)(group, count + if count > 1 { count >> 1 } else { 1 });
        }
        let items: *mut *mut u8 = read(group, 8);
        if items.is_null() || read::<u32>(group, 0) <= count {
            free_row(row);
            return false;
        }
        items.add(count as usize).write(row);
        write(group, 4, count + 1);
    }
    true
}

/// Our rows, group by group, each showing its option's value now.
unsafe fn append(natives: &Natives, rows: *mut u8, donor: &Donor) -> u32 {
    let mut added = 0;
    for (number, group) in Group::ALL.into_iter().enumerate() {
        let key = [group.text_key(), GROUP_SUB_BASE + number as u32];
        let slot = unsafe { (natives.group_for)(rows, &key) };
        if slot.is_null() {
            continue;
        }
        let members = ROWS.iter().enumerate().filter(|(_, row)| row.group == group);
        for (order, (index, row)) in members.enumerate() {
            let pick = crate::settings::chosen(row.key);
            let Some(value) = pick.and_then(|pick| catalog::value_of(&INFO[index], pick)) else {
                tracing::debug!(key = row.key, "native settings: no value known, row left out");
                continue;
            };
            unsafe { catalog::set_cell(index, value) };
            let Some(built) = (unsafe { build_row(natives, donor, index, order as u32) }) else {
                break;
            };
            added += u32::from(unsafe { push(natives, slot, built) });
        }
        unsafe { (natives.group_visible)(slot) };
    }
    let (items, settings) = unsafe { totals(rows) };
    unsafe {
        (natives.publish_total)(rows, published_total(items));
        (natives.publish_setting_count)(rows.add(SETTING_COUNT_FIELD), settings, 0);
    }
    added
}

/// Whether this is the same build of the same tab moments after the last, already done.
fn repeated(rows: usize, tab: u32, built: u32, groups: u32, now: Instant) -> bool {
    let mut last = LAST_BUILD.lock().unwrap_or_else(|e| e.into_inner());
    if let Some((at, id, when)) = *last
        && at == rows
        && id == tab
        && built == tab
        && groups > 0
        && now.saturating_duration_since(when) < SAME_BUILD
    {
        return true;
    }
    *last = Some((rows, tab, now));
    false
}

fn forget_last_build() {
    *LAST_BUILD.lock().unwrap_or_else(|e| e.into_inner()) = None;
}

unsafe extern "system" fn build_rows(rows: *mut u8, tab: *mut i32) {
    // SAFETY: the detour publishes the original with this ABI before the first call.
    let original = unsafe {
        std::mem::transmute::<usize, unsafe extern "system" fn(*mut u8, *mut i32)>(ORIGINAL_BUILD.load(Ordering::Acquire))
    };
    let Some(natives) = NATIVES.get() else {
        return unsafe { original(rows, tab) };
    };
    if tab.is_null() || unsafe { tab.read() } as u32 != GRAPHICS_TAB {
        if tab.is_null() || unsafe { tab.read() } == 0 {
            forget_last_build();
        }
        return unsafe { original(rows, tab) };
    }
    let (built, group_count) = unsafe { (read::<u32>(rows, BUILT_TAB), read::<u32>(rows, GROUP_LIST + 4)) };
    if repeated(rows as usize, GRAPHICS_TAB, built, group_count, Instant::now()) {
        return;
    }
    // The title's own graphics page, built to find a row to clone (a row kept from an earlier screen could
    // point at freed memory), then cleared.
    unsafe { original(rows, tab) };
    let Some(donor) = (unsafe { harvest(rows, &natives.donors) }) else {
        tracing::warn!("native settings: no stock row to build from, Graphics left as the title has it");
        return;
    };
    if !unsafe { pool_ready(natives.pool) } {
        tracing::warn!("native settings: the title's row pool is full, Graphics left as the title has it");
        return;
    }
    let mut cleared = 0;
    unsafe {
        original(rows, &mut cleared);
        write(rows, BUILT_TAB, GRAPHICS_TAB);
    }
    let added = unsafe { append(natives, rows, &donor) };
    tracing::info!(added, "native settings: Graphics rows built");
}

unsafe extern "system" fn apply_change(provider: *mut u8, data: *const c_void) {
    if let (Some(natives), Some(index)) = (NATIVES.get(), catalog::cell_index(data)) {
        forget_last_build();
        let info = &INFO[index];
        let value = unsafe { catalog::cell(index) };
        let key = ROWS[index].key;
        match catalog::file_text(info, value) {
            Some(text) if crate::settings::set(key, text) => {
                tracing::info!(key, value = text, "native settings: changed from the title's Settings screen");
            }
            _ => {
                tracing::warn!(key, value, "native settings: change refused, row restored");
                if let Some(back) = crate::settings::chosen(key).and_then(|pick| catalog::value_of(info, pick)) {
                    unsafe { catalog::set_cell(index, back) };
                }
            }
        }
        unsafe {
            (natives.refresh)(provider);
            write(provider, INFO_REFRESH, 1u8);
        }
        return;
    }
    // SAFETY: as in `build_rows`.
    let original = unsafe {
        std::mem::transmute::<usize, unsafe extern "system" fn(*mut u8, *const c_void)>(ORIGINAL_APPLY.load(Ordering::Acquire))
    };
    unsafe { original(provider, data) };
}

/// The info panel looks a focused row's description up by its data's place in the title's settings block; ours
/// are elsewhere, so they answer here.
unsafe extern "system" fn focused_description(out: *mut u32, block: usize, data: *const c_void) {
    if let Some(index) = catalog::cell_index(data) {
        unsafe { out.write(INFO[index].description_key) };
        return;
    }
    // SAFETY: as in `build_rows`.
    let original = unsafe {
        std::mem::transmute::<usize, unsafe extern "system" fn(*mut u32, usize, *const c_void)>(
            ORIGINAL_DESCRIPTION.load(Ordering::Acquire),
        )
    };
    unsafe { original(out, block, data) }
}

static PRIMARY: OnceLock<[usize; PRIMARY_SLOTS]> = OnceLock::new();
static COMMIT_VT: OnceLock<[usize; CHOICE_COMMIT_SLOTS]> = OnceLock::new();
static NAME_VT: OnceLock<[usize; 5]> = OnceLock::new();

/// Copies of the list row class's vtables with our slots, checked against the title's first.
fn clone_vtables(base: usize) -> Result<(), &'static str> {
    // SAFETY: vtables in the mapped image's read-only data.
    let (primary, commit, name) = unsafe {
        (
            *((base + CHOICE_PRIMARY) as *const [usize; PRIMARY_SLOTS]),
            *((base + CHOICE_COMMIT) as *const [usize; CHOICE_COMMIT_SLOTS]),
            *((base + NAME_VTABLE) as *const [usize; 5]),
        )
    };
    if primary[0] != base + ROW_DESTRUCTOR || commit[1] != base + CHOICE_COMMIT_ENTRY || name[1] != base + NAME_ENTRY {
        return Err("the title's list row class differs");
    }
    let mut primary = primary;
    primary[7] = row_init as *const () as usize;
    primary[8] = row_condition as *const () as usize;
    primary[9] = row_publish as *const () as usize;
    let mut commit = commit;
    commit[1] = row_commit as *const () as usize;
    let mut name = name;
    name[1] = row_name as *const () as usize;
    let _ = PRIMARY.set(primary);
    let _ = COMMIT_VT.set(commit);
    let _ = NAME_VT.set(name);
    Ok(())
}

/// # Safety
/// As [`super::install`].
pub unsafe fn install(base: usize) -> bool {
    if let Err(why) = clone_vtables(base) {
        tracing::warn!(why, "native settings: Graphics tab left out");
        return false;
    }
    let f = |rva: usize| base + rva;
    // SAFETY: the title's functions at the verified build's addresses, with these signatures.
    let natives = unsafe {
        Natives {
            factory: std::mem::transmute::<usize, _>(f(ROW_FACTORY)),
            group_for: std::mem::transmute::<usize, _>(f(GROUP_FOR)),
            grow_items: std::mem::transmute::<usize, _>(f(GROW_ITEMS)),
            group_visible: std::mem::transmute::<usize, _>(f(GROUP_VISIBLE)),
            publish_total: std::mem::transmute::<usize, _>(f(PUBLISH_TOTAL)),
            publish_setting_count: std::mem::transmute::<usize, _>(f(PUBLISH_SETTING_COUNT)),
            publish_u8: std::mem::transmute::<usize, _>(f(PUBLISH_U8)),
            publish_u32: std::mem::transmute::<usize, _>(f(PUBLISH_U32)),
            post_change: std::mem::transmute::<usize, _>(f(POST_CHANGE)),
            refresh: std::mem::transmute::<usize, _>(f(REFRESH_ROWS)),
            pool: f(ROW_POOL) as *const *const u64,
            donors: DONOR_VTABLES.map(f),
            primary: PRIMARY.get().expect("cloned above"),
            commit: COMMIT_VT.get().expect("cloned above"),
            name: NAME_VT.get().expect("cloned above"),
        }
    };
    let _ = NATIVES.set(natives);
    // SAFETY: the caller's promise; each detour checks its bytes.
    unsafe {
        super::hook(base, FOCUSED_DESCRIPTION, &FOCUSED_DESCRIPTION_PROLOGUE, focused_description as *const () as usize, &ORIGINAL_DESCRIPTION)
            && super::hook(base, BUILD_ROWS, &BUILD_ROWS_PROLOGUE, build_rows as *const () as usize, &ORIGINAL_BUILD)
            && super::hook(base, APPLY_CHANGE, &APPLY_CHANGE_PROLOGUE, apply_change as *const () as usize, &ORIGINAL_APPLY)
    }
}

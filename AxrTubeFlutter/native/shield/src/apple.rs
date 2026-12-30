//! На iPhone запросы страниц проверяет сама система по готовым правилам, остальное спрашивают у движка.

use std::ffi::{CStr, CString, c_char, c_int};
use std::io::{Error, Result};
use std::panic::catch_unwind;
use std::path::Path;

use adblock::content_blocking::CbType;
use adblock::lists::RuleTypes;

use crate::shield::{Shield, Verdict, lists};

/// Правила системы кусками: в одном списке их не больше `most`. Исключения действуют только внутри своего списка,
/// поэтому идут в каждый.
pub fn rules(folder: &Path, most: usize) -> Result<Vec<String>> {
    let set = lists(folder, true, RuleTypes::NetworkOnly)?;
    let (all, _) = set.into_content_blocking().map_err(|()| Error::other("правила не перевелись"))?;
    let (passes, blocks): (Vec<_>, Vec<_>) = all.into_iter().partition(|one| one.action.typ == CbType::IgnorePreviousRules);
    let room = most.saturating_sub(passes.len()).max(1);
    blocks
        .chunks(room)
        .map(|part| serde_json::to_string(&part.iter().chain(&passes).collect::<Vec<_>>()).map_err(Error::other))
        .collect()
}

/// # Safety
/// `text` — строка C или ноль.
unsafe fn read<'a>(text: *const c_char) -> &'a str {
    if text.is_null() { "" } else { unsafe { CStr::from_ptr(text) }.to_str().unwrap_or_default() }
}

fn give(text: String) -> *mut c_char {
    CString::new(text).map_or(std::ptr::null_mut(), CString::into_raw)
}

/// Собрать движок и правила из списков в папке. Кладёт рядом `engine.dat` и `rules-<номер>.json`.
/// Возвращает число файлов с правилами, меньше нуля — не вышло.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_shield_build(folder: *const c_char, most: c_int) -> c_int {
    let folder = Path::new(unsafe { read(folder) });
    let work = || -> Result<c_int> {
        let parts = rules(folder, most.max(1) as usize)?;
        for (place, part) in parts.iter().enumerate() {
            std::fs::write(folder.join(format!("rules-{place}.json")), part)?;
        }
        Shield::build(folder)?.save(&folder.join("engine.dat"))?;
        Ok(parts.len() as c_int)
    };
    catch_unwind(work).ok().and_then(Result::ok).unwrap_or(-1)
}

/// Ноль — движок не открылся.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_shield_open(folder: *const c_char) -> *mut Shield {
    let folder = Path::new(unsafe { read(folder) });
    match catch_unwind(|| Shield::open(folder, &folder.join("engine.dat"))) {
        Ok(Ok(shield)) => Box::into_raw(Box::new(shield)),
        _ => std::ptr::null_mut(),
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_shield_close(shield: *mut Shield) {
    if !shield.is_null() {
        drop(unsafe { Box::from_raw(shield) });
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_shield_blocks(shield: *const Shield, url: *const c_char, page: *const c_char, kind: *const c_char) -> bool {
    let (shield, url, page, kind) = unsafe { (&*shield, read(url), read(page), read(kind)) };
    shield.check(url, page, kind) != Verdict::Pass
}

/// Ответ освобождает `axr_shield_free`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_shield_page(shield: *const Shield, url: *const c_char) -> *mut c_char {
    give(unsafe { &*shield }.page(unsafe { read(url) }).to_string())
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_shield_names(shield: *const Shield, about: *const c_char) -> *mut c_char {
    give(unsafe { &*shield }.names(unsafe { read(about) }).to_string())
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_shield_free(text: *mut c_char) {
    if !text.is_null() {
        drop(unsafe { CString::from_raw(text) });
    }
}

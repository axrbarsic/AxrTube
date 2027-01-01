//! Ответы для iPhone, описание в `include/AxrInterpreter/axr_interpreter.h`.

use std::ffi::{CStr, CString, c_char};

use tinytranslate::Translator;

use crate::ear::{self, Ear};

pub unsafe fn read(text: *const c_char) -> String {
    unsafe { CStr::from_ptr(text) }.to_string_lossy().into_owned()
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_interpreter_open(
    folder: *const c_char, language: *const c_char, target: *const c_char,
) -> *mut Translator {
    let (folder, language, target) = unsafe { (read(folder), read(language), read(target)) };
    crate::open(&folder, &language, &target).map_or(std::ptr::null_mut(), Box::into_raw)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_interpreter_say(engine: *const Translator, text: *const c_char) -> *mut c_char {
    let answer = unsafe { crate::say(&*engine, &read(text)) };
    answer.and_then(|answer| CString::new(answer).ok()).map_or(std::ptr::null_mut(), CString::into_raw)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_interpreter_forget(text: *mut c_char) {
    drop(unsafe { CString::from_raw(text) });
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_interpreter_close(engine: *mut Translator) {
    drop(unsafe { Box::from_raw(engine) });
}

pub fn answer(text: Option<String>) -> *mut c_char {
    text.and_then(|text| CString::new(text).ok()).map_or(std::ptr::null_mut(), CString::into_raw)
}

pub unsafe fn sound<'a>(pcm: *const f32, count: usize) -> &'a [f32] {
    if count == 0 { &[] } else { unsafe { std::slice::from_raw_parts(pcm, count) } }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_ear_language(folder: *const c_char, pcm: *const f32, count: usize, rate: u32) -> *mut c_char {
    answer(unsafe { ear::language(&read(folder), sound(pcm, count), rate) })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_ear_open(folder: *const c_char, model: *const c_char, language: *const c_char) -> *mut Ear {
    let (folder, model, language) = unsafe { (read(folder), read(model), read(language)) };
    Ear::open(&folder, &model, &language).map_or(std::ptr::null_mut(), Box::into_raw)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_ear_hear(ear: *mut Ear, pcm: *const f32, count: usize, rate: u32) -> *mut c_char {
    answer(unsafe { (*ear).hear(sound(pcm, count), rate) })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_ear_close(ear: *mut Ear) {
    drop(unsafe { Box::from_raw(ear) });
}

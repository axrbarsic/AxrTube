//! Ответы для iPhone, описание в `include/AxrInterpreter/axr_interpreter.h`.

use std::ffi::{CStr, CString, c_char};

use tinytranslate::Translator;

unsafe fn read(text: *const c_char) -> String {
    unsafe { CStr::from_ptr(text) }.to_string_lossy().into_owned()
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_interpreter_open(folder: *const c_char, language: *const c_char) -> *mut Translator {
    let (folder, language) = unsafe { (read(folder), read(language)) };
    crate::open(&folder, &language).map_or(std::ptr::null_mut(), Box::into_raw)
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

//! Живой разговор и различение людей для iPhone, описание в `include/AxrInterpreter/axr_interpreter.h`.

use std::ffi::c_char;
use std::panic::{AssertUnwindSafe, catch_unwind};

use crate::apple::{answer, read, sound};
use crate::crowd::Crowd;
use crate::talk::Talk;

#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_talk_open(folder: *const c_char, languages: *const c_char, patience: u32, people: *const c_char) -> *mut Talk {
    let (folder, languages, people) = unsafe { (read(folder), read(languages), read(people)) };
    let languages = languages.split(' ').filter_map(|pair| pair.split_once('=')).map(|(code, model)| (code.into(), model.into())).collect();
    let work = || Talk::open(&folder, languages, patience, (!people.is_empty()).then_some(people.as_str()));
    let talk = catch_unwind(AssertUnwindSafe(work)).ok().flatten();
    talk.map_or(std::ptr::null_mut(), |talk| Box::into_raw(Box::new(talk)))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_talk_people(talk: *const Talk) -> bool {
    unsafe { &*talk }.knows_people()
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_talk_hear(talk: *mut Talk, pcm: *const f32, count: usize) -> *mut c_char {
    answer(catch_unwind(AssertUnwindSafe(|| unsafe { (*talk).hear(sound(pcm, count)) })).ok())
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_talk_close(talk: *mut Talk) {
    drop(unsafe { Box::from_raw(talk) });
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_crowd_open(model: *const c_char) -> *mut Crowd {
    Crowd::open(&unsafe { read(model) }).map_or(std::ptr::null_mut(), |crowd| Box::into_raw(Box::new(crowd)))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_crowd_hear(crowd: *mut Crowd, pcm: *const f32, count: usize, rate: u32) -> *mut c_char {
    answer(catch_unwind(AssertUnwindSafe(|| unsafe { (*crowd).follow(sound(pcm, count), rate) })).ok().flatten())
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_crowd_close(crowd: *mut Crowd) {
    drop(unsafe { Box::from_raw(crowd) });
}

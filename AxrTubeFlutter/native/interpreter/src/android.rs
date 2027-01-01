//! Ответы для Android: `app.axrtube.android.dub.InterpreterEngine` и `EarEngine`.

use jni::JNIEnv;
use jni::objects::{JClass, JFloatArray, JString};
use jni::sys::{jint, jlong, jstring};
use tinytranslate::Translator;

use crate::ear::{self, Ear};

pub fn read(env: &mut JNIEnv, text: &JString) -> String {
    env.get_string(text).map(Into::into).unwrap_or_default()
}

/// Ноль — переводчик не открылся.
#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_dub_InterpreterEngine_open(
    mut env: JNIEnv, _: JClass, folder: JString, language: JString, target: JString,
) -> jlong {
    let (folder, language, target) = (read(&mut env, &folder), read(&mut env, &language), read(&mut env, &target));
    crate::open(&folder, &language, &target).map_or(0, |engine| Box::into_raw(engine) as jlong)
}

/// `null` — не перевелось.
#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_dub_InterpreterEngine_say(
    mut env: JNIEnv, _: JClass, engine: jlong, text: JString,
) -> jstring {
    let text = read(&mut env, &text);
    let answer = crate::say(unsafe { &*(engine as *const Translator) }, &text);
    answer.and_then(|answer| env.new_string(answer).ok()).map_or(std::ptr::null_mut(), |one| one.into_raw())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_dub_InterpreterEngine_close(_: JNIEnv, _: JClass, engine: jlong) {
    drop(unsafe { Box::from_raw(engine as *mut Translator) });
}

pub fn sound(env: &JNIEnv, sound: &JFloatArray) -> Vec<f32> {
    let mut data = vec![0.0; env.get_array_length(sound).unwrap_or(0) as usize];
    if env.get_float_array_region(sound, 0, &mut data).is_err() { data.clear() }
    data
}

pub fn answer(env: &mut JNIEnv, text: Option<String>) -> jstring {
    text.and_then(|text| env.new_string(text).ok()).map_or(std::ptr::null_mut(), |one| one.into_raw())
}

/// На каком языке говорят; `null` — речи не слышно.
#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_dub_EarEngine_language(
    mut env: JNIEnv, _: JClass, folder: JString, pcm: JFloatArray, rate: jint,
) -> jstring {
    let (folder, pcm) = (read(&mut env, &folder), sound(&env, &pcm));
    let found = ear::language(&folder, &pcm, rate as u32);
    answer(&mut env, found)
}

/// Ноль — модель не открылась.
#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_dub_EarEngine_open(
    mut env: JNIEnv, _: JClass, folder: JString, model: JString, language: JString,
) -> jlong {
    let (folder, model, language) = (read(&mut env, &folder), read(&mut env, &model), read(&mut env, &language));
    Ear::open(&folder, &model, &language).map_or(0, |ear| Box::into_raw(ear) as jlong)
}

/// Слова, которые стали понятны после этого куска; `null` — сбой. Пустой кусок — звук кончился.
#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_dub_EarEngine_hear(
    mut env: JNIEnv, _: JClass, ear: jlong, pcm: JFloatArray, rate: jint,
) -> jstring {
    let pcm = sound(&env, &pcm);
    let words = unsafe { &mut *(ear as *mut Ear) }.hear(&pcm, rate as u32);
    answer(&mut env, words)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_dub_EarEngine_close(_: JNIEnv, _: JClass, ear: jlong) {
    drop(unsafe { Box::from_raw(ear as *mut Ear) });
}

//! Ответы для Android: `app.axrtube.android.dub.InterpreterEngine`.

use jni::JNIEnv;
use jni::objects::{JClass, JString};
use jni::sys::{jlong, jstring};
use tinytranslate::Translator;

fn read(env: &mut JNIEnv, text: &JString) -> String {
    env.get_string(text).map(Into::into).unwrap_or_default()
}

/// Ноль — переводчик не открылся.
#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_dub_InterpreterEngine_open(
    mut env: JNIEnv, _: JClass, folder: JString, language: JString,
) -> jlong {
    let (folder, language) = (read(&mut env, &folder), read(&mut env, &language));
    crate::open(&folder, &language).map_or(0, |engine| Box::into_raw(engine) as jlong)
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

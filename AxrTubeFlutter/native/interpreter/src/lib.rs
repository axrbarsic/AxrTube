//! Переводчик для Android: `app.axrtube.android.dub.InterpreterEngine`.

use std::panic::{AssertUnwindSafe, catch_unwind};

use jni::JNIEnv;
use jni::objects::{JClass, JString};
use jni::sys::{jlong, jstring};
use tinytranslate::{TranslateOptions, Translator};

fn read(env: &mut JNIEnv, text: &JString) -> String {
    env.get_string(text).map(Into::into).unwrap_or_default()
}

/// Ноль — переводчик не открылся.
#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_dub_InterpreterEngine_open(
    mut env: JNIEnv, _: JClass, folder: JString, language: JString,
) -> jlong {
    let (folder, language) = (read(&mut env, &folder), read(&mut env, &language));
    let file = |name: String| format!("{folder}/{name}.ttpack");
    let work = || {
        Translator::load_files(
            file("core".into()), file(language.clone()), file(format!("{language}_in")), file("ru".into()), file("ru_out".into()),
        )
    };
    match catch_unwind(AssertUnwindSafe(work)) {
        Ok(Ok(mut engine)) => {
            engine.set_threads(2);
            Box::into_raw(Box::new(engine)) as jlong
        }
        _ => 0,
    }
}

/// `null` — не перевелось.
#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_dub_InterpreterEngine_say(
    mut env: JNIEnv, _: JClass, engine: jlong, text: JString,
) -> jstring {
    let text = read(&mut env, &text);
    let engine = unsafe { &*(engine as *const Translator) };
    match catch_unwind(AssertUnwindSafe(|| engine.translate_with_options(&text, TranslateOptions::default()))) {
        Ok(answer) => env.new_string(answer).map_or(std::ptr::null_mut(), |one| one.into_raw()),
        _ => std::ptr::null_mut(),
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_dub_InterpreterEngine_close(_: JNIEnv, _: JClass, engine: jlong) {
    drop(unsafe { Box::from_raw(engine as *mut Translator) });
}

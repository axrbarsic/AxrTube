//! Те же ответы для Android: `app.axrtube.android.web.ShieldEngine`.

use std::panic::{AssertUnwindSafe, catch_unwind};
use std::path::PathBuf;

use jni::JNIEnv;
use jni::objects::{JClass, JString};
use jni::sys::{jboolean, jlong, jstring};

use crate::shield::{Shield, Verdict};

fn read(env: &mut JNIEnv, text: &JString) -> String {
    env.get_string(text).map(Into::into).unwrap_or_default()
}

fn give(env: &JNIEnv, text: &str) -> jstring {
    env.new_string(text).map_or(std::ptr::null_mut(), |one| one.into_raw())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_web_ShieldEngine_build(mut env: JNIEnv, _: JClass, folder: JString) -> jboolean {
    let folder = PathBuf::from(read(&mut env, &folder));
    let work = || Shield::build(&folder).and_then(|one| one.save(&folder.join("engine.dat"))).is_ok();
    catch_unwind(work).unwrap_or(false).into()
}

/// Ноль — движок не открылся.
#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_web_ShieldEngine_open(mut env: JNIEnv, _: JClass, folder: JString) -> jlong {
    let folder = PathBuf::from(read(&mut env, &folder));
    match catch_unwind(|| Shield::open(&folder, &folder.join("engine.dat"))) {
        Ok(Ok(shield)) => Box::into_raw(Box::new(shield)) as jlong,
        _ => 0,
    }
}

/// `null` — пропустить, пустая строка — не пускать, иначе пустышка `data:`.
#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_web_ShieldEngine_check(
    mut env: JNIEnv, _: JClass, shield: jlong, url: JString, page: JString, kind: JString,
) -> jstring {
    let (url, page, kind) = (read(&mut env, &url), read(&mut env, &page), read(&mut env, &kind));
    let shield = unsafe { &*(shield as *const Shield) };
    match catch_unwind(AssertUnwindSafe(|| shield.check(&url, &page, &kind))) {
        Ok(Verdict::Block) => give(&env, ""),
        Ok(Verdict::Replace(data)) => give(&env, &data),
        _ => std::ptr::null_mut(),
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_web_ShieldEngine_page(mut env: JNIEnv, _: JClass, shield: jlong, url: JString) -> jstring {
    let url = read(&mut env, &url);
    let shield = unsafe { &*(shield as *const Shield) };
    let answer = catch_unwind(AssertUnwindSafe(|| shield.page(&url).to_string())).unwrap_or_else(|_| "{}".into());
    give(&env, &answer)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_web_ShieldEngine_names(mut env: JNIEnv, _: JClass, shield: jlong, about: JString) -> jstring {
    let about = read(&mut env, &about);
    let shield = unsafe { &*(shield as *const Shield) };
    let answer = catch_unwind(AssertUnwindSafe(|| shield.names(&about).to_string())).unwrap_or_else(|_| "[]".into());
    give(&env, &answer)
}

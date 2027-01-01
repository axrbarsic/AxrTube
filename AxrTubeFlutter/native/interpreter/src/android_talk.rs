//! Ответы для Android: `app.axrtube.android.talk.TalkEngine` и `CrowdEngine`.

use std::panic::{AssertUnwindSafe, catch_unwind};

use jni::JNIEnv;
use jni::objects::{JClass, JFloatArray, JString};
use jni::sys::{jint, jlong, jstring};

use crate::android::{answer, read, sound};
use crate::crowd::Crowd;
use crate::talk::Talk;

/// [languages] — пары «код=модель» через пробел; пустая [people] — людей не различать. Ноль — не открылось.
#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_talk_TalkEngine_open(
    mut env: JNIEnv, _: JClass, folder: JString, languages: JString, patience: jint, people: JString,
) -> jlong {
    let (folder, languages, people) = (read(&mut env, &folder), read(&mut env, &languages), read(&mut env, &people));
    let languages = languages.split(' ').filter_map(|pair| pair.split_once('=')).map(|(code, model)| (code.into(), model.into())).collect();
    let work = || Talk::open(&folder, languages, patience as u32, (!people.is_empty()).then_some(people.as_str()));
    let talk = catch_unwind(AssertUnwindSafe(work)).ok().flatten();
    talk.map_or(0, |talk| Box::into_raw(Box::new(talk)) as jlong)
}

/// Различает ли людей: модель могла не открыться на этом телефоне.
#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_talk_TalkEngine_people(_: JNIEnv, _: JClass, talk: jlong) -> jint {
    unsafe { &*(talk as *const Talk) }.knows_people().into()
}

/// Что изменилось после этого куска, 16 кГц; `null` — сбой. Пустой кусок — звук кончился.
#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_talk_TalkEngine_hear(
    mut env: JNIEnv, _: JClass, talk: jlong, pcm: JFloatArray,
) -> jstring {
    let pcm = sound(&env, &pcm);
    let news = catch_unwind(AssertUnwindSafe(|| unsafe { &mut *(talk as *mut Talk) }.hear(&pcm))).ok();
    answer(&mut env, news)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_talk_TalkEngine_close(_: JNIEnv, _: JClass, talk: jlong) {
    drop(unsafe { Box::from_raw(talk as *mut Talk) });
}

/// Ноль — модель не открылась или телефон не подходит.
#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_talk_CrowdEngine_open(mut env: JNIEnv, _: JClass, model: JString) -> jlong {
    let model = read(&mut env, &model);
    Crowd::open(&model).map_or(0, |crowd| Box::into_raw(Box::new(crowd)) as jlong)
}

/// Кто когда говорит; `null` — сбой. Пустой кусок — звук кончился.
#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_talk_CrowdEngine_hear(
    mut env: JNIEnv, _: JClass, crowd: jlong, pcm: JFloatArray, rate: jint,
) -> jstring {
    let pcm = sound(&env, &pcm);
    let news = unsafe { &mut *(crowd as *mut Crowd) }.follow(&pcm, rate as u32);
    answer(&mut env, news)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_app_axrtube_android_talk_CrowdEngine_close(_: JNIEnv, _: JClass, crowd: jlong) {
    drop(unsafe { Box::from_raw(crowd as *mut Crowd) });
}

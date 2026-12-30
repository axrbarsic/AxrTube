//! Блокировка рекламы: движок Brave, а здесь только то, что нужно нашему браузеру.
//! Одни и те же ответы идут на iPhone (C) и на Android (JNI).

#[cfg(target_os = "android")]
mod android;
mod apple;
mod shield;

pub use apple::rules;
pub use shield::{Shield, Verdict};

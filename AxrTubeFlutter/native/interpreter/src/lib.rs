//! Переводчик TinyTranslate и распознавание речи TinyASR для русского голоса.

use std::panic::{AssertUnwindSafe, catch_unwind};

use tinytranslate::{TranslateOptions, Translator};

#[cfg(target_os = "android")]
mod android;
#[cfg(target_os = "android")]
mod android_talk;
#[cfg(target_vendor = "apple")]
mod apple;
#[cfg(any(target_os = "android", test))]
mod crowd;
#[cfg(any(target_os = "android", test))]
mod crowd_live;
mod ear;
mod narrow;
#[cfg(any(target_os = "android", test))]
mod pitch;
#[cfg(test)]
mod probe;
#[cfg(any(target_os = "android", test))]
mod talk;

fn open(folder: &str, language: &str, target: &str) -> Option<Box<Translator>> {
    let file = |name: &str| format!("{folder}/{name}.ttpack");
    let work = || Translator::load_files(file("core"), file(language), file(&format!("{language}_in")), file(target), file(&format!("{target}_out")));
    let mut engine = catch_unwind(AssertUnwindSafe(work)).ok()?.ok()?;
    engine.set_threads(2);
    Some(Box::new(engine))
}

fn say(engine: &Translator, text: &str) -> Option<String> {
    catch_unwind(AssertUnwindSafe(|| engine.translate_with_options(text, TranslateOptions::default()))).ok()
}

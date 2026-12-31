//! Распознавание речи TinyASR: звук подаётся кусками, слова приходят со своим временем.

use std::fmt::Write;
use std::panic::{AssertUnwindSafe, catch_unwind};

use tinyasr::{DEFAULT_BEAM, Models, Transcription, lid};

use crate::narrow::{Narrow, RATE};

/// Где в папке лежит модель, отличающая речь от музыки и шума.
fn vad(folder: &str) -> String {
    format!("{folder}/silero_vad.onnx")
}

/// На каком языке говорят; `None` — речи не слышно.
pub fn language(folder: &str, pcm: &[f32], rate: u32) -> Option<String> {
    let work = || {
        let mut model = lid::Model::from_file(format!("{folder}/tinylid.bin")).ok()?;
        model.set_vad(&std::fs::read(vad(folder)).ok()?).ok()?;
        model.detect(&lid::resample(pcm, rate, RATE), &[]).map(|(language, _)| language)
    };
    catch_unwind(AssertUnwindSafe(work)).ok()?
}

pub struct Ear {
    /// Смотрит внутрь `models`, поэтому пропадает первым.
    work: Option<Transcription<'static>>,
    models: *mut Models,
    narrow: Narrow,
}

impl Ear {
    pub fn open(folder: &str, model: &str, language: &str) -> Option<Box<Ear>> {
        let work = || Models::load_file(format!("{folder}/{model}.tzf"), vad(folder));
        let mut models = catch_unwind(AssertUnwindSafe(work)).ok()?.ok()?;
        // Рядом идут ролик, переводчик и голос: двух потоков хватает с большим запасом.
        models.set_threads(2);
        let models = Box::into_raw(Box::new(models));
        let mut ear = Box::new(Ear { work: None, models, narrow: Narrow::default() });
        ear.work = Some(Transcription::new(unsafe { &*models }, language, DEFAULT_BEAM).ok()?);
        Some(ear)
    }

    /// Слова, которые стали понятны. Пустой кусок — звук кончился. `None` — сбой.
    pub fn hear(&mut self, pcm: &[f32], rate: u32) -> Option<String> {
        let (work, narrow) = (self.work.as_mut()?, &mut self.narrow);
        catch_unwind(AssertUnwindSafe(|| {
            work.push(&narrow.push(pcm, rate));
            if pcm.is_empty() {
                work.finish();
            }
            let mut lines = String::new();
            for word in work.by_ref().flatten() {
                let (start, end) = ((word.start * 1000.0) as u32, (word.end * 1000.0) as u32);
                let _ = writeln!(lines, "{start}\t{end}\t{}\t{}", word.join as u8, word.text);
            }
            lines
        }))
        .ok()
    }
}

impl Drop for Ear {
    fn drop(&mut self) {
        self.work = None;
        drop(unsafe { Box::from_raw(self.models) });
    }
}

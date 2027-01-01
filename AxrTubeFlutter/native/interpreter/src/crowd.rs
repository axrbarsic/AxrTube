//! Кто и когда говорит: до восьми человек. Модель NVIDIA Nemotron 3 Diarization, считает её blood-stt,
//! собранный в отдельную библиотеку (`native/voices`).

use std::fmt::Write;
use std::ops::Range;

use crate::narrow::Narrow;
use crate::pitch::Pitch;

/// Один человек говорит с `from` по `to`, сотые доли секунды.
#[derive(Clone, Copy, PartialEq, Debug)]
pub struct Turn {
    pub who: i32,
    pub from: i32,
    pub to: i32,
}

/// Чего ждать от звука дальше.
#[derive(Clone, Copy, PartialEq)]
pub enum Step {
    More = 0,
    End = 1,
    /// Ещё будет, но нужна и догадка о последних секундах.
    Guess = 2,
}

/// Больше за один ролик не бывает.
const MOST: usize = 60_000;

pub struct Crowd {
    lib: &'static library::Library,
    desk: u64,
    pitch: Pitch,
    narrow: Narrow,
    out: Vec<i32>,
    pub turns: Vec<Turn>,
    /// Сколько отрезков уже рассказано.
    told: Vec<Turn>,
}

impl Crowd {
    /// `None` — этот телефон не подходит или модель не открылась.
    pub fn open(model: &str) -> Option<Crowd> {
        let lib = library::get()?;
        let desk = unsafe { (lib.open)(model.as_ptr(), model.len(), 1) };
        (desk != 0).then(|| Crowd {
            lib, desk, pitch: Pitch::default(), narrow: Narrow::default(), out: vec![0; MOST * 3], turns: Vec::new(), told: Vec::new(),
        })
    }

    /// Ещё звук, 16 кГц. `false` — сбой.
    pub fn hear(&mut self, pcm: &[f32], step: Step) -> bool {
        self.pitch.push(pcm);
        let data = if pcm.is_empty() { std::ptr::null() } else { pcm.as_ptr() };
        let count = unsafe { (self.lib.hear)(self.desk, data, pcm.len(), step as u32, self.out.as_mut_ptr(), self.out.len()) };
        let Ok(count) = usize::try_from(count) else { return false };
        self.turns = self.out[..count * 3].chunks_exact(3).map(|one| Turn { who: one[0], from: one[1], to: one[2] }).collect();
        true
    }

    /// Обычная высота голоса каждого, кого слышно достаточно.
    pub fn heights(&self) -> Vec<(i32, u16)> {
        let mut all: Vec<i32> = self.turns.iter().map(|one| one.who).collect();
        all.sort_unstable();
        all.dedup();
        let spans = |who: i32| self.turns.iter().filter(move |one| one.who == who).map(|one| (one.from as usize, one.to as usize));
        all.into_iter().filter_map(|who| self.pitch.usual(spans(who)).map(|height| (who, height))).collect()
    }

    /// Для звука из файла. `keep` — сколько прежних отрезков в силе, дальше новые и высота голосов.
    /// Пустой кусок — звук кончился. `None` — сбой.
    pub fn follow(&mut self, pcm: &[f32], rate: u32) -> Option<String> {
        let sound = self.narrow.push(pcm, rate);
        if !self.hear(&sound, if pcm.is_empty() { Step::End } else { Step::More }) {
            return None;
        }
        let same = self.told.iter().zip(&self.turns).take_while(|(one, two)| one == two).count();
        if same == self.turns.len() && same == self.told.len() {
            return Some(String::new());
        }
        let mut lines = format!("keep\t{same}\n");
        for one in &self.turns[same..] {
            let _ = writeln!(lines, "turn\t{}\t{}\t{}", one.who, one.from * 10, one.to * 10);
        }
        for (who, height) in self.heights() {
            let _ = writeln!(lines, "voice\t{who}\t{height}");
        }
        self.told = self.turns.clone();
        Some(lines)
    }
}

impl Drop for Crowd {
    fn drop(&mut self) {
        unsafe { (self.lib.close)(self.desk) };
    }
}

/// Кто говорил в этом промежутке дольше всех.
pub fn speaker(turns: &[Turn], span: Range<i32>) -> Option<i32> {
    let mut long = [0i32; 8];
    for one in turns {
        let Some(slot) = long.get_mut(one.who as usize) else { continue };
        *slot += (one.to.min(span.end) - one.from.max(span.start)).max(0);
    }
    let best = (0..long.len()).max_by_key(|&who| (long[who], std::cmp::Reverse(who)))?;
    if long[best] > 0 {
        return Some(best as i32);
    }
    // Слово попало в короткую паузу: оно того, кто ближе.
    let away = |one: &Turn| (one.from - span.end).max(span.start - one.to);
    turns.iter().min_by_key(|one| away(one)).filter(|one| away(one) < 60).map(|one| one.who)
}

/// Библиотека лежит рядом и открывается, только когда понадобилась. На iPhone она вшита в приложение.
mod library {
    #[cfg(not(target_os = "ios"))]
    use std::ffi::{CStr, c_char, c_int, c_void};
    use std::sync::OnceLock;

    pub struct Library {
        pub open: unsafe extern "C" fn(*const u8, usize, u32) -> u64,
        pub hear: unsafe extern "C" fn(u64, *const f32, usize, u32, *mut i32, usize) -> i32,
        pub close: unsafe extern "C" fn(u64) -> i32,
    }

    #[cfg(target_os = "ios")]
    unsafe extern "C" {
        fn axr_voices_open(path: *const u8, size: usize, live: u32) -> u64;
        fn axr_voices_hear(desk: u64, pcm: *const f32, count: usize, step: u32, out: *mut i32, room: usize) -> i32;
        fn axr_voices_close(desk: u64) -> i32;
    }

    #[cfg(target_os = "ios")]
    unsafe fn find() -> Option<Library> {
        Some(Library { open: axr_voices_open, hear: axr_voices_hear, close: axr_voices_close })
    }

    #[cfg(not(target_os = "ios"))]
    unsafe extern "C" {
        fn dlopen(name: *const c_char, mode: c_int) -> *mut c_void;
        fn dlsym(lib: *mut c_void, name: *const c_char) -> *mut c_void;
    }

    pub fn get() -> Option<&'static Library> {
        static READY: OnceLock<Option<Library>> = OnceLock::new();
        READY.get_or_init(|| unsafe { find() }).as_ref()
    }

    /// Процессоры с 2018 года перемножают байты вчетверо быстрее: для них своя сборка.
    #[cfg(target_os = "android")]
    fn name() -> &'static CStr {
        if std::arch::is_aarch64_feature_detected!("dotprod") && std::arch::is_aarch64_feature_detected!("fp16") {
            c"libaxr_voices_fast.so"
        } else {
            c"libaxr_voices.so"
        }
    }

    #[cfg(not(any(target_os = "android", target_os = "ios")))]
    fn name() -> &'static CStr {
        c"libaxr_voices.dylib"
    }

    #[cfg(not(target_os = "ios"))]
    unsafe fn find() -> Option<Library> {
        unsafe {
            let lib = dlopen(name().as_ptr(), 2);
            if lib.is_null() {
                return None;
            }
            let (open, hear, close) =
                (dlsym(lib, c"axr_voices_open".as_ptr()), dlsym(lib, c"axr_voices_hear".as_ptr()), dlsym(lib, c"axr_voices_close".as_ptr()));
            if open.is_null() || hear.is_null() || close.is_null() {
                return None;
            }
            Some(Library { open: std::mem::transmute(open), hear: std::mem::transmute(hear), close: std::mem::transmute(close) })
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn слово_достаётся_тому_кто_говорил_дольше_или_ближе() {
        let turns = [Turn { who: 0, from: 0, to: 300 }, Turn { who: 1, from: 280, to: 500 }];
        assert_eq!(speaker(&turns, 100..120), Some(0));
        assert_eq!(speaker(&turns, 270..340), Some(1));
        assert_eq!(speaker(&turns, 510..540), Some(1));
        assert_eq!(speaker(&turns, 900..940), None);
        assert_eq!(speaker(&[], 0..10), None);
    }
}

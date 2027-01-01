//! Живой разговор с микрофона: где речь, на каком языке, что сказано и кем.

use std::collections::{HashMap, VecDeque};
use std::fmt::Write;

use tinyasr::{DEFAULT_BEAM, Event, Models, Options, Session, Vad, VadState, Word, lid};

use crate::crowd::speaker;
use crate::crowd_live::{CrowdLive, Known};
use crate::narrow::RATE;

/// Кусок, по которому узнаём речь, — 32 мс.
const CHUNK: usize = 512;
const SURE: f32 = 0.5;
const LIKELY: f32 = 0.3;
/// Звук до первого слова: его начало тихое.
const LEAD: usize = RATE as usize * 6 / 10;
/// Столько речи хватает, чтобы узнать язык.
const ENOUGH: usize = RATE as usize * 18 / 10;
/// Дольше одну фразу не слушаем: в длинной речи мог смениться язык.
const LONG: usize = RATE as usize * 15;
/// Кто это сказал, уточняется ещё столько секунд.
const SETTLED: f32 = 14.0;

/// Какие языки ждать: код и модель, которая его понимает.
pub type Languages = Vec<(String, String)>;

struct Line {
    id: u32,
    language: String,
    words: Vec<Word>,
    parts: Vec<Part>,
}

#[derive(PartialEq, Clone)]
struct Part {
    who: i32,
    from: u32,
    to: u32,
    text: String,
}

struct Phrase {
    session: Session<'static>,
    language: String,
    /// Место начала в общем звуке, секунды.
    from: f32,
    length: usize,
}

pub struct Talk {
    folder: String,
    languages: Languages,
    vad: Vad,
    state: VadState,
    lid: Option<lid::Model>,
    /// Открытая фраза смотрит внутрь моделей, поэтому пропадает первой.
    phrase: Option<Phrase>,
    models: HashMap<String, *mut Models>,
    crowd: Option<CrowdLive>,
    seen: u32,
    known: Known,
    rest: Vec<f32>,
    lead: VecDeque<f32>,
    /// Речь, язык которой ещё не узнан.
    unknown: Vec<f32>,
    voiced: usize,
    quiet: usize,
    patience: usize,
    place: usize,
    lines: VecDeque<Line>,
    count: u32,
    out: String,
}

// Всё время живёт в одном потоке за раз.
unsafe impl Send for Talk {}

impl Talk {
    /// [patience] — тишина в миллисекундах, после которой фраза кончилась. [model] — чем различать людей.
    pub fn open(folder: &str, languages: Languages, patience: u32, model: Option<&str>) -> Option<Talk> {
        let silero = std::fs::read(format!("{folder}/silero_vad.onnx")).ok()?;
        let lid = if languages.len() > 1 {
            let mut lid = lid::Model::from_file(format!("{folder}/tinylid.bin")).ok()?;
            lid.set_vad(&silero).ok()?;
            lid.set_threads(2);
            Some(lid)
        } else {
            None
        };
        let mut talk = Talk {
            folder: folder.into(), vad: Vad::from_onnx(&silero).ok()?, state: VadState::new(), lid, phrase: None, models: HashMap::new(),
            crowd: model.and_then(CrowdLive::open), seen: 0, known: Known::default(), rest: Vec::new(), lead: VecDeque::new(),
            unknown: Vec::new(), voiced: 0, quiet: 0, patience: (patience * RATE / 1000) as usize, place: 0, lines: VecDeque::new(),
            count: 0, out: String::new(), languages,
        };
        // Первую модель открываем сразу: человек уже говорит.
        let first = talk.languages.first()?.1.clone();
        talk.models(&first)?;
        Some(talk)
    }

    pub fn knows_people(&self) -> bool {
        self.crowd.is_some()
    }

    fn models(&mut self, name: &str) -> Option<&'static Models> {
        if !self.models.contains_key(name) {
            let mut models = Models::load_file(format!("{}/{name}.tzf", self.folder), format!("{}/silero_vad.onnx", self.folder)).ok()?;
            models.set_threads(2);
            self.models.insert(name.into(), Box::into_raw(Box::new(models)));
        }
        Some(unsafe { &*self.models[name] })
    }

    /// Ещё звук, 16 кГц; пустой — больше не будет. В ответ строки о том, что изменилось.
    pub fn hear(&mut self, pcm: &[f32]) -> String {
        if let Some(crowd) = &self.crowd
            && !pcm.is_empty()
        {
            crowd.push(pcm);
        }
        self.rest.extend_from_slice(pcm);
        let rest = std::mem::take(&mut self.rest);
        let chunks = rest.chunks_exact(CHUNK);
        self.rest = chunks.remainder().to_vec();
        chunks.for_each(|chunk| self.chunk(chunk));
        if pcm.is_empty() {
            self.close();
            if let Some(crowd) = &mut self.crowd {
                crowd.finish();
            }
        }
        self.meet();
        std::mem::take(&mut self.out)
    }

    fn chunk(&mut self, chunk: &[f32]) {
        // Начавшуюся речь держим смелее: тихий конец слова — ещё слово.
        let is_going = self.phrase.is_some() || !self.unknown.is_empty();
        let is_voice = self.vad.chunk(&mut self.state, chunk) > if is_going { LIKELY } else { SURE };
        self.quiet = if is_voice { 0 } else { self.quiet + CHUNK };
        self.place += CHUNK;
        self.lead.extend(chunk);
        let extra = self.lead.len().saturating_sub(LEAD);
        self.lead.drain(..extra);
        if self.phrase.is_some() {
            self.feed(chunk);
            let is_long = self.phrase.as_ref().is_some_and(|phrase| phrase.length > LONG) && self.quiet > RATE as usize * 4 / 10;
            if self.quiet >= self.patience || is_long {
                self.close();
            }
            return;
        }
        if self.unknown.is_empty() {
            self.voiced = if is_voice { self.voiced + CHUNK } else { 0 };
            // Щелчок или стук — ещё не речь.
            if self.voiced >= CHUNK * 3 {
                self.unknown = std::mem::take(&mut self.lead).into();
                self.start(false);
            }
            return;
        }
        self.unknown.extend_from_slice(chunk);
        self.voiced += if is_voice { CHUNK } else { 0 };
        if self.voiced >= ENOUGH || self.quiet >= self.patience {
            self.start(true);
            if self.quiet >= self.patience {
                self.close();
            }
        }
    }

    /// Узнаёт язык и начинает фразу со всего, что уже сказано.
    fn start(&mut self, is_enough: bool) {
        let known = match (&self.lid, is_enough) {
            (None, _) => self.languages.first().cloned(),
            (Some(_), false) => return,
            (Some(lid), true) => {
                let codes: Vec<&str> = self.languages.iter().map(|one| one.0.as_str()).collect();
                let found = lid.detect(&self.unknown, &codes).map(|found| found.0);
                found.and_then(|code| self.languages.iter().find(|one| one.0 == code).cloned())
            }
        };
        let sound = std::mem::take(&mut self.unknown);
        let Some((language, model)) = known else { return self.forget() };
        let Some(models) = self.models(&model) else { return self.forget() };
        let options = Options { low_cpu: true, beam: DEFAULT_BEAM, ..Options::default() };
        let Ok(session) = Session::new(models, &language, options) else { return self.forget() };
        let from = (self.place - sound.len().min(self.place)) as f32 / RATE as f32;
        self.phrase = Some(Phrase { session, language, from, length: 0 });
        // Накопленное отдаём теми же шагами, что и живой звук: большой кусок разбирается грубее.
        sound.chunks(CHUNK * 10).for_each(|part| self.feed(part));
    }

    fn forget(&mut self) {
        self.voiced = 0;
        self.unknown.clear();
    }

    fn feed(&mut self, sound: &[f32]) {
        let Some(phrase) = &mut self.phrase else { return };
        phrase.length += sound.len();
        let events = phrase.session.push(sound);
        self.take(events);
    }

    /// Фраза кончилась.
    fn close(&mut self) {
        if !self.unknown.is_empty() {
            self.start(true);
        }
        let Some(phrase) = &mut self.phrase else { return };
        let events = phrase.session.finish();
        self.take(events);
        self.phrase = None;
        self.forget();
        // Тихое начало следующей фразы могло попасть в паузу после этой.
        let extra = self.lead.len().saturating_sub(self.quiet);
        self.lead.drain(..extra);
        self.out.push_str("draft\t\t-1\t\nend\n");
    }

    fn take(&mut self, events: Vec<Event>) {
        for event in events {
            let Some(phrase) = &self.phrase else { return };
            let (from, language) = (phrase.from, phrase.language.clone());
            let late = |words: Vec<Word>| -> Vec<Word> {
                words.into_iter().map(|word| Word { start: word.start + from, end: word.end + from, ..word }).collect()
            };
            match event {
                Event::Commit(words) if !words.is_empty() => {
                    self.count += 1;
                    let mut line = Line { id: self.count, language, words: late(words), parts: Vec::new() };
                    line.parts = self.parts(&line.words);
                    self.tell(&line);
                    self.lines.push_back(line);
                }
                Event::Partial { open, tail } => {
                    let words = late(open.into_iter().chain(tail).collect());
                    let who = self.parts(&words).last().map_or(-1, |part| part.who);
                    let _ = writeln!(self.out, "draft\t{language}\t{who}\t{}", text(&words));
                }
                _ => {}
            }
        }
    }

    /// О людях стало известно больше: недавние слова могли сменить хозяина.
    fn meet(&mut self) {
        let Some(crowd) = &self.crowd else { return };
        let turn = crowd.turn();
        if turn == self.seen {
            return;
        }
        self.seen = turn;
        let before = std::mem::replace(&mut self.known, crowd.known());
        for (who, height) in self.known.heights.iter().filter(|one| !before.heights.contains(one)) {
            let _ = writeln!(self.out, "voice\t{who}\t{height}");
        }
        let mut lines = std::mem::take(&mut self.lines);
        for line in &mut lines {
            let parts = self.parts(&line.words);
            if parts != line.parts {
                line.parts = parts;
                self.tell(line);
            }
        }
        let until = self.known.until as f32 / 100.0;
        lines.retain(|line| line.words.last().is_some_and(|word| word.end > until - SETTLED));
        self.lines = lines;
    }

    fn tell(&mut self, line: &Line) {
        let _ = writeln!(self.out, "said\t{}\t{}", line.id, line.language);
        for part in &line.parts {
            let _ = writeln!(self.out, "part\t{}\t{}\t{}\t{}", part.who, part.from, part.to, part.text);
        }
    }

    /// Делит слова между людьми. Пока неизвестно, кто говорит, хозяин — минус один.
    fn parts(&self, words: &[Word]) -> Vec<Part> {
        let mut owners: Vec<i32> = words
            .iter()
            .map(|word| {
                let (from, to) = ((word.start * 100.0) as i32, (word.end * 100.0) as i32);
                if to > self.known.until { -1 } else { speaker(&self.known.turns, from..to.max(from + 1)).unwrap_or(-1) }
            })
            .collect();
        // Слово без хозяина — того, кто говорил перед ним, а самое первое — следующего.
        for at in 1..owners.len() {
            if owners[at] < 0 { owners[at] = owners[at - 1] }
        }
        for at in (1..owners.len()).rev() {
            if owners[at - 1] < 0 { owners[at - 1] = owners[at] }
        }
        // Одинокое короткое слово посреди чужой речи — ошибка на стыке.
        for at in 1..owners.len().saturating_sub(1) {
            if owners[at - 1] == owners[at + 1] && words[at].end - words[at].start < 0.35 { owners[at] = owners[at - 1] }
        }
        let mut parts: Vec<Part> = Vec::new();
        let mut from = 0;
        for at in 1..=words.len() {
            if at < words.len() && owners[at] == owners[from] { continue }
            let own = &words[from..at];
            let time = |second: f32| (second.max(0.0) * 1000.0) as u32;
            parts.push(Part { who: owners[from], from: time(own[0].start), to: time(own[own.len() - 1].end), text: text(own) });
            from = at;
        }
        parts
    }
}

fn text(words: &[Word]) -> String {
    let mut all = String::new();
    for word in words {
        if !all.is_empty() && !word.join { all.push(' ') }
        all.push_str(&word.text);
    }
    all.replace(['\t', '\n'], " ")
}

impl Drop for Talk {
    fn drop(&mut self) {
        self.phrase = None;
        for models in self.models.values() {
            drop(unsafe { Box::from_raw(*models) });
        }
    }
}

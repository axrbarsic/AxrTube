//! Высота голоса: по ней мужской голос озвучки достаётся мужчине, а женский — женщине.

/// Шаг замера — сотая доля секунды, как у того, кто различает голоса.
const HOP: usize = 40;
/// Окно в 40 мс и границы человеческого голоса, 60–400 Гц, на частоте 4 кГц.
const WINDOW: usize = 160;
const LEAST: usize = 10;
const MOST: usize = 66;
const RATE: f32 = 4_000.0;

#[derive(Default)]
pub struct Pitch {
    hold: Vec<f32>,
    /// Отсчёты, которых не хватило на четвёрку.
    rest: Vec<f32>,
    /// Высота каждые 10 мс, герцы; ноль — голоса нет.
    pub heights: Vec<u16>,
}

impl Pitch {
    /// Ещё звук, 16 кГц.
    pub fn push(&mut self, pcm: &[f32]) {
        self.rest.extend_from_slice(pcm);
        let whole = self.rest.len() / 4 * 4;
        self.hold.extend(self.rest[..whole].chunks_exact(4).map(|four| four.iter().sum::<f32>() / 4.0));
        self.rest.drain(..whole);
        let mut at = 0;
        while at + WINDOW + MOST <= self.hold.len() {
            self.heights.push(height(&self.hold[at..at + WINDOW + MOST]));
            at += HOP;
        }
        self.hold.drain(..at);
    }

    /// Обычная высота голоса в этих отрезках, сотые доли секунды; `None` — голоса мало.
    pub fn usual(&self, spans: impl Iterator<Item = (usize, usize)>) -> Option<u16> {
        let end = self.heights.len();
        let mut heard: Vec<u16> =
            spans.flat_map(|(from, to)| &self.heights[from.min(end)..to.min(end)]).copied().filter(|one| *one > 0).collect();
        if heard.len() < 30 {
            return None;
        }
        let middle = heard.len() / 2;
        Some(*heard.select_nth_unstable(middle).1)
    }
}

fn height(sound: &[f32]) -> u16 {
    let base = &sound[..WINDOW];
    let power: f32 = base.iter().map(|one| one * one).sum();
    if power < WINDOW as f32 * 1e-5 {
        return 0;
    }
    let mut same = [0.0f32; MOST + 1];
    for (lag, slot) in same.iter_mut().enumerate().skip(LEAST) {
        let (mut sum, mut other) = (0.0, 1e-9);
        for (one, two) in base.iter().zip(&sound[lag..]) {
            sum += one * two;
            other += two * two;
        }
        *slot = sum / (power * other).sqrt();
    }
    let best = same.iter().copied().fold(0.0, f32::max);
    if best < 0.6 {
        return 0;
    }
    // Вдвое больший период похож не меньше: нужна первая вершина, а не самая высокая.
    let first = (LEAST + 1..MOST).find(|&lag| same[lag] > best * 0.9 && same[lag] >= same[lag - 1] && same[lag] >= same[lag + 1]);
    first.map_or(0, |lag| (RATE / lag as f32) as u16)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn отличает_низкий_голос_от_высокого() {
        for hz in [95.0f32, 125.0, 210.0, 260.0] {
            let mut pitch = Pitch::default();
            let sound: Vec<f32> = (0..32_000)
                .map(|at| (1..6).map(|k| (at as f32 / 16_000.0 * hz * k as f32 * std::f32::consts::TAU).sin() / k as f32).sum::<f32>() * 0.1)
                .collect();
            sound.chunks(777).for_each(|part| pitch.push(part));
            let found = pitch.usual([(0, 190)].into_iter()).unwrap() as f32;
            assert!((found - hz).abs() < hz * 0.08, "{hz}: {found}");
        }
    }

    #[test]
    fn тишина_и_шум_не_голос() {
        let mut pitch = Pitch::default();
        let mut seed = 7u32;
        pitch.push(&vec![0.0; 16_000]);
        pitch.push(&(0..16_000).map(|_| { seed = seed.wrapping_mul(1_664_525).wrapping_add(1_013_904_223); (seed >> 16) as f32 / 65_536.0 - 0.5 }).collect::<Vec<_>>());
        assert_eq!(pitch.usual([(0, 200)].into_iter()), None);
    }
}

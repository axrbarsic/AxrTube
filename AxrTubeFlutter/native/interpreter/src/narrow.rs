//! Переводит звук в 16 кГц по кускам так, будто он пришёл целиком: на стыках нет щелчков.

use tinyasr::lid::resample;

/// Частота, на которой слушает модель.
pub const RATE: u32 = 16_000;

#[derive(Default)]
pub struct Narrow {
    /// Ещё не переведённый звук, а перед ним `lead` уже переведённых отсчётов для плавного стыка.
    hold: Vec<f32>,
    lead: usize,
    rate: u32,
}

impl Narrow {
    /// Пустой кусок — звук кончился: отдаёт остаток.
    pub fn push(&mut self, pcm: &[f32], rate: u32) -> Vec<f32> {
        let rate = if pcm.is_empty() && self.rate > 0 { self.rate } else { rate };
        if rate == RATE {
            return pcm.to_vec();
        }
        self.rate = rate;
        self.hold.extend_from_slice(pcm);
        let (up, down) = steps(rate);
        // Кусок режется там, где старые и новые отсчёты совпадают.
        let margin = down * 512usize.div_ceil(down);
        let fresh = self.hold.len() - self.lead;
        let body = if pcm.is_empty() { fresh } else { fresh.saturating_sub(margin) / down * down };
        if body == 0 {
            return Vec::new();
        }
        let reach = (self.lead + body + margin).min(self.hold.len());
        let mut out = resample(&self.hold[..reach], rate, RATE);
        out.truncate((self.lead + body) * up / down);
        out.drain(..self.lead * up / down);
        let done = self.lead + body;
        self.lead = done.min(margin);
        self.hold.drain(..done - self.lead);
        out
    }
}

fn steps(rate: u32) -> (usize, usize) {
    let (mut a, mut b) = (rate, RATE);
    while b > 0 {
        (a, b) = (b, a % b);
    }
    ((RATE / a) as usize, (rate / a) as usize)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn по_кускам_выходит_то_же_что_и_целиком() {
        for rate in [44_100, 48_000, 22_050, 24_000, 16_000] {
            let sound: Vec<f32> = (0..rate * 3).map(|at| (at as f32 * 0.05).sin() * 0.5).collect();
            let whole = resample(&sound, rate, RATE);
            let mut narrow = Narrow::default();
            let mut parts: Vec<f32> = sound.chunks(7_777).flat_map(|part| narrow.push(part, rate)).collect();
            parts.extend(narrow.push(&[], rate));
            assert_eq!(parts.len(), whole.len(), "{rate}");
            assert!(parts.iter().zip(&whole).all(|(a, b)| (a - b).abs() < 1e-4), "{rate}");
        }
    }
}

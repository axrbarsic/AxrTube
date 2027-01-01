//! Различает людей в своём потоке: слова на экране его не ждут.

use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;
use std::time::Instant;

use crate::crowd::{Crowd, Step, Turn};
use crate::narrow::RATE;

/// Сколько нового звука ждать, прежде чем смотреть заново.
const STEP: usize = RATE as usize * 2;

#[derive(Clone, Default)]
pub struct Known {
    pub turns: Vec<Turn>,
    pub heights: Vec<(i32, u16)>,
    /// До какого места звук уже рассмотрен, сотые доли секунды.
    pub until: i32,
}

pub struct CrowdLive {
    sound: Option<Sender<Vec<f32>>>,
    known: Arc<Mutex<Known>>,
    turn: Arc<AtomicU32>,
    work: Option<JoinHandle<()>>,
}

impl CrowdLive {
    pub fn open(model: &str) -> Option<CrowdLive> {
        let crowd = Crowd::open(model)?;
        let (sound, more) = channel();
        let (known, turn) = (Arc::new(Mutex::new(Known::default())), Arc::new(AtomicU32::new(0)));
        let (told, mark) = (known.clone(), turn.clone());
        let work = std::thread::Builder::new().stack_size(8 << 20).spawn(move || listen(crowd, more, &told, &mark)).ok()?;
        Some(CrowdLive { sound: Some(sound), known, turn, work: Some(work) })
    }

    pub fn push(&self, pcm: &[f32]) {
        if let Some(sound) = &self.sound {
            let _ = sound.send(pcm.to_vec());
        }
    }

    /// Меняется вместе с тем, что известно о людях.
    pub fn turn(&self) -> u32 {
        self.turn.load(Ordering::Acquire)
    }

    pub fn known(&self) -> Known {
        self.known.lock().map(|known| known.clone()).unwrap_or_default()
    }

    /// Звука больше не будет: дождаться последнего слова.
    pub fn finish(&mut self) {
        self.sound = None;
        if let Some(work) = self.work.take() {
            let _ = work.join();
        }
    }
}

impl Drop for CrowdLive {
    fn drop(&mut self) {
        self.finish();
    }
}

fn listen(mut crowd: Crowd, more: Receiver<Vec<f32>>, known: &Mutex<Known>, turn: &AtomicU32) {
    let (mut fresh, mut all, mut wait) = (Vec::new(), 0, STEP);
    loop {
        let next = more.recv().ok();
        let is_over = next.is_none();
        fresh.extend(next.into_iter().chain(more.try_iter()).flatten());
        if !is_over && fresh.len() < wait {
            continue;
        }
        let clock = Instant::now();
        if !crowd.hear(&fresh, if is_over { Step::End } else { Step::Guess }) {
            return;
        }
        // Медленному телефону — реже: не больше трети времени.
        wait = STEP.max((clock.elapsed().as_secs_f64() * 3.0 * f64::from(RATE)) as usize);
        all += fresh.len();
        fresh.clear();
        if let Ok(mut known) = known.lock() {
            *known = Known { turns: crowd.turns.clone(), heights: crowd.heights(), until: (all / 160) as i32 };
        }
        turn.fetch_add(1, Ordering::Release);
        if is_over {
            return;
        }
    }
}

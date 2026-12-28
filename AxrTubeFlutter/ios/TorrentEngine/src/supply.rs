//! Хватает ли плееру данных. Сам он об остановке узнаёт с опозданием и путает её с собственным долгим шагом,
//! а движок знает точно: плеер просит кусок, которого на телефоне ещё нет.

use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

use librqbit::Session;

static IS_ENOUGH: AtomicBool = AtomicBool::new(false);

/// Фильм читают, и всё, что просят, уже здесь. Спрашивают из главного потока, поэтому ответ готов заранее.
pub fn is_enough() -> bool {
    IS_ENOUGH.load(Ordering::Relaxed)
}

pub async fn watch(session: Arc<Session>) {
    loop {
        let readers: Vec<bool> = session.with_torrents(|all| all.filter_map(|(_, one)| one.is_starving()).collect());
        IS_ENOUGH.store(!readers.is_empty() && !readers.contains(&true), Ordering::Relaxed);
        tokio::time::sleep(Duration::from_millis(250)).await;
    }
}

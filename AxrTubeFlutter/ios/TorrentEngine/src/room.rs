//! Просмотр без закачки: просмотренное стирается само, поэтому длинному фильму хватает небольшого места на телефоне.
//! Серии, которые велено скачать, сюда не относятся.

use std::ffi::CString;
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::sync::atomic::Ordering;
use std::time::{Duration, Instant};

use librqbit::{ManagedTorrent, STREAM_AHEAD, Session};

const MB: u64 = 1 << 20;
/// Телефону остаётся четверть свободного, но не меньше этого.
const RESERVE: u64 = 500 * MB;
/// В тесноте ужимаемся до этого: меньше для плавного просмотра не хватит.
const LEAST: u64 = 160 * MB;
/// На просторе целиком помещается даже большой фильм.
pub const MOST: u64 = 16 * 1024 * MB;
/// Столько остаётся на потом, если фильм давно не смотрят.
const CALM: u64 = 1024 * MB;
const FORGOTTEN: Duration = Duration::from_secs(30 * 60);
/// Меньше вперёд не качаем никогда.
const NEAR: u64 = 32 * MB;

pub fn free(folder: &Path) -> Option<u64> {
    let path = CString::new(folder.as_os_str().as_bytes()).ok()?;
    let mut about = unsafe { std::mem::zeroed::<libc::statvfs>() };
    let answer = unsafe { libc::statvfs(path.as_ptr(), &mut about) };
    (answer == 0).then(|| about.f_bavail as u64 * about.f_frsize as u64)
}

/// Сколько просмотренного можно держать, если столько свободно и столько уже занято им самим.
pub fn budget(free: u64, taken: u64, most: u64) -> u64 {
    let all = free + taken;
    all.saturating_sub(RESERVE.max(all / 4)).clamp(LEAST.min(most), most)
}

/// Примерно половина места идёт на запас вперёд, остальное — на уже просмотренное.
pub fn ahead(budget: u64) -> u64 {
    (budget.saturating_sub(64 * MB) / 2).max(NEAR)
}

pub async fn keep(session: Arc<Session>, folder: PathBuf, most: u64) {
    let mut watched_at = Instant::now();
    loop {
        tokio::time::sleep(Duration::from_secs(1)).await;
        let all: Vec<Arc<ManagedTorrent>> = session.with_torrents(|list| list.map(|(_, one)| one.clone()).collect());
        let taken: u64 = all.iter().map(|one| one.unselected_bytes()).sum();
        let is_busy = all.iter().any(|one| one.is_watched());
        if is_busy {
            watched_at = Instant::now();
        }
        let mut limit = budget(free(&folder).unwrap_or(0), taken, most);
        STREAM_AHEAD.store(ahead(limit), Ordering::Relaxed);
        if watched_at.elapsed() > FORGOTTEN {
            limit = limit.min(CALM);
        }
        if taken <= limit {
            continue;
        }
        for torrent in all {
            // Сначала уходит то, что сейчас не смотрят.
            let share = if is_busy && !torrent.is_watched() { 0 } else { limit };
            match tokio::task::block_in_place(|| torrent.trim(share)) {
                Ok(_) => {}
                Err(error) => eprintln!("[torrents] просмотренное не стёрлось: {error:#}"),
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn room_follows_free_space() {
        assert_eq!(budget(0, 0, MOST), LEAST);
        assert_eq!(budget(1000 * MB, 0, MOST), 500 * MB);
        // Свой запас не съедает сам себя: чем он больше, тем меньше свободно.
        assert_eq!(budget(600 * MB, 400 * MB, MOST), 500 * MB);
        assert_eq!(budget(8000 * MB, 0, MOST), 6000 * MB);
        assert_eq!(budget(7000 * MB, 1000 * MB, MOST), 6000 * MB);
        assert_eq!(budget(100_000 * MB, 0, MOST), MOST);
    }

    #[test]
    fn supply_grows_with_room() {
        assert_eq!(ahead(LEAST), 48 * MB);
        assert_eq!(ahead(90 * MB), NEAR);
        assert_eq!(ahead(6064 * MB), 3000 * MB);
    }
}

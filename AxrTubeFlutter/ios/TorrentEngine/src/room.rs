//! Просмотр без закачки: просмотренное стирается само, поэтому длинному фильму хватает небольшого места на телефоне.
//! Серии, которые велено скачать, сюда не относятся.

use std::ffi::CString;
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Duration;

use librqbit::{ManagedTorrent, Session};

const MB: u64 = 1 << 20;
/// Столько места всегда остаётся телефону.
const RESERVE: u64 = 500 * MB;
/// Меньше для плавного просмотра не хватит, больше держать незачем.
const LEAST: u64 = 160 * MB;
pub const MOST: u64 = 1536 * MB;

pub fn free(folder: &Path) -> Option<u64> {
    let path = CString::new(folder.as_os_str().as_bytes()).ok()?;
    let mut about = unsafe { std::mem::zeroed::<libc::statvfs>() };
    let answer = unsafe { libc::statvfs(path.as_ptr(), &mut about) };
    (answer == 0).then(|| about.f_bavail as u64 * about.f_frsize as u64)
}

/// Сколько просмотренного можно держать, если столько свободно и столько уже занято им самим.
pub fn budget(free: u64, taken: u64, most: u64) -> u64 {
    (free + taken).saturating_sub(RESERVE).clamp(LEAST.min(most), most)
}

pub async fn keep(session: Arc<Session>, folder: PathBuf, most: u64) {
    loop {
        tokio::time::sleep(Duration::from_secs(1)).await;
        let all: Vec<Arc<ManagedTorrent>> = session.with_torrents(|list| list.map(|(_, one)| one.clone()).collect());
        let taken: u64 = all.iter().map(|one| one.unselected_bytes()).sum();
        if taken == 0 {
            continue;
        }
        let limit = budget(free(&folder).unwrap_or(0), taken, most);
        if taken <= limit {
            continue;
        }
        let is_busy = all.iter().any(|one| one.is_watched());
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
        assert_eq!(budget(100_000 * MB, 0, MOST), MOST);
    }
}

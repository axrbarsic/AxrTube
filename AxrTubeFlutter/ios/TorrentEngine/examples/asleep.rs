//! Проба на компьютере: iPhone усыпил приложение и отобрал у движка сеть. Движок обязан это пережить тихо:
//! за перерасход процессора iPhone закрывает приложение.
//! cargo run --release --example asleep -- ПАПКА ПОРТ

use std::{env, mem, thread::sleep, time::Duration};

fn spent() -> f64 {
    let mut about = unsafe { mem::zeroed::<libc::rusage>() };
    unsafe { libc::getrusage(libc::RUSAGE_SELF, &mut about) };
    let seconds = |time: libc::timeval| time.tv_sec as f64 + time.tv_usec as f64 / 1e6;
    seconds(about.ru_utime) + seconds(about.ru_stime)
}

unsafe extern "C" {
    /// Так сеть у спящих приложений отбирает сама система.
    fn pid_shutdown_sockets(pid: i32, level: i32) -> i32;
}

fn main() -> anyhow::Result<()> {
    let args: Vec<String> = env::args().collect();
    axr_torrents::start(axr_torrents::Settings {
        films: format!("{}/films", args[1]).into(),
        state: format!("{}/state", args[1]).into(),
        port: args[2].parse()?,
        pass: "проба".into(),
        upload: 1 << 20,
        net: axr_torrents::Net::Any,
        room: axr_torrents::room::MOST,
    })?;
    sleep(Duration::from_secs(3));
    let answer = unsafe { pid_shutdown_sockets(libc::getpid(), 2) };
    anyhow::ensure!(answer == 0, "систему не уговорили: {}", std::io::Error::last_os_error());
    let before = spent();
    sleep(Duration::from_secs(8));
    let load = (spent() - before) / 8.0;
    println!("процессор: {:.0} %", load * 100.0);
    anyhow::ensure!(load < 0.2, "движок крутится впустую");
    axr_torrents::stop();
    Ok(())
}

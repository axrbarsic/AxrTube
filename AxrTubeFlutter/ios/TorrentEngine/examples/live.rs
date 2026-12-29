//! Проба на компьютере: поднимает движок, через полминуты перезапускает, как после сна телефона, и закрывает.
//! cargo run --example live -- ПАПКА ПОРТ ПАРОЛЬ [МЕГАБАЙТ ДЛЯ ПРОСМОТРЕННОГО] [ДОРОГА: any, none или интерфейс]
//! С последним числом не перезапускается: так проверяют просмотр без закачки.

use std::{env, thread::sleep, time::Duration};

fn main() -> anyhow::Result<()> {
    let args: Vec<String> = env::args().collect();
    let room: Option<u64> = args.get(4).map(|size| size.parse().expect("мегабайты"));
    let start = || {
        axr_torrents::start(axr_torrents::Settings {
            films: format!("{}/films", args[1]).into(),
            state: format!("{}/state", args[1]).into(),
            port: args[2].parse().expect("порт"),
            pass: args[3].clone(),
            upload: 1 << 20,
            net: args.get(5).map_or(axr_torrents::Net::Any, |net| net.clone().into()),
            room: room.map_or(axr_torrents::room::MOST, |size| size << 20),
        })
    };
    start()?;
    println!("поднялся");
    if room.is_some() {
        sleep(Duration::from_secs(100));
        axr_torrents::stop();
        return Ok(());
    }
    sleep(Duration::from_secs(30));
    start()?;
    println!("перезапустился");
    sleep(Duration::from_secs(10));
    axr_torrents::stop();
    println!("закрылся");
    Ok(())
}

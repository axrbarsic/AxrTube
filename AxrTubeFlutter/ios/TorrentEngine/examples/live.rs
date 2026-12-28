//! Проба на компьютере: поднимает движок, через полминуты перезапускает, как после сна телефона, и закрывает.
//! cargo run --example live -- ПАПКА ПОРТ ПАРОЛЬ

use std::{env, thread::sleep, time::Duration};

fn main() -> anyhow::Result<()> {
    let args: Vec<String> = env::args().collect();
    let start = || {
        axr_torrents::start(axr_torrents::Settings {
            films: format!("{}/films", args[1]).into(),
            state: format!("{}/state", args[1]).into(),
            port: args[2].parse().expect("порт"),
            pass: args[3].clone(),
            upload: 1 << 20,
        })
    };
    start()?;
    println!("поднялся");
    sleep(Duration::from_secs(30));
    start()?;
    println!("перезапустился");
    sleep(Duration::from_secs(10));
    axr_torrents::stop();
    println!("закрылся");
    Ok(())
}

//! Тот же движок отдельной программой: для телевизора, где он работает рядом с приложением.
//! Папки, порт и дорога в сеть в аргументах, пароль первой строкой на входе. Вход закрылся — приложения больше нет, уходим.

use std::io::BufRead;

fn main() -> anyhow::Result<()> {
    let args: Vec<String> = std::env::args().collect();
    let [_, films, state, port, net] = args.as_slice() else { anyhow::bail!("нужны две папки, порт и дорога в сеть") };
    let mut lines = std::io::stdin().lock().lines();
    let pass = lines.next().transpose()?.unwrap_or_default();
    axr_torrents::start(axr_torrents::Settings {
        films: films.into(),
        state: state.into(),
        port: port.parse()?,
        pass,
        upload: 512 << 10,
        net: net.clone().into(),
        room: axr_torrents::room::MOST,
    })?;
    println!("готов");
    while lines.next().transpose()?.is_some() {}
    axr_torrents::stop();
    Ok(())
}

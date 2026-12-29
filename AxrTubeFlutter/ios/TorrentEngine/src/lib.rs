//! Движок торрентов rqbit внутри приложения для iPhone. Разговаривает с экранами так же, как отдельная программа на Mac:
//! по HTTP на самом телефоне, поэтому код экранов у них общий.

pub mod room;
pub mod supply;

use std::ffi::{CStr, CString, c_char};
use std::net::{Ipv4Addr, SocketAddr};
use std::num::NonZeroU32;
use std::path::PathBuf;
use std::sync::{Arc, Mutex, Once};
use std::time::Duration;

use anyhow::Context;
use librqbit::api::Api;
use librqbit::http_api::{HttpApi, HttpApiOptions};
use librqbit::limits::LimitsConfig;
use librqbit::{ConnectionOptions, PeerConnectionOptions, Session, SessionOptions, SessionPersistenceConfig};
use librqbit_dualstack_sockets::TcpListener;
use tokio::runtime::Runtime;
use tokio_util::sync::CancellationToken;

struct Engine {
    runtime: Runtime,
    session: Arc<Session>,
    cancel: CancellationToken,
}

static ENGINE: Mutex<Option<Engine>> = Mutex::new(None);
static PROBLEM: Mutex<String> = Mutex::new(String::new());

/// Что и где упало в последний раз: без этого по журналу телефона причину не найти.
static FALL: Mutex<String> = Mutex::new(String::new());
static HOOK: Once = Once::new();

fn remember_falls() {
    std::panic::set_hook(Box::new(|fall| {
        *FALL.lock().unwrap_or_else(|bad| bad.into_inner()) = fall.to_string();
        eprintln!("[torrents] {fall}");
    }));
}

pub struct Settings {
    pub films: PathBuf,
    pub state: PathBuf,
    pub port: u16,
    pub pass: String,
    pub upload: u32,
    pub net: Net,
    /// Сколько просмотренного хранить самое большее.
    pub room: u64,
}

/// Какой дорогой движку можно в сеть.
#[derive(Clone, Debug, PartialEq)]
pub enum Net {
    Any,
    /// Только этот интерфейс: туннель VPN. Пропал он, и другой дороги у движка нет.
    Only(String),
    /// Никакой: отдаёт плееру то, что уже скачано.
    None,
}

impl From<String> for Net {
    fn from(name: String) -> Self {
        match name.as_str() {
            "any" => Net::Any,
            // Просьбу без имени понимаем строго.
            "none" | "" => Net::None,
            _ => Net::Only(name),
        }
    }
}

impl Net {
    /// Без сети привязываем к самому телефону: наружу оттуда не уйдёт ничего. Android привязывать программе не даёт,
    /// там без сети движок просто никого не ищет.
    fn device(&self) -> Option<String> {
        match self {
            _ if !cfg!(target_vendor = "apple") => None,
            Net::Any => None,
            Net::Only(name) => Some(name.clone()),
            Net::None => Some("lo0".into()),
        }
    }
}

pub fn start(settings: Settings) -> anyhow::Result<()> {
    let mut place = ENGINE.lock().unwrap_or_else(|bad| bad.into_inner());
    if let Some(old) = place.take() {
        close(old);
    }
    let runtime = tokio::runtime::Builder::new_multi_thread().worker_threads(3).max_blocking_threads(8).enable_all().build()?;
    let cancel = CancellationToken::new();
    let session = match runtime.block_on(open(settings, cancel.clone())) {
        Ok(session) => session,
        Err(error) => {
            cancel.cancel();
            runtime.shutdown_timeout(Duration::from_secs(1));
            return Err(error);
        }
    };
    *place = Some(Engine { runtime, session, cancel });
    Ok(())
}

async fn open(settings: Settings, cancel: CancellationToken) -> anyhow::Result<Arc<Session>> {
    let options = SessionOptions {
        // Состояние поиска не храним. Входящих не ждём и роутер ни о чём не просим.
        dht: (settings.net != Net::None).then(|| librqbit::DhtSessionConfig { persistence: None, ..Default::default() }),
        disable_trackers: settings.net == Net::None,
        bind_device_name: settings.net.device(),
        listen: None,
        disable_local_service_discovery: true,
        connect: Some(ConnectionOptions {
            peer_opts: Some(PeerConnectionOptions {
                connect_timeout: Some(Duration::from_secs(5)),
                read_write_timeout: Some(Duration::from_secs(45)),
                ..Default::default()
            }),
            ..Default::default()
        }),
        persistence: Some(SessionPersistenceConfig::Json { folder: Some(settings.state) }),
        fastresume: true,
        cancellation_token: Some(cancel.clone()),
        peer_limit: Some(60),
        ratelimits: LimitsConfig { upload_bps: NonZeroU32::new(settings.upload), download_bps: None },
        ..Default::default()
    };
    // Порт занимаем первым: если он не дался, раздачи и не начинались.
    let address = SocketAddr::from((Ipv4Addr::LOCALHOST, settings.port));
    let listener = TcpListener::bind_tcp(address, Default::default()).context("порт занят")?;
    let session = Session::new_with_opts(settings.films.clone(), options).await.context("движок не запустился")?;
    let api = Api::new(session.clone(), None, None);
    let options = HttpApiOptions { basic_auth: Some(("axr".into(), settings.pass)), ..Default::default() };
    let server = HttpApi::new(api, Some(options)).make_http_api_and_run(listener, None);
    let room = room::keep(session.clone(), settings.films, settings.room);
    let supply = supply::watch(session.clone());
    tokio::spawn(async move {
        tokio::select! {
            _ = cancel.cancelled() => {}
            _ = server => {}
            _ = room => {}
            _ = supply => {}
        }
    });
    Ok(session)
}

pub fn stop() {
    if let Some(old) = ENGINE.lock().unwrap_or_else(|bad| bad.into_inner()).take() {
        close(old);
    }
}

fn close(old: Engine) {
    let Engine { runtime, session, cancel } = old;
    // Уснувшая сеть может не ответить: ждём недолго, скачанное уже записано.
    let _ = runtime.block_on(async { tokio::time::timeout(Duration::from_secs(3), session.stop()).await });
    cancel.cancel();
    drop(session);
    runtime.shutdown_timeout(Duration::from_secs(2));
}

unsafe fn text(from: *const c_char) -> String {
    if from.is_null() { String::new() } else { unsafe { CStr::from_ptr(from) }.to_string_lossy().into_owned() }
}

/// # Safety
/// Все строки — обычные строки C, живые на время вызова.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_torrents_start(
    films: *const c_char, state: *const c_char, port: u16, pass: *const c_char, upload: u32,
    net: *const c_char,
) -> i32 {
    let settings = unsafe { Settings { films: text(films).into(), state: text(state).into(), port, pass: text(pass), upload, net: text(net).into(), room: room::MOST } };
    HOOK.call_once(remember_falls);
    // Падение движка не должно уносить с собой приложение.
    let problem = match std::panic::catch_unwind(move || start(settings)) {
        Ok(Ok(())) => return 0,
        Ok(Err(error)) => format!("{error:#}"),
        Err(_) => format!("движок упал при запуске: {}", FALL.lock().unwrap_or_else(|bad| bad.into_inner())),
    };
    *PROBLEM.lock().unwrap_or_else(|bad| bad.into_inner()) = problem;
    1
}

#[unsafe(no_mangle)]
pub extern "C" fn axr_torrents_stop() {
    let _ = std::panic::catch_unwind(stop);
}

#[unsafe(no_mangle)]
pub extern "C" fn axr_torrents_enough() -> i32 {
    supply::is_enough().into()
}

#[unsafe(no_mangle)]
pub extern "C" fn axr_torrents_problem() -> *mut c_char {
    let text = PROBLEM.lock().unwrap_or_else(|bad| bad.into_inner()).replace('\0', " ");
    CString::new(text).unwrap_or_default().into_raw()
}

/// # Safety
/// Только строка из axr_torrents_problem и только один раз.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn axr_torrents_free(text: *mut c_char) {
    if !text.is_null() {
        drop(unsafe { CString::from_raw(text) });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn unnamed_net_is_closed() {
        assert_eq!(Net::from(String::new()), Net::None);
        assert_eq!(Net::from("any".to_string()), Net::Any);
        assert_eq!(Net::from("utun7".to_string()), Net::Only("utun7".into()));
    }
}

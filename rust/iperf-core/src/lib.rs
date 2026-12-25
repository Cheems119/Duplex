#[cfg(target_os = "android")]
mod android;
mod model;
#[cfg(any(windows, target_os = "android"))]
mod process;
mod server;
mod storage;
use model::{Config, Snapshot, Stage};
use serde_json::{json, Value};
pub use server::{start_server, stop_server, watch_server};
use std::{
    fs,
    net::{Ipv4Addr, TcpListener, UdpSocket},
    path::PathBuf,
    sync::{LazyLock, Mutex, OnceLock},
    time::{SystemTime, UNIX_EPOCH},
};

type Listener = Box<dyn Fn(String) -> bool + Send>;
#[derive(Default)]
struct State {
    current: Option<Snapshot>,
    listeners: Vec<Listener>,
    unsaved: Vec<Snapshot>,
    server: server::Server,
}
impl State {
    fn publish(&mut self) {
        let Some(snap) = &self.current else {
            return;
        };
        let message = serde_json::to_string(snap).unwrap();
        self.listeners.retain(|f| f(message.clone()));
    }
}
static STATE: LazyLock<Mutex<State>> = LazyLock::new(Default::default);
static DIRECTORY: OnceLock<PathBuf> = OnceLock::new();
static DISK: Mutex<()> = Mutex::new(());
fn history() -> PathBuf {
    DIRECTORY.get().unwrap().join("history")
}
fn io_error(_: impl std::fmt::Display) -> String {
    "storage".into()
}

pub fn initialize(directory: String) -> Result<String, String> {
    let root = PathBuf::from(directory);
    if DIRECTORY.set(root.clone()).is_ok() {
        storage::recover(&history()).map_err(io_error)?;
    }
    let prefs = fs::read(root.join("preferences.json"))
        .ok()
        .and_then(|data| serde_json::from_slice::<Value>(&data).ok());
    Ok(json!({"preferences":prefs,"capabilities":{"client":cfg!(any(windows,target_os="android")),"server":cfg!(any(windows,target_os="android")),"realtime":cfg!(any(windows,target_os="android")),"version":"3.21","maxSeconds":60}}).to_string())
}
pub fn save_preferences(data: &str) -> Result<(), String> {
    serde_json::from_str::<Value>(data).map_err(io_error)?;
    let _lock = DISK.lock().unwrap();
    storage::write(
        &DIRECTORY.get().unwrap().join("preferences.json"),
        data.as_bytes(),
    )
    .map_err(io_error)
}
pub fn watch(listener: impl Fn(String) -> bool + Send + 'static) {
    let mut state = STATE.lock().unwrap();
    if let Some(s) = &state.current {
        listener(serde_json::to_string(s).unwrap());
    } else {
        listener("null".into());
    }
    state.listeners.push(Box::new(listener));
}
pub fn start(data: &str) -> Result<String, String> {
    launch(serde_json::from_str(data).map_err(|_| "config")?, None)
}

// Only held by the worker thread. Never serialize the session cookie.
struct Invitation {
    key: String,
    listen: Option<String>,
    peer: String,
    params: String,
}

fn local_v4(ip: Ipv4Addr) -> bool {
    ip.is_private() || ip.is_link_local()
}

// Ask the OS which local address routes to the control peer. UDP connect
// selects the route without sending a packet. Never bind an address supplied
// by the remote app, or advertise a port until iperf confirms LISTENING.
fn select_endpoint(peer: Ipv4Addr) -> Result<(String, u16), String> {
    let route = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)).map_err(|_| "network")?;
    route.connect((peer, 45282)).map_err(|_| "network")?;
    let std::net::IpAddr::V4(ip) = route.local_addr().map_err(|_| "network")?.ip() else {
        return Err("network".into());
    };
    if !local_v4(ip) {
        return Err("network".into());
    }
    let socket = TcpListener::bind((ip, 0)).map_err(|_| "network")?;
    let port = socket.local_addr().map_err(|_| "network")?.port();
    Ok((ip.to_string(), port))
}

pub fn start_cooperative(data: &str, key: String, serve: bool) -> Result<String, String> {
    let mut config: Config = serde_json::from_str(data).map_err(|_| "config")?;
    let address = config.host.parse::<Ipv4Addr>().map_err(|_| "config")?;
    let o = &config.options;
    if !local_v4(address)
        || key.len() != 36
        || !key.bytes().all(|b| b.is_ascii_hexdigit())
        || o.bind.is_some()
        || o.local_port.is_some()
        || (!serve && config.port < 1024)
    {
        return Err("config".into());
    }
    let listen = if serve {
        let (ip, port) = select_endpoint(address)?;
        config.port = port;
        Some(ip)
    } else {
        None
    };
    config.validate()?;
    let params = format!(
        "{}/{}/{}/{}/{}/{}/{}",
        o.udp as u8,
        config.reverse as u8,
        o.bidir as u8,
        config.seconds,
        o.omit,
        o.parallel,
        o.bitrate.unwrap_or_default() / u64::from(o.parallel)
    );
    let peer = config.host.clone();
    launch(
        config,
        Some(Invitation {
            key,
            listen,
            peer,
            params,
        }),
    )
}

fn launch(config: Config, invitation: Option<Invitation>) -> Result<String, String> {
    if !cfg!(any(windows, target_os = "android")) {
        return Err("unsupported".into());
    }
    config.validate()?;
    let mut state = STATE.lock().unwrap();
    if state.server.active() || state.current.as_ref().is_some_and(|s| s.stage.active()) {
        return Err("busy".into());
    }
    let now = SystemTime::now().duration_since(UNIX_EPOCH).unwrap();
    let id = format!("{}-{}", now.as_nanos(), std::process::id());
    let mut s = Snapshot::new(config.clone(), now.as_millis() as u64, id.clone());
    s.cooperative = invitation.is_some();
    s.responder = invitation.as_ref().is_some_and(|i| i.listen.is_some());
    if s.responder && !config.options.bidir {
        s.config.reverse = !config.reverse;
    }
    let _ = storage::write(
        &history().join(format!("{id}.running")),
        &serde_json::to_vec(&s).unwrap(),
    );
    state.current = Some(s);
    state.publish();
    std::thread::spawn(move || {
        #[cfg(any(windows, target_os = "android"))]
        let exit = process::engine().map_err(|_| "engine").and_then(|p| {
            let args = match invitation.as_ref().and_then(|i| i.listen.as_ref()) {
                Some(address) => vec![
                    "-s".into(),
                    "-1".into(),
                    "-4".into(),
                    "-B".into(),
                    address.clone(),
                    "-p".into(),
                    config.port.to_string(),
                    "-i".into(),
                    format!("{:.3}", config.options.interval_ms as f64 / 1000.),
                    "--json-stream".into(),
                    "--forceflush".into(),
                ],
                None => config.args(),
            };
            process::run(
                &p,
                &args,
                Some(config.timeout()),
                invitation.as_ref(),
                |_, line| {
                    let mut state = STATE.lock().unwrap();
                    let s = state.current.as_mut().unwrap();
                    if s.stage == Stage::Cancelling {
                        return true;
                    }
                    if line.and_then(|line| s.event(line)).is_some() {
                        s.revision += 1;
                        state.publish();
                    }
                    false
                },
            )
        });
        #[cfg(not(any(windows, target_os = "android")))]
        let exit = Err("unsupported");
        let mut state = STATE.lock().unwrap();
        let s = state.current.as_mut().unwrap();
        s.finish(exit);
        let _lock = DISK.lock().unwrap();
        if storage::store(&history(), s).is_err() {
            s.saved = false;
            let copy = s.clone();
            state.unsaved.push(copy);
        }
        state.publish();
    });
    Ok(id)
}
pub fn cancel(id: &str) {
    let mut state = STATE.lock().unwrap();
    if let Some(s) = state
        .current
        .as_mut()
        .filter(|s| s.id == id && s.stage.active() && s.stage != Stage::Cancelling)
    {
        s.stage = Stage::Cancelling;
        s.revision += 1;
        state.publish();
    }
}
pub fn list_history(offset: usize) -> Result<String, String> {
    let mut items = STATE.lock().unwrap().unsaved.clone();
    for path in storage::files(&history()).map_err(io_error)? {
        if let Some(s) = fs::read(path)
            .ok()
            .and_then(|b| serde_json::from_slice::<Snapshot>(&b).ok())
        {
            items.push(s);
        }
    }
    items.sort_by(|a, b| b.id.cmp(&a.id));
    items.dedup_by(|a, b| a.id == b.id);
    let mut page: Vec<_> = items.into_iter().skip(offset).take(20).collect();
    for s in &mut page {
        s.flow.samples.clear();
        if let Some(download) = &mut s.download {
            download.samples.clear();
        }
    }
    serde_json::to_string(&page).map_err(io_error)
}
pub fn result(id: &str) -> Result<String, String> {
    if let Some(s) = STATE.lock().unwrap().unsaved.iter().find(|s| s.id == id) {
        return serde_json::to_string(s).map_err(io_error);
    }
    fs::read_to_string(storage::path(&history(), id)?).map_err(io_error)
}
pub fn set_history_note(id: &str, note: &str) -> Result<(), String> {
    // Only persisted records are editable. Serialise with delete and retention.
    let _lock = DISK.lock().unwrap();
    storage::set_note(&history(), id, note)
}
pub fn delete_result(id: &str) -> Result<(), String> {
    let mut state = STATE.lock().unwrap();
    if state
        .current
        .as_ref()
        .is_some_and(|s| s.id == id && s.stage.active())
    {
        return Err("busy".into());
    }
    let _lock = DISK.lock().unwrap();
    let p = storage::path(&history(), id)?;
    if p.exists() {
        fs::remove_file(p).map_err(io_error)?;
    }
    let _ = fs::remove_file(history().join(format!("{id}.running")));
    state.unsaved.retain(|s| s.id != id);
    Ok(())
}
pub fn retry_save(id: &str) -> Result<(), String> {
    let mut state = STATE.lock().unwrap();
    let _lock = DISK.lock().unwrap();
    if let Some(mut s) = state.unsaved.iter().find(|s| s.id == id).cloned() {
        s.saved = true;
        s.revision += 1;
        storage::store(&history(), &s).map_err(io_error)?;
        state.unsaved.retain(|v| v.id != id);
        if state.current.as_ref().is_some_and(|v| v.id == id) {
            state.current = Some(s);
            state.publish();
        }
    }
    Ok(())
}

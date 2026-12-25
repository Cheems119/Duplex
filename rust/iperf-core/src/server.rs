use super::{Listener, STATE};
use serde_json::{json, Value};
use std::{
    net::Ipv4Addr,
    time::{Duration, Instant},
};

#[derive(Default)]
pub(super) struct Server {
    status: &'static str,
    address: String,
    port: u16,
    session: u64,
    peer: Option<String>,
    reverse: bool,
    bidir: bool,
    protocol: String,
    bps: Option<f64>,
    send_bps: Option<f64>,
    listeners: Vec<Listener>,
}
impl Server {
    pub(super) fn active(&self) -> bool {
        matches!(
            self.status,
            "starting" | "listening" | "running" | "stopping"
        )
    }
    fn message(&self) -> String {
        json!({"status":self.status,"host":self.address,"port":self.port,"session":self.session,"peer":self.peer,"reverse":self.reverse,"bidir":self.bidir,"protocol":self.protocol,"bps":self.bps,"sendBps":self.send_bps}).to_string()
    }
    fn set(&mut self, status: &'static str) {
        self.status = status;
        let message = self.message();
        self.listeners.retain(|send| send(message.clone()));
    }
    fn event(&mut self, line: &str) {
        let Ok(v) = serde_json::from_str::<Value>(line) else {
            return;
        };
        let data = &v["data"];
        match v["event"].as_str() {
            Some("start") => {
                self.session += 1;
                self.peer = data["accepted_connection"]["host"]
                    .as_str()
                    .map(str::to_owned);
                self.reverse = data["test_start"]["reverse"] == 1;
                self.bidir = data["test_start"]["bidir"] == 1;
                self.protocol = data["test_start"]["protocol"]
                    .as_str()
                    .unwrap_or_default()
                    .into();
                self.bps = None;
                self.send_bps = None;
                self.set("running");
            }
            Some("interval") if self.status == "running" => {
                if data["sum"]["omitted"] == true {
                    return;
                }
                self.bps = data["sum"]["bits_per_second"].as_f64();
                self.send_bps = data["sum_bidir_reverse"]["bits_per_second"].as_f64();
                self.set("running");
            }
            Some("end" | "error") if self.status == "running" => {
                self.bps = None;
                self.send_bps = None;
                self.peer = None;
                self.set("listening");
            }
            _ => {}
        }
    }
}
pub fn watch_server(send: impl Fn(String) -> bool + Send + 'static) {
    let mut state = STATE.lock().unwrap();
    send(state.server.message());
    state.server.listeners.push(Box::new(send));
}
pub fn stop_server() {
    let mut state = STATE.lock().unwrap();
    if state.server.active() {
        state.server.set("stopping");
    }
}
pub fn start_server(host: String, port: u16) -> Result<(), String> {
    let addr = host.parse::<Ipv4Addr>().map_err(|_| "config")?;
    if !(addr.is_private() || addr.is_loopback() || addr.is_link_local()) || port == 0 {
        return Err("config".into());
    }
    if !cfg!(any(windows, target_os = "android")) {
        return Err("unsupported".into());
    }
    let mut state = STATE.lock().unwrap();
    if state.server.active() || state.current.as_ref().is_some_and(|s| s.stage.active()) {
        return Err("busy".into());
    }
    state.server.address = host.clone();
    state.server.port = port;
    state.server.peer = None;
    state.server.bps = None;
    state.server.send_bps = None;
    state.server.set("starting");
    #[cfg(any(windows, target_os = "android"))]
    std::thread::spawn(move || {
        let args = vec![
            "-s".into(),
            "-4".into(),
            "-B".into(),
            host,
            "-p".into(),
            port.to_string(),
            "--json-stream".into(),
            "--forceflush".into(),
        ];
        let began = Instant::now();
        let exit = super::process::engine()
            .map_err(|_| "engine")
            .and_then(|exe| {
                super::process::run(&exe, &args, None, None, |pid, line| {
                    let mut state = STATE.lock().unwrap();
                    let s = &mut state.server;
                    if s.status == "stopping" {
                        return true;
                    }
                    if let Some(line) = line {
                        s.event(line)
                    }
                    if pid != 0 && s.status == "starting" {
                        #[cfg(windows)]
                        let ready = listening(pid, port);
                        #[cfg(target_os = "android")]
                        let ready = line.is_some_and(|s| s.trim() == "LISTENING");
                        if ready {
                            s.set("listening")
                        } else if began.elapsed() > Duration::from_secs(5) {
                            return true;
                        }
                    }
                    false
                })
            });
        let mut state = STATE.lock().unwrap();
        let stopped = state.server.status == "stopping" && exit != Err("cleanup");
        state.server.set(if stopped { "idle" } else { "failed" });
    });
    Ok(())
}

#[cfg(windows)]
fn listening(pid: u32, port: u16) -> bool {
    use windows_sys::Win32::NetworkManagement::IpHelper::{
        GetTcpTable2, MIB_TCPROW2, MIB_TCP_STATE_LISTEN,
    };
    // Observe the owned socket locally. No extra connection to the listener.
    let mut len = 0;
    unsafe {
        GetTcpTable2(std::ptr::null_mut(), &mut len, 0);
    }
    if !(4..=16 * 1024 * 1024).contains(&len) {
        return false;
    }
    let mut words = vec![0u32; (len as usize).div_ceil(4)];
    // SAFETY: Windows supplies the buffer length. Rows are DWORD-aligned
    // and the reported count is checked against the allocation before access.
    unsafe {
        if GetTcpTable2(words.as_mut_ptr().cast(), &mut len, 0) != 0 {
            return false;
        }
        let n = words[0] as usize;
        if n * std::mem::size_of::<MIB_TCPROW2>() > (words.len() - 1) * 4 {
            return false;
        }
        let rows = std::slice::from_raw_parts(words.as_ptr().add(1).cast::<MIB_TCPROW2>(), n);
        rows.iter().any(|r| {
            r.dwOwningPid == pid
                && r.dwState == MIB_TCP_STATE_LISTEN as u32
                && u16::from_be(r.dwLocalPort as u16) == port
        })
    }
}

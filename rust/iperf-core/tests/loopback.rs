#![cfg(windows)]
use iperf_core::*;
use serde_json::{json, Value};
use std::{
    fs,
    process::{Child, Command, Stdio},
    sync::mpsc::channel,
    time::Duration,
};

struct Peer(Child);
fn handles() -> u32 {
    use windows_sys::Win32::System::Threading::{GetCurrentProcess, GetProcessHandleCount};
    let mut count = 0;
    // SAFETY: the pseudo handle is valid for this process, and count is writable.
    assert_ne!(
        unsafe { GetProcessHandleCount(GetCurrentProcess(), &mut count) },
        0
    );
    count
}
impl Drop for Peer {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

#[test]
#[ignore = "requires pinned iperf3.exe and cygwin1.dll beside the test executable"]
fn loopback() {
    let exe = std::env::current_exe()
        .unwrap()
        .with_file_name("iperf3.exe");
    let mut peer = Peer(
        Command::new(exe)
            .args(["-s", "-B", "127.0.0.1", "-p", "45292"])
            .stdout(Stdio::null())
            .spawn()
            .unwrap(),
    );
    std::thread::sleep(Duration::from_millis(500));
    assert!(peer.0.try_wait().unwrap().is_none());
    let directory = std::env::temp_dir().join(format!(
        "iperf-check-{}-{}",
        std::process::id(),
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_millis()
    ));
    initialize(directory.to_string_lossy().into_owned()).unwrap();
    let (tx, rx) = channel();
    watch(move |s| tx.send(serde_json::from_str::<Value>(&s).unwrap()).is_ok());
    assert!(rx.recv().unwrap().is_null());
    let count = std::env::var("IPERF_CYCLES")
        .ok()
        .and_then(|s| s.parse().ok())
        .unwrap_or(1usize);
    let mut previous = String::new();
    let mut baseline = 0;
    for i in 0..count + 2 {
        let stop = i > 0 && i <= count;
        let cfg=json!({"host":"127.0.0.1","name":"loopback","port":45292,"reverse":i==count+1,"seconds":2}).to_string();
        let id = start(&cfg).unwrap();
        assert!(start(&cfg).is_err());
        cancel(&previous);
        let mut last = 0;
        let mut sampled = false;
        loop {
            let s = rx.recv_timeout(Duration::from_secs(18)).unwrap();
            assert_eq!(s["id"], id);
            let revision = s["revision"].as_u64().unwrap();
            assert!(revision > last);
            last = revision;
            let stage = s["stage"].as_str().unwrap();
            if stage == "running" && !s["samples"].as_array().unwrap().is_empty() {
                sampled = true
            }
            if stop
                && ((i % 3 == 1 && sampled)
                    || (i % 3 == 2 && stage == "starting")
                    || (i % 3 == 0 && stage == "finishing"))
            {
                cancel(&id);
                cancel(&id);
            }
            if matches!(stage, "cancelled" | "completed" | "failed") {
                println!("{i} {stage} rev={last} sampled={sampled}");
                if stop && i % 3 != 0 {
                    assert_eq!(stage, "cancelled", "{s}")
                } else {
                    assert!(stage == "completed" || stop && stage == "cancelled", "{s}");
                    assert!(sampled);
                }
                assert!(s["saved"].as_bool().unwrap());
                assert!(result(&id).is_ok());
                break;
            }
        }
        previous = id;
        std::thread::sleep(Duration::from_millis(180));
        if i == 0 {
            baseline = handles();
        }
        if i % 10 == 0 || i == count + 1 {
            println!("cycle={i} handles={}", handles());
            assert!(handles() <= baseline + 5);
        }
    }
    assert_eq!(
        serde_json::from_str::<Vec<Value>>(&list_history(0).unwrap())
            .unwrap()
            .len(),
        (count + 2).min(20)
    );
    delete_result(&previous).unwrap();
    assert!(result(&previous).is_err());
    drop(peer);
    for p in fs::read_dir(directory.join("history")).unwrap() {
        fs::remove_file(p.unwrap().path()).unwrap()
    }
    fs::remove_dir(directory.join("history")).unwrap();
    fs::remove_dir(directory).unwrap();
}

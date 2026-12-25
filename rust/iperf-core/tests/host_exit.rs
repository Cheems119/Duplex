#![cfg(windows)]
use iperf_core::{start_server, watch_server};
use std::{
    io::{BufRead, BufReader},
    net::TcpListener,
    process::{Command, Stdio},
    sync::mpsc::channel,
    time::Duration,
};

#[test]
#[ignore = "isolated helper for kill_on_host_exit"]
fn listener_host() {
    if std::env::var_os("IPERF_LISTENER_HELPER").is_none() {
        return;
    }
    let (tx, rx) = channel();
    watch_server(move |msg| tx.send(msg).is_ok());
    start_server("127.0.0.1".into(), 45297).unwrap();
    loop {
        let event = rx.recv_timeout(Duration::from_secs(7)).unwrap();
        if event.contains("failed") {
            panic!("cannot start listener")
        }
        if event.contains("listening") {
            break;
        }
    }
    println!("OWNED_LISTENER_READY");
    std::thread::sleep(Duration::from_secs(15));
}
#[test]
#[ignore = "requires pinned iperf3 next to test executable"]
fn kill_on_host_exit() {
    let mut host = Command::new(std::env::current_exe().unwrap())
        .args(["--ignored", "--exact", "listener_host", "--nocapture"])
        .env("IPERF_LISTENER_HELPER", "1")
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    let ready = BufReader::new(host.stdout.take().unwrap())
        .lines()
        .map_while(Result::ok)
        .any(|line| line.contains("OWNED_LISTENER_READY"));
    assert!(ready);
    let bound = TcpListener::bind(("127.0.0.1", 45297)).is_err();
    host.kill().unwrap();
    host.wait().unwrap();
    assert!(bound);
    for _ in 0..50 {
        if TcpListener::bind(("127.0.0.1", 45297)).is_ok() {
            return;
        }
        std::thread::sleep(Duration::from_millis(20));
    }
    panic!("listener still active after job closed")
}

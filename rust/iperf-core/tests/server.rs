#![cfg(windows)]
use iperf_core::*;
use serde_json::Value;
use std::{
    net::TcpListener,
    process::{Command, Stdio},
    sync::mpsc::channel,
    time::Duration,
};
#[test]
#[ignore = "uses the pinned local iperf3 build"]
fn server() {
    let (tx, rx) = channel();
    watch_server(move |s| tx.send(serde_json::from_str::<Value>(&s).unwrap()).is_ok());
    let wait = |status: &str| {
        for _ in 0..10 {
            let v = rx.recv_timeout(Duration::from_secs(7)).unwrap();
            if v["status"] == status {
                return v;
            }
        }
        panic!("missing {status}")
    };
    let host = "127.0.0.1";
    let port = 45295;
    assert!(start_server("0.0.0.0".into(), port).is_err());
    let bound = TcpListener::bind((host, port)).unwrap();
    start_server(host.into(), port).unwrap();
    wait("failed");
    drop(bound);
    start_server(host.into(), port).unwrap();
    wait("listening");
    assert!(start_server(host.into(), port + 1).is_err());
    assert_eq!(
        start(r#"{"name":"self","host":"127.0.0.1","port":45295,"seconds":1,"reverse":false}"#)
            .unwrap_err(),
        "busy"
    );
    let exe = std::env::current_exe()
        .unwrap()
        .with_file_name("iperf3.exe");
    for (i, (udp, reverse, bidir)) in [
        (false, false, false),
        (false, true, false),
        (true, false, false),
        (true, true, false),
        (true, false, true),
    ]
    .into_iter()
    .enumerate()
    {
        let mut cmd = Command::new(&exe);
        cmd.args([
            "-c",
            host,
            "-p",
            "45295",
            "-t",
            "2",
            "--json-stream",
            "--forceflush",
        ])
        .stdout(Stdio::piped());
        if udp {
            cmd.args(["-u", "-P", "4", "-b", "2500000"]);
        }
        if reverse {
            cmd.arg("-R");
        }
        if bidir {
            cmd.arg("--bidir");
        }
        let client = cmd.spawn().unwrap();
        let first = wait("running");
        assert_eq!(first["session"], i + 1);
        assert_eq!(first["reverse"], reverse);
        assert_eq!(first["bidir"], bidir);
        assert_eq!(first["protocol"], if udp { "UDP" } else { "TCP" });
        let interval = wait("running");
        assert!(interval["bps"].as_f64().unwrap() > 0.);
        if bidir {
            assert!(interval["sendBps"].as_f64().unwrap() > 0.);
        }
        let output = client.wait_with_output().unwrap();
        assert!(
            output.status.success(),
            "{}",
            String::from_utf8_lossy(&output.stderr)
        );
        let events: Vec<Value> = String::from_utf8_lossy(&output.stdout)
            .lines()
            .filter_map(|line| serde_json::from_str(line).ok())
            .collect();
        let start = events.iter().find(|v| v["event"] == "start").unwrap();
        let end = events.iter().find(|v| v["event"] == "end").unwrap();
        assert_eq!(
            start["data"]["connected"].as_array().unwrap().len(),
            if bidir {
                8
            } else if udp {
                4
            } else {
                1
            }
        );
        assert!(
            end["data"]["sum_received"]["bits_per_second"]
                .as_f64()
                .unwrap()
                > 0.
        );
        if bidir {
            assert!(
                end["data"]["sum_received_bidir_reverse"]["bits_per_second"]
                    .as_f64()
                    .unwrap()
                    > 0.
            );
        }
        println!(
            "{} reverse={reverse} bidir={bidir} received={} opposite={}",
            first["protocol"],
            end["data"]["sum_received"]["bits_per_second"],
            end["data"]["sum_received_bidir_reverse"]["bits_per_second"]
        );
        wait("listening");
    }
    stop_server();
    wait("idle");
    let _rebound = TcpListener::bind((host, port)).unwrap();
}

#[test]
#[ignore = "requires IPERF_WIFI_HOST and a Wi-Fi client to run the three UDP cases"]
fn wifi_server() {
    let host = std::env::var("IPERF_WIFI_HOST").unwrap();
    let port = 45463;
    let (tx, rx) = channel();
    watch_server(move |s| tx.send(serde_json::from_str::<Value>(&s).unwrap()).is_ok());
    let next = || rx.recv_timeout(Duration::from_secs(60)).unwrap();
    start_server(host.clone(), port).unwrap();
    loop {
        let status = next();
        assert_ne!(status["status"], "failed", "Wi-Fi listener failed");
        if status["status"] == "listening" {
            break;
        }
    }
    println!("WIFI_READY {host}:{port}");
    for (i, (reverse, bidir)) in [(false, false), (true, false), (false, true)]
        .into_iter()
        .enumerate()
    {
        let mut sampled = false;
        loop {
            let status = next();
            assert_ne!(status["status"], "failed");
            assert_eq!(status["session"], i + 1);
            if status["status"] == "listening" {
                break;
            }
            assert_eq!(status["protocol"], "UDP");
            assert_eq!(status["reverse"], reverse);
            assert_eq!(status["bidir"], bidir);
            if let Some(rate) = status["bps"].as_f64() {
                assert!(rate > 0.);
                if bidir {
                    assert!(status["sendBps"].as_f64().unwrap() > 0.);
                }
                if !sampled {
                    println!(
                        "WIFI_SAMPLE reverse={reverse} bidir={bidir} bps={rate} send={}",
                        status["sendBps"]
                    );
                }
                sampled = true;
            }
        }
        assert!(sampled, "missing live server sample");
    }
    stop_server();
    while next()["status"] != "idle" {}
    let _rebound = TcpListener::bind((host, port)).unwrap();
    println!("WIFI_SERVER_PASSED");
}

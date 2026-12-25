use std::io::{BufRead, BufReader, Read};
#[cfg(windows)]
use std::os::windows::{
    io::{AsRawHandle, FromRawHandle, OwnedHandle},
    process::CommandExt,
};
use std::{
    path::Path,
    process::{Command, Stdio},
    sync::mpsc::{sync_channel, SyncSender},
    thread,
    time::{Duration, Instant},
};
#[cfg(windows)]
use std::{process::Child, ptr::null};
#[cfg(windows)]
use windows_sys::Win32::System::{
    Console::{GenerateConsoleCtrlEvent, CTRL_BREAK_EVENT},
    JobObjects::*,
    Threading::{CREATE_NEW_PROCESS_GROUP, CREATE_NO_WINDOW},
};

#[cfg(windows)]
pub fn engine() -> std::io::Result<std::path::PathBuf> {
    Ok(std::env::current_exe()?.with_file_name("iperf3.exe"))
}
#[cfg(target_os = "android")]
pub use crate::android::engine;

#[cfg(windows)]
fn bind(child: &Child) -> Option<OwnedHandle> {
    // SAFETY: both handles are alive through assignment; the unnamed job is
    // exclusively owned here. Closing it on any exit terminates its children.
    unsafe {
        let raw = CreateJobObjectW(null(), null());
        if raw.is_null() {
            return None;
        }
        let job = OwnedHandle::from_raw_handle(raw);
        let mut info = JOBOBJECT_EXTENDED_LIMIT_INFORMATION::default();
        info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        if SetInformationJobObject(
            raw,
            JobObjectExtendedLimitInformation,
            (&info as *const JOBOBJECT_EXTENDED_LIMIT_INFORMATION).cast(),
            std::mem::size_of_val(&info) as u32,
        ) == 0
            || AssignProcessToJobObject(raw, child.as_raw_handle()) == 0
        {
            return None;
        }
        Some(job)
    }
}
fn read_events(stdout: impl Read, tx: SyncSender<String>) {
    let mut input = BufReader::new(stdout);
    loop {
        let mut line = Vec::new();
        match input.by_ref().take(65537).read_until(b'\n', &mut line) {
            Ok(0) | Err(_) => break,
            _ if line.len() > 65536 => {
                let _ = input.skip_until(b'\n');
            }
            _ => {
                if let Ok(text) = String::from_utf8(line) {
                    if tx.send(text).is_err() {
                        break;
                    }
                }
            }
        }
    }
}

pub fn run(
    exe: &Path,
    args: &[String],
    timeout_secs: Option<u64>,
    invitation: Option<&crate::Invitation>,
    mut update: impl FnMut(u32, Option<&str>) -> bool,
) -> Result<(), &'static str> {
    if update(0, None) {
        return Ok(());
    }
    let mut cmd = Command::new(exe);
    cmd.env_remove("IPERF_GUI_COOKIE")
        .env_remove("IPERF_GUI_PEER")
        .env_remove("IPERF_GUI_PARAMS");
    if let Some(i) = invitation {
        cmd.env("IPERF_GUI_COOKIE", &i.key);
        if i.listen.is_some() {
            cmd.env("IPERF_GUI_PEER", &i.peer)
                .env("IPERF_GUI_PARAMS", &i.params);
        }
    }
    #[cfg(windows)]
    cmd.creation_flags(CREATE_NEW_PROCESS_GROUP | CREATE_NO_WINDOW);
    #[cfg(target_os = "android")]
    crate::android::configure(&mut cmd);
    let mut child = cmd
        .args(args)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|_| "engine")?;
    #[cfg(windows)]
    let Some(_job) = bind(&child) else {
        let _ = child.kill();
        let _ = child.wait();
        return Err("engine");
    };
    let (tx, rx) = sync_channel(16);
    let out = child.stdout.take().unwrap();
    let mut err = child.stderr.take().unwrap();
    let reader = thread::spawn(move || read_events(out, tx));
    let drain = thread::spawn(move || std::io::copy(&mut err, &mut std::io::sink()));
    let deadline = timeout_secs.map(|secs| Instant::now() + Duration::from_secs(secs));
    let mut stopped = None;
    let mut timeout = false;
    let status = loop {
        let line = rx.recv_timeout(Duration::from_millis(40));
        let cancel = update(child.id(), line.as_deref().ok());
        if let Ok(Some(code)) = child.try_wait() {
            break Ok(code);
        }
        if stopped.is_none()
            && (cancel || deadline.is_some_and(|deadline| Instant::now() >= deadline))
        {
            timeout = !cancel;
            // Only signal this child's new process group. GUI processes may have
            // no attached console, in which case fall back to the owned handle.
            #[cfg(target_os = "android")]
            let sent = crate::android::interrupt(&child);
            #[cfg(windows)]
            let sent = unsafe { GenerateConsoleCtrlEvent(CTRL_BREAK_EVENT, child.id()) } != 0;
            stopped = Some(Instant::now() + Duration::from_millis(if sent { 350 } else { 0 }));
        }
        if stopped.is_some_and(|until| Instant::now() >= until) {
            let _ = child.kill();
            break child.wait();
        }
        if line.is_err() && !matches!(line, Err(std::sync::mpsc::RecvTimeoutError::Timeout)) {
            thread::sleep(Duration::from_millis(10))
        }
    };
    #[cfg(windows)]
    drop(_job);
    for line in rx {
        update(child.id(), Some(&line));
    }
    reader.join().map_err(|_| "engine")?;
    let _ = drain.join();
    if !status.map_err(|_| "cleanup")?.success() {
        return Err(if timeout { "timeout" } else { "incomplete" });
    }
    if timeout {
        return Err("timeout");
    }
    Ok(())
}

use std::{
    ffi::CStr,
    io,
    os::unix::{ffi::OsStrExt, process::CommandExt},
    path::PathBuf,
    process::{Child, Command},
};

// Android extracts both the FRB library and the signed PIE into nativeLibraryDir.
// Resolve next to our own loaded library, never in app-writable storage.
pub fn engine() -> io::Result<PathBuf> {
    unsafe {
        let mut info: libc::Dl_info = std::mem::zeroed();
        if libc::dladdr(engine as *const () as *const _, &mut info) == 0 || info.dli_fname.is_null()
        {
            return Err(io::ErrorKind::NotFound.into());
        }
        let path = std::ffi::OsStr::from_bytes(CStr::from_ptr(info.dli_fname).to_bytes());
        Ok(PathBuf::from(path).with_file_name("libiperf_worker.so"))
    }
}
pub fn configure(cmd: &mut Command) {
    cmd.env("TMPDIR", crate::DIRECTORY.get().expect("initialized"));
    // Only async-signal-safe operations between fork and exec. Parent worker
    // stays alive until wait(), including during normal cancellation.
    unsafe {
        let parent = libc::getpid();
        cmd.pre_exec(move || {
            if libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGKILL) != 0 || libc::getppid() != parent
            {
                return Err(io::ErrorKind::Interrupted.into());
            }
            Ok(())
        });
    }
}
pub fn interrupt(child: &Child) -> bool {
    // Unreaped child owns its PID until wait.
    unsafe { libc::kill(child.id() as i32, libc::SIGINT) == 0 }
}

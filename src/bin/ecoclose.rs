// EcoClose: opt-in launcher for a verified, direct GUI executable.
// No global process killing, service changes, or persistent monitoring.
#[cfg(windows)]
mod win {
    use std::{ffi::{c_void, OsStr}, io, mem::{size_of, zeroed}, os::windows::ffi::OsStrExt, path::Path, ptr::{null, null_mut}};
    type Handle = *mut c_void;
    #[repr(C)]
    struct BasicLimits {
        per_process: i64, per_job: i64, flags: u32,
        min_ws: usize, max_ws: usize, active: u32,
        affinity: usize, priority: u32, scheduling: u32,
    }
    #[repr(C)]
    struct ExtendedLimits {
        basic: BasicLimits, io: [u64; 6],
        process_memory: usize, job_memory: usize,
        peak_process: usize, peak_job: usize,
    }
    #[repr(C)]
    struct Startup {
        cb: u32, reserved: *mut u16, desktop: *mut u16, title: *mut u16,
        x: u32, y: u32, xsize: u32, ysize: u32, xchars: u32, ychars: u32,
        fill: u32, flags: u32, show: u16, reserved2_size: u16,
        reserved2: *mut u8, input: Handle, output: Handle, error: Handle,
    }
    #[repr(C)]
    struct ProcessInfo { process: Handle, thread: Handle, pid: u32, tid: u32 }
    #[link(name="kernel32")]
    unsafe extern "system" {
        fn CreateJobObjectW(attrs: *const c_void, name: *const u16) -> Handle;
        fn SetInformationJobObject(job: Handle, class: i32, info: *const c_void, len: u32) -> i32;
        fn AssignProcessToJobObject(job: Handle, process: Handle) -> i32;
        fn CreateProcessW(app: *const u16, cmd: *mut u16, pa: *const c_void, ta: *const c_void,
            inherit: i32, flags: u32, env: *const c_void, cwd: *const u16,
            startup: *mut Startup, info: *mut ProcessInfo) -> i32;
        fn ResumeThread(thread: Handle) -> u32;
        fn WaitForSingleObject(handle: Handle, ms: u32) -> u32;
        fn TerminateProcess(process: Handle, code: u32) -> i32;
        fn CloseHandle(handle: Handle) -> i32;
    }
    struct Owned(Handle);
    impl Drop for Owned { fn drop(&mut self) { unsafe { CloseHandle(self.0); } } }
    fn wide(s: &OsStr) -> Vec<u16> { s.encode_wide().chain(Some(0)).collect() }
    // Windows command-line escaping: double backslashes before quotes and at end.
    fn quote(s: &OsStr) -> Vec<u16> {
        let mut out=vec![34]; let mut slashes=0;
        for c in s.encode_wide() {
            if c==92 { slashes+=1; continue; }
            out.extend(std::iter::repeat_n(92, if c==34 {slashes*2+1} else {slashes}));
            slashes=0; out.push(c);
        }
        out.extend(std::iter::repeat_n(92,slashes*2)); out.push(34); out
    }
    pub fn run() -> io::Result<()> {
        let mut args=std::env::args_os().skip(1);
        if args.next().as_deref()!=Some(OsStr::new("--exclusive")) {
            return Err(io::Error::other("Usage: ecoclose --exclusive FULL_PATH.exe [args...]"));
        }
        let exe=args.next().ok_or_else(||io::Error::other("Missing executable"))?;
        let path=Path::new(&exe);
        if !path.is_absolute() || !path.is_file() || !path.extension().is_some_and(|x|x.eq_ignore_ascii_case("exe")) {
            return Err(io::Error::other("Use an existing absolute .exe path"));
        }
        let app=wide(&exe);
        let cwd=wide(path.parent().ok_or_else(||io::Error::other("Missing parent"))?.as_os_str());
        let mut cmd=quote(&exe);
        for arg in args { cmd.push(32); cmd.extend(quote(&arg)); }
        cmd.push(0);
        unsafe {
            let job=CreateJobObjectW(null(),null());
            if job.is_null() { return Err(io::Error::last_os_error()); }
            let job=Owned(job);
            let mut limits: ExtendedLimits=zeroed();
            limits.basic.flags=0x2000; // JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
            if SetInformationJobObject(job.0,9,(&limits as *const ExtendedLimits).cast(),size_of::<ExtendedLimits>() as u32)==0 {
                return Err(io::Error::last_os_error());
            }
            let mut startup: Startup=zeroed(); startup.cb=size_of::<Startup>() as u32;
            let mut info: ProcessInfo=zeroed();
            // CREATE_SUSPENDED: assign the job before any child can start.
            if CreateProcessW(app.as_ptr(),cmd.as_mut_ptr(),null(),null(),0,4,null(),cwd.as_ptr(),&mut startup,&mut info)==0 {
                return Err(io::Error::last_os_error());
            }
            let process=Owned(info.process); let thread=Owned(info.thread);
            if AssignProcessToJobObject(job.0,process.0)==0 {
                let e=io::Error::last_os_error(); TerminateProcess(process.0,1); return Err(e);
            }
            if ResumeThread(thread.0)==u32::MAX {
                return Err(io::Error::last_os_error());
            }
            drop(thread);
            // Root should have a normal user-driven shutdown; allow 5 seconds
            // for exclusive helpers to exit before the job handle closes.
            if WaitForSingleObject(process.0,u32::MAX)!=0 { return Err(io::Error::last_os_error()); }
            std::thread::sleep(std::time::Duration::from_secs(5));
            // Closing the last job handle terminates remaining job members.
            drop(job);
        }
        Ok(())
    }
}
#[cfg(windows)]
fn main() { if let Err(e)=win::run() { eprintln!("EcoClose: {e}"); std::process::exit(1); } }
#[cfg(not(windows))]
fn main() { eprintln!("EcoClose requires Windows"); std::process::exit(1); }

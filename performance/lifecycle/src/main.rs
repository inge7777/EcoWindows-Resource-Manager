use std::time::Duration;

#[derive(Debug, PartialEq, Eq)]
enum Decision { Continue, Empty, StartupUnobserved, ReportResidual, CleanupOwned }

#[derive(Default)]
struct Gate { seen: bool, windowless_since: Option<Duration> }

impl Gate {
    fn sample(&mut self, elapsed: Duration, processes: usize, visible: bool, startup: Duration, grace: Duration, cleanup: bool) -> Decision {
        if processes == 0 { return Decision::Empty; }
        if visible {
            self.seen = true;
            self.windowless_since = None;
            return Decision::Continue;
        }
        if !self.seen {
            return if elapsed >= startup { Decision::StartupUnobserved } else { Decision::Continue };
        }
        let since = *self.windowless_since.get_or_insert(elapsed);
        if elapsed.saturating_sub(since) < grace { return Decision::Continue; }
        if cleanup { Decision::CleanupOwned } else { Decision::ReportResidual }
    }
}

#[cfg(windows)]
mod win {
    use super::*;
    use std::{collections::{BTreeMap, HashSet}, env, ffi::{c_void, OsStr, OsString}, io, mem::{size_of, zeroed}, os::windows::ffi::{OsStrExt, OsStringExt}, path::{Path, PathBuf}, ptr::{null, null_mut}, thread, time::Instant};
    type Handle = *mut c_void;
    type Hwnd = *mut c_void;
    const QUERY_LIMITED: u32 = 0x1000;
    const CREATE_SUSPENDED: u32 = 4;
    const MAX_MEMBERS: usize = 4096;
    const INTERVAL: Duration = Duration::from_secs(2);

    #[repr(C)]
    struct StartupInfo {
        cb: u32, reserved: *mut u16, desktop: *mut u16, title: *mut u16,
        x: u32, y: u32, xsize: u32, ysize: u32, xchars: u32, ychars: u32,
        fill: u32, flags: u32, show: u16, reserved2: u16, reserved2_ptr: *mut u8,
        stdin: Handle, stdout: Handle, stderr: Handle,
    }
    #[repr(C)]
    struct ProcessInfo { process: Handle, thread: Handle, pid: u32, tid: u32 }
    #[repr(C)]
    struct ProcessEntry {
        size: u32, usage: u32, pid: u32, heap: usize, module: u32, threads: u32,
        parent: u32, priority: i32, flags: u32, name: [u16; 260],
    }
    #[link(name="kernel32")]
    extern "system" {
        fn CloseHandle(h: Handle) -> i32;
        fn CreateJobObjectW(attrs: *const c_void, name: *const u16) -> Handle;
        fn AssignProcessToJobObject(job: Handle, process: Handle) -> i32;
        fn QueryInformationJobObject(job: Handle, class: i32, info: *mut c_void, len: u32, returned: *mut u32) -> i32;
        fn TerminateJobObject(job: Handle, code: u32) -> i32;
        fn CreateProcessW(app: *const u16, cmd: *mut u16, pa: *const c_void, ta: *const c_void, inherit: i32, flags: u32, env: *const c_void, cwd: *const u16, si: *mut StartupInfo, pi: *mut ProcessInfo) -> i32;
        fn ResumeThread(thread: Handle) -> u32;
        fn TerminateProcess(process: Handle, code: u32) -> i32;
        fn GetCurrentProcessId() -> u32;
        fn GetLastError() -> u32;
        fn ProcessIdToSessionId(pid: u32, session: *mut u32) -> i32;
        fn CreateToolhelp32Snapshot(flags: u32, pid: u32) -> Handle;
        fn Process32FirstW(snapshot: Handle, entry: *mut ProcessEntry) -> i32;
        fn Process32NextW(snapshot: Handle, entry: *mut ProcessEntry) -> i32;
        fn OpenProcess(access: u32, inherit: i32, pid: u32) -> Handle;
        fn QueryFullProcessImageNameW(process: Handle, flags: u32, path: *mut u16, len: *mut u32) -> i32;
    }
    #[link(name="user32")]
    extern "system" {
        fn EnumWindows(callback: extern "system" fn(Hwnd, isize) -> i32, arg: isize) -> i32;
        fn IsWindowVisible(window: Hwnd) -> i32;
        fn GetWindowThreadProcessId(window: Hwnd, pid: *mut u32) -> u32;
    }
    struct Owned(Handle);
    impl Owned {
        fn new(h: Handle) -> io::Result<Self> {
            if h.is_null() || h as isize == -1 { Err(io::Error::last_os_error()) } else { Ok(Self(h)) }
        }
    }
    impl Drop for Owned { fn drop(&mut self) { unsafe { CloseHandle(self.0); } } }
    fn error(s: &str) -> io::Error { io::Error::new(io::ErrorKind::Other,s) }
    fn wide(s: &OsStr) -> io::Result<Vec<u16>> {
        let mut v: Vec<_> = s.encode_wide().collect();
        if v.contains(&0) { return Err(error("NUL argument refused")); }
        v.push(0); Ok(v)
    }
    // Standard Microsoft argument quoting, including backslashes before quotes.
    fn quote(s: &OsStr, out: &mut Vec<u16>) -> io::Result<()> {
        if !out.is_empty() { out.push(32); }
        out.push(34);
        let mut slashes = 0;
        for c in s.encode_wide() {
            if c == 0 { return Err(error("NUL argument refused")); }
            if c == 92 { slashes += 1; continue; }
            for _ in 0..(if c == 34 { slashes*2+1 } else { slashes }) { out.push(92); }
            slashes = 0; out.push(c);
        }
        for _ in 0..slashes*2 { out.push(92); }
        out.push(34); Ok(())
    }
    fn session(pid: u32) -> Option<u32> {
        let mut x = 0;
        (unsafe { ProcessIdToSessionId(pid,&mut x) } != 0).then_some(x)
    }
    fn image(pid: u32) -> Option<PathBuf> {
        let h = Owned::new(unsafe { OpenProcess(QUERY_LIMITED,0,pid) }).ok()?;
        let mut name = vec![0u16; 32768]; let mut len = name.len() as u32;
        if unsafe { QueryFullProcessImageNameW(h.0,0,name.as_mut_ptr(),&mut len) } == 0 { return None; }
        Some(PathBuf::from(OsString::from_wide(&name[..len as usize])))
    }
    struct Proc { pid: u32, name: String }
    fn processes() -> io::Result<Vec<Proc>> {
        let own = session(unsafe { GetCurrentProcessId() }).ok_or_else(|| error("Cannot identify current session"))?;
        let snapshot = Owned::new(unsafe { CreateToolhelp32Snapshot(2,0) })?;
        let mut e: ProcessEntry = unsafe { zeroed() }; e.size = size_of::<ProcessEntry>() as u32;
        if unsafe { Process32FirstW(snapshot.0,&mut e) } == 0 { return Err(io::Error::last_os_error()); }
        let mut out = Vec::new();
        loop {
            if session(e.pid) == Some(own) {
                let end = e.name.iter().position(|c| *c == 0).unwrap_or(e.name.len());
                out.push(Proc { pid:e.pid, name:String::from_utf16_lossy(&e.name[..end]).to_lowercase() });
            }
            if unsafe { Process32NextW(snapshot.0,&mut e) } == 0 {
                if unsafe { GetLastError() } != 18 { return Err(io::Error::last_os_error()); }
                break;
            }
        }
        Ok(out)
    }
    extern "system" fn collect(hwnd: Hwnd, arg: isize) -> i32 {
        if unsafe { IsWindowVisible(hwnd) } != 0 {
            let mut pid=0;
            unsafe { GetWindowThreadProcessId(hwnd,&mut pid); }
            if pid != 0 { unsafe { (&mut *(arg as *mut HashSet<u32>)).insert(pid); } }
        }
        1
    }
    fn window_pids() -> io::Result<HashSet<u32>> {
        let mut p = HashSet::new();
        if unsafe { EnumWindows(collect, &mut p as *mut _ as isize) } == 0 { return Err(io::Error::last_os_error()); }
        Ok(p)
    }
    fn audit() -> io::Result<()> {
        let windows = window_pids()?;
        let mut groups: BTreeMap<String,(usize,usize)> = BTreeMap::new();
        for p in processes()? { let g = groups.entry(p.name).or_default(); g.0+=1; if windows.contains(&p.pid) { g.1+=1; } }
        println!("process\tinstances\twith_visible_window");
        for (name,(count,vis)) in groups { println!("{name}\t{count}\t{vis}"); }
        println!("READ ONLY: no-window does not mean abandoned or safe to terminate.");
        Ok(())
    }
    fn file_key(path: &Path) -> io::Result<String> {
        Ok(path.canonicalize()?.to_string_lossy().to_lowercase())
    }
    fn target(path: &OsStr) -> io::Result<PathBuf> {
        let p = PathBuf::from(path);
        if !p.is_absolute() || !p.is_file() || !p.extension().is_some_and(|x| x.eq_ignore_ascii_case("exe")) { return Err(error("Supply the absolute path of an existing .exe")); }
        Ok(p)
    }
    fn exact_pids(path: &Path) -> io::Result<Vec<u32>> {
        let key = file_key(path)?;
        let basename = path.file_name().ok_or_else(||error("Missing executable name"))?.to_string_lossy().to_lowercase();
        let mut out = Vec::new();
        let mut cache = BTreeMap::<PathBuf,String>::new();
        for p in processes()? {
            if p.name == basename {
                let k = image(p.pid).ok_or_else(||error("Cannot verify an existing same-name process; no action"))?;
                let found = if let Some(v)=cache.get(&k) {v.clone()} else {let v=file_key(&k)?;cache.insert(k,v.clone());v};
                if found == key { out.push(p.pid); }
            }
        }
        Ok(out)
    }
    fn watch(path: &Path) -> io::Result<()> {
        let mut last = None;
        let mut unavailable = false;
        let start=Instant::now();
        while start.elapsed() < Duration::from_secs(600) {
            // Short-lived browser children can vanish between snapshot and path query.
            // A failed sample is unknown, never zero and never a reason to terminate.
            match exact_pids(path).and_then(|ids| window_pids().map(|w| (ids.len(), ids.iter().filter(|p|w.contains(p)).count()))) {
                Ok(now) => {
                    if Some(now)!=last { println!("observed={} visible_window_processes={} (read-only)",now.0,now.1); last=Some(now); }
                    unavailable=false;
                }
                Err(e) => {
                    if !unavailable { eprintln!("Observation unavailable: {e}; retrying"); }
                    unavailable=true; last=None;
                }
            }
            thread::sleep(INTERVAL);
        }
        Ok(())
    }
    fn members(job: &Owned) -> io::Result<Vec<u32>> {
        // JOBOBJECT_BASIC_PROCESS_ID_LIST: 2 DWORDs followed by pointer-sized IDs; aligned buffer.
        let bytes=8+MAX_MEMBERS*size_of::<usize>();
        let mut buf=vec![0usize; bytes.div_ceil(size_of::<usize>())];
        let ok=unsafe { QueryInformationJobObject(job.0,3,buf.as_mut_ptr().cast(),bytes as u32,null_mut()) };
        if ok==0 { return Err(io::Error::last_os_error()); }
        let b=buf.as_ptr().cast::<u32>();
        let assigned=unsafe { *b } as usize; let count=unsafe{*b.add(1)} as usize;
        if assigned!=count || count>MAX_MEMBERS { return Err(error("Incomplete job membership; refusing cleanup")); }
        let p=unsafe { buf.as_ptr().cast::<u8>().add(8).cast::<usize>() };
        (0..count).map(|i| u32::try_from(unsafe{*p.add(i)}).map_err(|_|error("Invalid process ID"))).collect()
    }
    fn launch(path: &Path, args: &[OsString]) -> io::Result<Owned> {
        let job=Owned::new(unsafe { CreateJobObjectW(null(),null()) })?;
        let app=wide(path.as_os_str())?;
        let mut cmd=Vec::new(); quote(path.as_os_str(),&mut cmd)?;
        for arg in args { quote(arg,&mut cmd)?; } cmd.push(0);
        if cmd.len()>32767 { return Err(error("Command line too long")); }
        let mut si:StartupInfo=unsafe{zeroed()}; si.cb=size_of::<StartupInfo>() as u32;
        let mut pi:ProcessInfo=unsafe{zeroed()};
        if unsafe{CreateProcessW(app.as_ptr(),cmd.as_mut_ptr(),null(),null(),0,CREATE_SUSPENDED,null(),null(),&mut si,&mut pi)}==0 { return Err(io::Error::last_os_error()); }
        let process=Owned::new(pi.process)?; let thread=Owned::new(pi.thread)?;
        if unsafe{AssignProcessToJobObject(job.0,process.0)}==0 {
            let why=io::Error::last_os_error();
            unsafe{TerminateProcess(process.0,1);} // only the just-created suspended process; never an existing process
            return Err(why);
        }
        if unsafe{ResumeThread(thread.0)}==u32::MAX {
            let why=io::Error::last_os_error(); unsafe{TerminateProcess(process.0,1);} return Err(why);
        }
        println!("started pid={} in private job; no kill-on-close flag",pi.pid);
        Ok(job)
    }
    fn protected(path:&Path) -> bool {
        let Ok(canonical)=path.canonicalize() else {return true;};
        let n=canonical.file_name().unwrap_or_default().to_string_lossy().to_lowercase();
        let p=canonical.to_string_lossy().to_lowercase();
        let windows=PathBuf::from(env::var("WINDIR").unwrap_or_else(|_|"C:\\Windows".into()));
        let Ok(windows)=file_key(&windows) else {return true;};
        p.starts_with(&(windows+"\\")) || n.contains("ecoagent") || n.contains("ecobrowser") || n.starts_with("riot") ||
        ["rustyfiles.exe","rustyfiles-shellguard.exe","explorer.exe","reshell.exe","rs-shell.exe","topbar.exe","riotclientservices.exe","vgc.exe","taskmgr.exe","eco-lifecycle.exe","steam.exe","msmpeng.exe"].contains(&n.as_str())
    }
    fn run(path:&Path,args:&[OsString],cleanup:bool) -> io::Result<()> {
        if cleanup && protected(path) { return Err(error("Cleanup not supported for shell, system, security or shared launcher")); }
        if !exact_pids(path)?.is_empty() { return Err(error("Application already running: use watch; cannot claim ownership of existing instances")); }
        let job=launch(path,args)?;
        let mut gate=Gate::default(); let start=Instant::now(); let mut last=None;
        let startup=Duration::from_secs(120); let grace=Duration::from_secs(60);
        if cleanup { println!("OPT-IN forced cleanup: save all work, stop transfers before closing; after 60s without any visible job window. Ctrl+C cancels supervision without killing."); }
        loop {
            let ids=members(&job)?; let w=window_pids()?; let visible=ids.iter().any(|p|w.contains(p));
            let state=(ids.len(),visible);
            if Some(state)!=last { println!("owned_processes={} visible_window={}",state.0,state.1); last=Some(state); }
            match gate.sample(start.elapsed(),ids.len(),visible,startup,grace,cleanup) {
                Decision::Continue=>(),
                Decision::Empty=>{ println!("All owned processes exited naturally."); return Ok(()); },
                Decision::StartupUnobserved=>{ println!("No visible window was observed; leaving processes alone."); return Ok(()); },
                Decision::ReportResidual=>{ println!("Residual owned processes detected; report-only, no termination."); return Ok(()); },
                Decision::CleanupOwned=>{
                    // Revalidate membership and windows immediately. If either query fails, propagate without cleanup.
                    let ids=members(&job)?; let w=window_pids()?;
                    if ids.is_empty() || ids.iter().any(|p|w.contains(p)) {
                        gate.windowless_since=None; continue;
                    }
                    if unsafe{TerminateJobObject(job.0,0xEC01)}==0 {return Err(io::Error::last_os_error());}
                    println!("Forced cleanup requested for private owned job only ({} last observed members).",ids.len()); return Ok(());
                }
            }
            thread::sleep(INTERVAL);
        }
    }
    fn self_test() -> io::Result<()> {
        let exe=env::current_exe()?;
        let j=launch(&exe,&[OsString::from("fixture-parent")])?;
        let now=Instant::now();
        loop {
            let n=members(&j)?.len();
            if n>=2 { break; }
            if now.elapsed()>Duration::from_secs(15) { return Err(error("Fixture child not inherited")); }
            thread::sleep(Duration::from_millis(100));
        }
        if unsafe{TerminateJobObject(j.0,0xEC01)}==0 {return Err(io::Error::last_os_error());}
        let now=Instant::now();
        while !members(&j)?.is_empty() {
            if now.elapsed()>Duration::from_secs(5) { return Err(error("Fixture not released")); }
            thread::sleep(Duration::from_millis(100));
        }
        println!("Test passed: child inherited private job and fixture cleanup released it."); Ok(())
    }
    pub fn main() -> io::Result<()> {
        let a:Vec<_>=env::args_os().skip(1).collect();
        match a.first().and_then(|s|s.to_str()) {
            Some("audit") if a.len()==1=>audit(),
            Some("watch") if a.len()==2=>watch(&target(&a[1])?),
            Some("run") if a.len()>=2=>{
                let mut i=1;
                let cleanup=a.get(i).is_some_and(|s|s=="--cleanup-owned");
                if cleanup {i+=1;}
                let path=target(a.get(i).ok_or_else(||error("Missing path"))?)?;
                run(&path,&a[i+1..],cleanup)
            },
            Some("self-test") if a.len()==1=>self_test(),
            Some("fixture-parent") if a.len()==1=>{
                let _child=std::process::Command::new(env::current_exe()?).arg("fixture-child").spawn()?;
                thread::sleep(Duration::from_secs(20)); Ok(())
            },
            Some("fixture-child") if a.len()==1=>{thread::sleep(Duration::from_secs(20)); Ok(())},
            _=>Err(error("Usage: eco-lifecycle audit | watch <exe> | run [--cleanup-owned] <exe> [arguments]"))
        }
    }
}
#[cfg(windows)]
fn main() { if let Err(e)=win::main(){eprintln!("EcoLifecycle: {e}");std::process::exit(1);} }
#[cfg(not(windows))]
fn main() { eprintln!("EcoLifecycle is Windows only."); }
#[cfg(test)]
mod tests {
    use super::*;
    fn d(n:u64)->Duration{Duration::from_secs(n)}
    #[test] fn never_seen_never_cleanup(){let mut g=Gate::default();assert_eq!(g.sample(d(120),2,false,d(120),d(60),true),Decision::StartupUnobserved);}
    #[test] fn reopened_window_resets_grace(){
        let mut g=Gate::default();assert_eq!(g.sample(d(1),3,true,d(120),d(60),true),Decision::Continue);
        assert_eq!(g.sample(d(5),3,false,d(120),d(60),true),Decision::Continue);
        assert_eq!(g.sample(d(50),3,true,d(120),d(60),true),Decision::Continue);
        assert_eq!(g.sample(d(70),3,false,d(120),d(60),true),Decision::Continue);
        assert_eq!(g.sample(d(129),3,false,d(120),d(60),true),Decision::Continue);
        assert_eq!(g.sample(d(130),3,false,d(120),d(60),true),Decision::CleanupOwned);
    }
    #[test] fn default_reports_and_natural_empty_exits(){
        let mut g=Gate::default();g.sample(d(1),2,true,d(120),d(60),false);g.sample(d(2),1,false,d(120),d(60),false);
        assert_eq!(g.sample(d(62),1,false,d(120),d(60),false),Decision::ReportResidual);
        assert_eq!(g.sample(d(63),0,false,d(120),d(60),true),Decision::Empty);
    }
}

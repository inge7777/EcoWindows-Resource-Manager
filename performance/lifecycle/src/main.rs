use std::time::Duration;

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
struct Identity { pid: u32, birth: u64 }
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Activity { cpu: u64, read: u64, write: u64, other: u64, ops: u64 }
fn quiet(old: Activity, new: Activity) -> bool {
    new.cpu.checked_sub(old.cpu).is_some_and(|d|d<=100_000)
        && old.read==new.read && old.write==new.write && old.other==new.other && old.ops==new.ops
}
#[derive(Clone, Debug)]
struct ExternalMember { id: Identity, parent: u32, activity: Activity }
#[derive(Default)]
struct ExternalGate {
    seen: bool,
    cohort: std::collections::BTreeSet<Identity>,
    previous: std::collections::BTreeMap<Identity,Activity>,
    quiet_since: Option<Duration>,
}
impl ExternalGate {
    fn unavailable(&mut self) { self.quiet_since=None; self.previous.clear(); }
    fn sample(&mut self, now:Duration, members:&[ExternalMember], visible:&std::collections::HashSet<u32>, hold:Duration)->bool {
        let current:std::collections::BTreeMap<_,_>=members.iter().map(|m|(m.id,m.activity)).collect();
        self.cohort.retain(|id|current.contains_key(id));
        if members.is_empty() { *self=Self::default(); return false; }
        if members.iter().any(|m|visible.contains(&m.id.pid)) {
            self.seen=true;
            for m in members { if visible.contains(&m.id.pid) { self.cohort.insert(m.id); } }
            // Enrol descendants only while a visible window belongs to this exact executable.
            loop {
                let before=self.cohort.len();
                for m in members {
                    if self.cohort.iter().any(|p|p.pid==m.parent && p.birth<=m.id.birth) { self.cohort.insert(m.id); }
                }
                if before==self.cohort.len(){break;}
            }
            self.quiet_since=None; self.previous=current; return false;
        }
        if !self.seen || self.cohort.is_empty() || members.iter().any(|m|!self.cohort.contains(&m.id)) {
            self.unavailable(); return false;
        }
        let stable=current.len()==self.previous.len() && current.iter().all(|(id,a)|self.previous.get(id).is_some_and(|b|quiet(*b,*a)));
        self.previous=current;
        if !stable {self.quiet_since=None;return false;}
        let since=*self.quiet_since.get_or_insert(now);
        now.saturating_sub(since)>=hold
    }
}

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
    #[derive(Clone,Copy,Default)]
    struct FileTime { low:u32, high:u32 }
    impl FileTime { fn value(self)->u64 {(u64::from(self.high)<<32)|u64::from(self.low)} }
    #[repr(C)]
    #[derive(Default)]
    struct IoCounters { read_ops:u64, write_ops:u64, other_ops:u64, read_bytes:u64, write_bytes:u64, other_bytes:u64 }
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
        fn GetCurrentProcess() -> Handle;
        fn GetProcessTimes(process:Handle, creation:*mut FileTime, exit:*mut FileTime, kernel:*mut FileTime, user:*mut FileTime)->i32;
        fn GetProcessIoCounters(process:Handle, counters:*mut IoCounters)->i32;
        fn WaitForSingleObject(handle:Handle, ms:u32)->u32;
        fn GetLastError() -> u32;
        fn ProcessIdToSessionId(pid: u32, session: *mut u32) -> i32;
        fn CreateToolhelp32Snapshot(flags: u32, pid: u32) -> Handle;
        fn Process32FirstW(snapshot: Handle, entry: *mut ProcessEntry) -> i32;
        fn Process32NextW(snapshot: Handle, entry: *mut ProcessEntry) -> i32;
        fn OpenProcess(access: u32, inherit: i32, pid: u32) -> Handle;
        fn QueryFullProcessImageNameW(process: Handle, flags: u32, path: *mut u16, len: *mut u32) -> i32;
    }
    #[link(name="advapi32")]
    extern "system" {
        fn OpenProcessToken(process:Handle,desired:u32,token:*mut Handle)->i32;
        fn GetTokenInformation(token:Handle,class:i32,info:*mut c_void,len:u32,returned:*mut u32)->i32;
        fn EqualSid(a:*const c_void,b:*const c_void)->i32;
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
        image_handle(&h)
    }
    fn image_handle(h:&Owned)->Option<PathBuf> {
        let mut name = vec![0u16; 32768]; let mut len = name.len() as u32;
        if unsafe { QueryFullProcessImageNameW(h.0,0,name.as_mut_ptr(),&mut len) } == 0 { return None; }
        Some(PathBuf::from(OsString::from_wide(&name[..len as usize])))
    }
    struct Proc { pid: u32, parent:u32, name: String }
    fn processes() -> io::Result<Vec<Proc>> {
        let own = session(unsafe { GetCurrentProcessId() }).ok_or_else(|| error("Cannot identify current session"))?;
        let snapshot = Owned::new(unsafe { CreateToolhelp32Snapshot(2,0) })?;
        let mut e: ProcessEntry = unsafe { zeroed() }; e.size = size_of::<ProcessEntry>() as u32;
        if unsafe { Process32FirstW(snapshot.0,&mut e) } == 0 { return Err(io::Error::last_os_error()); }
        let mut out = Vec::new();
        loop {
            if session(e.pid) == Some(own) {
                let end = e.name.iter().position(|c| *c == 0).unwrap_or(e.name.len());
                out.push(Proc { pid:e.pid, parent:e.parent, name:String::from_utf16_lossy(&e.name[..end]).to_lowercase() });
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
    fn user_sid(process:Handle)->io::Result<Vec<usize>> {
        let mut raw=null_mut();
        if unsafe{OpenProcessToken(process,8,&mut raw)}==0{return Err(io::Error::last_os_error());}
        let token=Owned::new(raw)?;
        let mut needed=0;
        unsafe{GetTokenInformation(token.0,1,null_mut(),0,&mut needed);}
        if needed< size_of::<usize>() as u32 || needed>8192 {return Err(error("Invalid token user size"));}
        let mut data=vec![0usize;(needed as usize).div_ceil(size_of::<usize>())];
        if unsafe{GetTokenInformation(token.0,1,data.as_mut_ptr().cast(),needed,&mut needed)}==0{return Err(io::Error::last_os_error());}
        Ok(data)
    }
    fn same_user(h:&Owned,own:&[usize])->io::Result<bool> {
        let other=user_sid(h.0)?;
        if other[0]==0 || own[0]==0 {return Err(error("Missing SID"));}
        Ok(unsafe{EqualSid(other[0] as *const c_void,own[0] as *const c_void)}!=0)
    }
    fn identity_activity(h:&Owned,pid:u32)->io::Result<(Identity,Activity)> {
        let(mut c,mut e,mut k,mut u)=(FileTime::default(),FileTime::default(),FileTime::default(),FileTime::default());
        if unsafe{GetProcessTimes(h.0,&mut c,&mut e,&mut k,&mut u)}==0{return Err(io::Error::last_os_error());}
        let mut io=IoCounters::default();
        if unsafe{GetProcessIoCounters(h.0,&mut io)}==0{return Err(io::Error::last_os_error());}
        if e.value()!=0 {return Err(error("Process exited during observation"));}
        Ok((Identity{pid,birth:c.value()},Activity{cpu:k.value().saturating_add(u.value()),read:io.read_bytes,write:io.write_bytes,other:io.other_bytes,ops:io.read_ops.saturating_add(io.write_ops).saturating_add(io.other_ops)}))
    }
    fn external_snapshot(path:&Path,own:&[usize])->io::Result<Vec<ExternalMember>> {
        let key=file_key(path)?;
        let base=path.file_name().ok_or_else(||error("Missing name"))?.to_string_lossy().to_lowercase();
        let mut cache=BTreeMap::<PathBuf,String>::new();
        let mut out=Vec::new();
        for p in processes()?.into_iter().filter(|p|p.name==base) {
            let h=Owned::new(unsafe{OpenProcess(QUERY_LIMITED,0,p.pid)})?;
            let image=image_handle(&h).ok_or_else(||error("Image unavailable"))?;
            let found=if let Some(v)=cache.get(&image){v.clone()}else{let v=file_key(&image)?;cache.insert(image,v.clone());v};
            if found!=key {continue;}
            if !same_user(&h,own)? {return Err(error("A same-path process belongs to another user; no cleanup"));}
            let(id,activity)=identity_activity(&h,p.pid)?;
            out.push(ExternalMember{id,parent:p.parent,activity});
        }
        Ok(out)
    }
    fn verified_handle(path:&Path,own:&[usize],id:Identity)->io::Result<Owned> {
        let h=Owned::new(unsafe{OpenProcess(QUERY_LIMITED|1|0x100000,0,id.pid)})?;
        let own_session=session(unsafe{GetCurrentProcessId()}).ok_or_else(||error("Current session unavailable"))?;
        if session(id.pid)!=Some(own_session) || !same_user(&h,own)? ||
            file_key(&image_handle(&h).ok_or_else(||error("Image unavailable"))?)?!=file_key(path)? ||
            identity_activity(&h,id.pid)?.0!=id {return Err(error("Process identity changed; refused"));}
        Ok(h)
    }
    fn external_cleanup(path:&Path,own:&[usize],expected:&[ExternalMember])->io::Result<usize> {
        // Acquire stable process handles before any action. Never terminate by PID alone.
        let mut handles=Vec::new();
        for m in expected {handles.push((m.id,verified_handle(path,own,m.id)?));}
        let next=external_snapshot(path,own)?;
        let visible=window_pids()?;
        if next.len()!=expected.len() || next.iter().any(|m| visible.contains(&m.id.pid) || !expected.iter().any(|e|e.id==m.id && quiet(e.activity,m.activity))) {
            return Err(error("Window, membership or activity changed; cleanup postponed"));
        }
        handles.sort_by_key(|(id,_)|std::cmp::Reverse(id.birth));
        let mut done=0;
        for (id,h) in handles {
            // Recheck new same-image processes and visible windows before each termination.
            let current_members=match external_snapshot(path,own){Ok(m)=>m,Err(_)=>break};
            let visible=window_pids()?;
            if current_members.iter().any(|m|visible.contains(&m.id.pid) || !next.iter().any(|n|n.id==m.id && quiet(n.activity,m.activity))){break;}
            let Ok((current,activity))=identity_activity(&h,id.pid) else {continue;};
            if current!=id || !next.iter().any(|m|m.id==id && quiet(m.activity,activity)){break;}
            if unsafe{TerminateProcess(h.0,0xEC02)}==0 {return Err(io::Error::last_os_error());}
            if unsafe{WaitForSingleObject(h.0,2000)}!=0 {eprintln!("Termination requested but not confirmed; stopping this pass."); break;}
            done+=1;
        }
        Ok(done)
    }
    fn watch_external(path:&Path)->io::Result<()> {
        if protected(path){return Err(error("External cleanup refused for protected application"));}
        let own=user_sid(unsafe{GetCurrentProcess()})?;
        let mut gate=ExternalGate::default();
        let start=Instant::now();
        let mut last=None;
        let mut unavailable=false;
        println!("EXTERNAL CLEANUP OPT-IN: selected executable only. Close all its windows, stop transfers and automation, save work first. No guarantee of data safety. Ctrl+C stops.");
        println!("Requires a visible window observed first, verified same-user descendants, and at least 60 seconds of quiet without any visible window.");
        loop {
            let sample=external_snapshot(path,&own).and_then(|m|window_pids().map(|w|(m,w)));
            match sample {
                Ok((members,visible))=>{
                    unavailable=false;
                    let state=(members.len(),members.iter().filter(|m|visible.contains(&m.id.pid)).count());
                    if Some(state)!=last{println!("observed={} visible_window_processes={}",state.0,state.1);last=Some(state);}
                    if gate.sample(start.elapsed(),&members,&visible,Duration::from_secs(60)){
                        match external_cleanup(path,&own,&members){
                            Ok(n)=>println!("Explicit external cleanup: {} verified process(es) terminated.",n),
                            Err(e)=>eprintln!("Cleanup refused or interrupted: {e}"),
                        }
                        gate.unavailable();
                    }
                    thread::sleep(if members.is_empty(){Duration::from_secs(5)}else{INTERVAL});
                }
                Err(e)=>{
                    if !unavailable{eprintln!("Observation unavailable: {e}; no cleanup.");}
                    unavailable=true;last=None;gate.unavailable();thread::sleep(INTERVAL);
                }
            }
        }
    }
    fn external_self_test()->io::Result<()>{
        let exe=env::current_exe()?;
        let mut child=std::process::Command::new(&exe).arg("fixture-child").spawn()?;
        let own=user_sid(unsafe{GetCurrentProcess()})?;
        let h=Owned::new(unsafe{OpenProcess(QUERY_LIMITED,0,child.id())})?;
        let(id,_)=identity_activity(&h,child.id())?;
        if verified_handle(&exe,&own,Identity{pid:id.pid,birth:id.birth.wrapping_add(1)}).is_ok(){return Err(error("Wrong identity accepted"));}
        let verified=verified_handle(&exe,&own,id)?;
        if unsafe{TerminateProcess(verified.0,0xEC02)}==0{return Err(io::Error::last_os_error());}
        if unsafe{WaitForSingleObject(verified.0,5000)}!=0{return Err(error("Fixture did not exit"));}
        child.wait()?;
        println!("External identity test passed: wrong birth refused; only synthetic child terminated.");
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
            Some("watch-cleanup") if a.len()==3 && a[1]=="--confirm-external-cleanup"=>watch_external(&target(&a[2])?),
            Some("external-self-test") if a.len()==1=>external_self_test(),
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
            _=>Err(error("Usage: eco-lifecycle audit | watch <exe> | watch-cleanup --confirm-external-cleanup <exe> | run [--cleanup-owned] <exe> [arguments]"))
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
    fn member(pid:u32,birth:u64,parent:u32,io:u64)->ExternalMember{ExternalMember{id:Identity{pid,birth},parent,activity:Activity{cpu:0,read:0,write:io,other:0,ops:0}}}
    #[test] fn external_requires_visible_cohort_and_quiet(){
        use std::collections::HashSet;
        let mut g=ExternalGate::default();let none=HashSet::new();let mut visible=HashSet::new();visible.insert(10);
        let root=member(10,100,0,0);let child=member(11,101,10,0);
        assert!(!g.sample(d(999),&[child.clone()],&none,d(60)));
        assert!(!g.sample(d(1000),&[root.clone(),child.clone()],&visible,d(60)));
        assert!(!g.sample(d(1001),&[child.clone()],&none,d(60)));
        assert!(!g.sample(d(1003),&[child.clone()],&none,d(60)));
        assert!(!g.sample(d(1062),&[child.clone()],&none,d(60)));
        assert!(g.sample(d(1063),&[child.clone()],&none,d(60)));
        let active=member(11,101,10,1);
        assert!(!g.sample(d(1064),&[active.clone()],&none,d(60)));
        assert!(!g.sample(d(1124),&[active.clone()],&none,d(60)));
        let foreign=member(12,102,0,0);
        assert!(!g.sample(d(1200),&[active.clone(),foreign],&none,d(60)));
        let reused=member(11,900,10,0);
        assert!(!g.sample(d(1300),&[reused],&none,d(60)));
    }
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

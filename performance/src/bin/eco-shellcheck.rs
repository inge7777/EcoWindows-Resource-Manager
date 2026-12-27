//! Read-only session shell probe. Never restarts, hides or replaces any process.
fn classify(shell: bool, tray: bool, visible: bool) -> &'static str {
    match (shell, tray, visible) {
        (true, true, true) => "visible-shell-and-tray",
        (true, true, false) => "tray-hidden-or-autohide",
        (true, false, _) => "shell-without-standard-tray",
        (false, _, _) => "shell-not-detected",
    }
}
#[cfg(windows)]
mod win {
    use std::{ffi::c_void, ptr::null, thread::sleep, time::Duration};
    type Handle = *mut c_void;
    #[link(name = "user32")]
    extern "system" {
        fn GetShellWindow() -> Handle;
        fn FindWindowW(class: *const u16, title: *const u16) -> Handle;
        fn GetWindowThreadProcessId(hwnd: Handle, pid: *mut u32) -> u32;
        fn IsWindowVisible(hwnd: Handle) -> i32;
    }
    #[link(name = "kernel32")]
    extern "system" {
        fn OpenProcess(access: u32, inherit: i32, pid: u32) -> Handle;
        fn QueryFullProcessImageNameW(h: Handle, flags: u32, name: *mut u16, len: *mut u32) -> i32;
        fn CloseHandle(h: Handle) -> i32;
    }
    fn image(hwnd: Handle) -> (u32, Option<String>) {
        if hwnd.is_null() { return (0, None); }
        let mut pid = 0;
        unsafe { GetWindowThreadProcessId(hwnd, &mut pid); }
        if pid == 0 { return (0, None); }
        let h = unsafe { OpenProcess(0x1000, 0, pid) };
        if h.is_null() { return (pid, None); }
        let mut buf = vec![0u16; 32768];
        let mut len = buf.len() as u32;
        let ok = unsafe { QueryFullProcessImageNameW(h, 0, buf.as_mut_ptr(), &mut len) };
        unsafe { CloseHandle(h); }
        let name = if ok != 0 && len as usize <= buf.len() {
            Some(String::from_utf16_lossy(&buf[..len as usize]))
        } else { None };
        (pid, name)
    }
    pub fn run(samples: u32) {
        let cls: Vec<u16> = "Shell_TrayWnd".encode_utf16().chain([0]).collect();
        for i in 0..samples {
            let shell = unsafe { GetShellWindow() };
            let tray = unsafe { FindWindowW(cls.as_ptr(), null()) };
            let visible = !tray.is_null() && unsafe { IsWindowVisible(tray) } != 0;
            let (shell_pid, shell_image) = image(shell);
            let (tray_pid, tray_image) = image(tray);
            println!("sample={} status={} shell_pid={} shell_image={:?} tray_pid={} tray_image={:?} tray_visible={}",
                i+1, super::classify(!shell.is_null(), !tray.is_null(), visible),
                shell_pid, shell_image, tray_pid, tray_image, visible);
            if i + 1 < samples { sleep(Duration::from_secs(2)); }
        }
        println!("Observation only. Hidden taskbar may be normal; no recovery action performed.");
    }
}
fn main() {
    let a: Vec<String> = std::env::args().skip(1).collect();
    let samples = match a.as_slice() {
        [] => 1,
        [flag, n] if flag == "--samples" => match n.parse::<u32>() {
            Ok(n @ 1..=30) => n,
            _ => { eprintln!("Samples must be 1..30"); std::process::exit(2); }
        },
        _ => { eprintln!("Usage: eco-shellcheck.exe [--samples 1..30]"); std::process::exit(2); }
    };
    #[cfg(windows)]
    win::run(samples);
    #[cfg(not(windows))]
    { let _ = samples; eprintln!("Windows required"); std::process::exit(1); }
}
#[cfg(test)]
mod tests {
    use super::classify;
    #[test] fn distinguishes_missing_and_hidden() {
        assert_eq!(classify(true,true,true),"visible-shell-and-tray");
        assert_eq!(classify(true,true,false),"tray-hidden-or-autohide");
        assert_eq!(classify(true,false,false),"shell-without-standard-tray");
        assert_eq!(classify(false,false,false),"shell-not-detected");
    }
}

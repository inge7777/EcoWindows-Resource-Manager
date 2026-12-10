#[repr(C)]
#[derive(Default)]
struct FileTime {
    low: u32,
    high: u32,
}

impl FileTime {
    fn value(&self) -> u64 {
        ((self.high as u64) << 32) | self.low as u64
    }
}

#[link(name = "kernel32")]
unsafe extern "system" {
    fn GetSystemTimes(idle: *mut FileTime, kernel: *mut FileTime, user: *mut FileTime) -> i32;
    fn K32EnumProcesses(processes: *mut u32, bytes: u32, needed: *mut u32) -> i32;
}

fn cpu_sample() -> Option<(u64, u64)> {
    let (mut idle, mut kernel, mut user) = (FileTime::default(), FileTime::default(), FileTime::default());
    if unsafe { GetSystemTimes(&mut idle, &mut kernel, &mut user) } == 0 {
        return None;
    }
    Some((idle.value(), kernel.value() + user.value()))
}

fn utilization(a: (u64, u64), b: (u64, u64)) -> Option<f64> {
    let total = b.1.checked_sub(a.1)?;
    let idle = b.0.checked_sub(a.0)?;
    if total == 0 || idle > total { return None; }
    Some((total - idle) as f64 / total as f64 * 100.0)
}

fn process_count() -> Option<u32> {
    let mut capacity = 1024;
    while capacity <= 65536 {
        let mut pids = vec![0u32; capacity];
        let bytes = (pids.len() * std::mem::size_of::<u32>()) as u32;
        let mut needed = 0;
        if unsafe { K32EnumProcesses(pids.as_mut_ptr(), bytes, &mut needed) } == 0 {
            return None;
        }
        if needed < bytes { return Some(needed / 4); }
        capacity *= 2;
    }
    None
}

pub fn report() {
    println!("\n=== ECOCPU ===");
    let usage = cpu_sample().and_then(|a| {
        std::thread::sleep(std::time::Duration::from_millis(500));
        cpu_sample().and_then(|b| utilization(a, b))
    });
    match usage {
        Some(n) => println!("CPU utilizada: {n:.2}%"),
        None => println!("CPU: medicion no disponible"),
    }
    if let Ok(n) = std::thread::available_parallelism() {
        println!("Procesadores logicos disponibles: {n}");
    }
    println!("\n=== ECOPROCESS ===");
    match process_count() {
        Some(n) => println!("Procesos enumerados: {n}"),
        None => println!("Inventario de procesos no disponible"),
    }
    println!("Modo: supervision segura");
}

#[cfg(test)]
mod tests {
    use super::utilization;
    #[test]
    fn cpu_math() {
        assert_eq!(utilization((10, 20), (60, 120)), Some(50.0));
        assert_eq!(utilization((10, 20), (10, 20)), None);
        assert_eq!(utilization((10, 20), (120, 100)), None);
    }
}

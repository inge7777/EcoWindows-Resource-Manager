#[cfg(windows)]
mod monitor;

#[cfg(windows)]
mod windows {
    use std::mem::size_of;

    #[repr(C)]
    #[derive(Default)]
    struct MemoryStatus {
        length: u32,
        memory_load: u32,
        total_phys: u64,
        avail_phys: u64,
        total_page_file: u64,
        avail_page_file: u64,
        total_virtual: u64,
        avail_virtual: u64,
        avail_extended_virtual: u64,
    }

    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn GlobalMemoryStatusEx(buffer: *mut MemoryStatus) -> i32;
        fn GetTickCount64() -> u64;
        fn GetDiskFreeSpaceExW(
            directory: *const u16, available: *mut u64,
            total: *mut u64, free: *mut u64,
        ) -> i32;
    }

    fn disk(path: &str) {
        let wide: Vec<u16> = path.encode_utf16().chain(std::iter::once(0)).collect();
        let (mut available, mut total, mut free) = (0, 0, 0);
        let ok = unsafe { GetDiskFreeSpaceExW(wide.as_ptr(), &mut available, &mut total, &mut free) };
        if ok == 0 {
            println!("{}: no disponible ({})", path, std::io::Error::last_os_error());
            return;
        }
        println!("\nDisco {}", path);
        println!("  Capacidad: {:.2} GiB", super::gib(total));
        println!("  Libre: {:.2} GiB", super::gib(free));
        println!("  Disponible: {:.2} GiB", super::gib(available));
        if total > 0 {
            println!("  Ocupacion: {:.2}%", total.saturating_sub(available) as f64 / total as f64 * 100.0);
        }
    }

    pub fn run() -> std::io::Result<()> {
        println!("========================================");
        println!(" ECOWINDOWS RESOURCE MANAGER v0.1");
        println!(" Geovanny Andrade - Windows x64");
        println!("========================================");
        super::monitor::report();
        let mut memory = MemoryStatus { length: size_of::<MemoryStatus>() as u32, ..Default::default() };
        if unsafe { GlobalMemoryStatusEx(&mut memory) } == 0 {
            return Err(std::io::Error::last_os_error());
        }
        println!("\n=== ECORAM ===");
        println!("RAM total: {:.2} GiB", super::gib(memory.total_phys));
        println!("RAM disponible: {:.2} GiB", super::gib(memory.avail_phys));
        println!("RAM utilizada: {:.2} GiB", super::gib(memory.total_phys.saturating_sub(memory.avail_phys)));
        println!("Carga de memoria: {}%", memory.memory_load);
        println!("\n=== ECODISK ===");
        disk("C:\\");
        disk("D:\\");
        let seconds = unsafe { GetTickCount64() } / 1000;
        println!("\n=== ECOSYSTEM ===");
        println!("Tiempo activo: {}h {}m {}s", seconds / 3600, seconds % 3600 / 60, seconds % 60);
        println!("\n=== ECOSECURITY ===");
        println!("Modo: SOLO DIAGNOSTICO");
        println!("Procesos terminados: 0");
        println!("Archivos eliminados: 0");
        println!("Servicios modificados: 0");
        println!("\nDIAGNOSTICO COMPLETADO");
        Ok(())
    }
}

#[cfg(any(windows, test))]
fn gib(bytes: u64) -> f64 {
    bytes as f64 / 1073741824.0
}

#[cfg(windows)]
fn main() {
    if let Err(e) = windows::run() {
        eprintln!("Error de diagnostico: {e}");
        std::process::exit(1);
    }
}

#[cfg(not(windows))]
fn main() {
    eprintln!("EcoWindows requiere Windows. Las pruebas de conversion pueden ejecutarse en otros sistemas.");
    std::process::exit(1);
}

#[cfg(test)]
mod tests {
    use super::gib;
    #[test]
    fn binary_units() {
        assert_eq!(gib(0), 0.0);
        assert_eq!(gib(1073741824), 1.0);
        assert_eq!(gib(1610612736), 1.5);
    }
}

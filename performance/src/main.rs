use std::{env, fs, io, path::{Path, PathBuf}, time::{Duration, Instant}};

fn matches(name: &str, query: &str) -> bool {
    name.to_lowercase().contains(&query.to_lowercase())
}
fn linked(meta: &fs::Metadata) -> bool {
    if meta.file_type().is_symlink() { return true; }
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        if meta.file_attributes() & 0x400 != 0 { return true; }
    }
    false
}
#[derive(Default, Debug)]
struct Stats { visited: usize, hits: usize, skipped: usize, limited: bool }
fn scan(root: &Path, query: &str, limit: usize, max_entries: usize, duration: Duration,
        mut emit: impl FnMut(&Path)) -> io::Result<Stats> {
    if query.trim().is_empty() || limit == 0 { return Err(io::Error::new(io::ErrorKind::InvalidInput, "empty query or limit")); }
    let md = fs::symlink_metadata(root)?;
    if !md.is_dir() || linked(&md) { return Err(io::Error::new(io::ErrorKind::InvalidInput, "root must be a real directory")); }
    let mut pending = vec![root.to_path_buf()];
    let mut stats = Stats::default();
    let start = Instant::now();
    'walk: while let Some(dir) = pending.pop() {
        if start.elapsed() >= duration { stats.limited = true; break; }
        // Recheck each directory before opening; this is not a security sandbox.
        match fs::symlink_metadata(&dir) {
            Ok(m) if m.is_dir() && !linked(&m) => {},
            _ => { stats.skipped += 1; continue; }
        }
        let entries = match fs::read_dir(dir) { Ok(v) => v, Err(_) => { stats.skipped += 1; continue; } };
        for entry in entries {
            if stats.visited >= max_entries || stats.hits >= limit || start.elapsed() >= duration {
                stats.limited = true; break 'walk;
            }
            stats.visited += 1;
            let e = match entry { Ok(v) => v, Err(_) => { stats.skipped += 1; continue; } };
            let p = e.path();
            let m = match fs::symlink_metadata(&p) { Ok(v) => v, Err(_) => { stats.skipped += 1; continue; } };
            if linked(&m) { stats.skipped += 1; continue; }
            if matches(&e.file_name().to_string_lossy(), query) {
                stats.hits += 1; emit(&p);
            }
            if m.is_dir() { pending.push(p); }
        }
    }
    Ok(stats)
}
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = env::args_os().skip(1).collect();
    if args.len() != 2 { eprintln!("Uso: eco-search.exe <carpeta local> <nombre parcial>"); std::process::exit(2); }
    let root = PathBuf::from(&args[0]);
    let q = args[1].to_string_lossy();
    let stats = scan(&root, &q, 200, 250_000, Duration::from_secs(30), |p| println!("{}", p.display()))?;
    eprintln!("visited={} hits={} skipped={} limited={}", stats.visited, stats.hits, stats.skipped, stats.limited);
    Ok(())
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn names() { assert!(matches("Plano.DXF", "dxf")); assert!(!matches("Plano.DXF", "dwg")); }
    #[test] fn bounded_and_nested() {
        let tmp = env::temp_dir().join(format!("eco-search-test-{}", std::process::id()));
        fs::create_dir(&tmp).unwrap();
        fs::create_dir(tmp.join("nested")).unwrap();
        fs::write(tmp.join("nested").join("Plano.DXF"), b"x").unwrap();
        fs::write(tmp.join("other.txt"), b"x").unwrap();
        let mut found = Vec::new();
        let s = scan(&tmp, "dxf", 200, 100, Duration::from_secs(5), |p| found.push(p.to_path_buf())).unwrap();
        assert_eq!(s.hits, 1); assert_eq!(found[0].file_name().unwrap(), "Plano.DXF");
        let b = scan(&tmp, "x", 200, 1, Duration::from_secs(5), |_| {}).unwrap();
        assert!(b.limited);
        fs::remove_dir_all(tmp).unwrap();
    }
}

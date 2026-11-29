//! Windows-native machine health probe, the counterpart of the macOS
//! `resource_guard.py` snapshot the Swift build renders. There is no daemon
//! here: `sysinfo` reads memory/swap/disk directly, so the data is always
//! fresh and the app stays self-contained. Tiers mirror the macOS guard
//! (GREEN > 30% free, YELLOW 10-30, RED < 10, FATAL < 5 or swap > 4 GB used)
//! so both platforms colour the same way.

use serde::Serialize;
use sysinfo::{Disks, System};

#[derive(Debug, Clone, Serialize)]
pub struct MemoryHealth {
    pub tier: String,
    pub free_pct: f64,
    pub used_gb: f64,
    pub total_gb: f64,
    pub swap_used_gb: f64,
    pub swap_total_gb: f64,
}

#[derive(Debug, Clone, Serialize)]
pub struct DiskHealth {
    pub tier: String,
    pub free_gb: f64,
    pub total_gb: f64,
    pub mount: String,
}

#[derive(Debug, Clone, Serialize)]
pub struct TopProcess {
    pub mb: u64,
    pub name: String,
}

#[derive(Debug, Clone, Serialize)]
pub struct CleanupCandidate {
    pub id: String,
    pub label: String,
    pub size_mb: f64,
    pub detail: String,
}

#[derive(Debug, Clone, Serialize)]
pub struct ResourceHealth {
    pub memory: MemoryHealth,
    pub disk: DiskHealth,
    pub top: Vec<TopProcess>,
    pub cleanup: Vec<CleanupCandidate>,
    pub ts: f64,
}

fn tier_for_free_pct(free_pct: f64, swap_used_gb: f64) -> String {
    if free_pct < 5.0 || swap_used_gb > 4.0 {
        "FATAL".into()
    } else if free_pct < 10.0 {
        "RED".into()
    } else if free_pct < 30.0 {
        "YELLOW".into()
    } else {
        "GREEN".into()
    }
}

fn disk_tier(free_gb: f64, total_gb: f64) -> String {
    let pct = if total_gb > 0.0 { free_gb / total_gb * 100.0 } else { 0.0 };
    if free_gb < 5.0 || pct < 2.0 {
        "FATAL".into()
    } else if free_gb < 15.0 || pct < 5.0 {
        "RED".into()
    } else if free_gb < 40.0 || pct < 10.0 {
        "YELLOW".into()
    } else {
        "GREEN".into()
    }
}

const GB: f64 = 1024.0 * 1024.0 * 1024.0;
const MB: f64 = 1024.0 * 1024.0;

pub fn probe() -> ResourceHealth {
    let mut sys = System::new();
    sys.refresh_memory();
    sys.refresh_processes(sysinfo::ProcessesToUpdate::All, true);

    let total = sys.total_memory() as f64;
    let avail = sys.available_memory() as f64;
    let used = sys.used_memory() as f64;
    let swap_total = sys.total_swap() as f64;
    let swap_used = sys.used_swap() as f64;
    let free_pct = if total > 0.0 { avail / total * 100.0 } else { 0.0 };

    let memory = MemoryHealth {
        tier: tier_for_free_pct(free_pct, swap_used / GB),
        free_pct,
        used_gb: used / GB,
        total_gb: total / GB,
        swap_used_gb: swap_used / GB,
        swap_total_gb: swap_total / GB,
    };

    // System drive: on Windows the mount of the system directory (C:\),
    // elsewhere the root. Pick the disk whose mount the temp dir sits on.
    let disks = Disks::new_with_refreshed_list();
    let tmp = std::env::temp_dir();
    let best = disks
        .iter()
        .filter(|d| tmp.starts_with(d.mount_point()))
        .max_by_key(|d| d.mount_point().as_os_str().len())
        .or_else(|| disks.iter().next());
    let disk = match best {
        Some(d) => {
            let free = d.available_space() as f64 / GB;
            let tot = d.total_space() as f64 / GB;
            DiskHealth {
                tier: disk_tier(free, tot),
                free_gb: free,
                total_gb: tot,
                mount: d.mount_point().to_string_lossy().into(),
            }
        }
        None => DiskHealth {
            tier: "GREEN".into(),
            free_gb: 0.0,
            total_gb: 0.0,
            mount: "?".into(),
        },
    };

    let mut procs: Vec<TopProcess> = sys
        .processes()
        .values()
        .map(|p| TopProcess {
            mb: (p.memory() as f64 / MB) as u64,
            name: p.name().to_string_lossy().into(),
        })
        .collect();
    procs.sort_by(|a, b| b.mb.cmp(&a.mb));
    procs.truncate(8);

    ResourceHealth {
        memory,
        disk,
        top: procs,
        cleanup: cleanup_candidates(),
        ts: std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_secs_f64())
            .unwrap_or(0.0),
    }
}

/// Directory size, best effort, capped so a huge tree does not stall the probe.
fn dir_size_mb(path: &std::path::Path, cap_entries: usize) -> f64 {
    let mut bytes = 0u64;
    let mut stack = vec![path.to_path_buf()];
    let mut seen = 0usize;
    while let Some(dir) = stack.pop() {
        if seen >= cap_entries {
            break;
        }
        let Ok(rd) = std::fs::read_dir(&dir) else { continue };
        for entry in rd.flatten() {
            seen += 1;
            if seen >= cap_entries {
                break;
            }
            let Ok(meta) = entry.metadata() else { continue };
            if meta.is_file() {
                bytes += meta.len();
            } else if meta.is_dir() {
                stack.push(entry.path());
            }
        }
    }
    bytes as f64 / MB
}

/// Conservative whitelist: only locations Windows itself treats as disposable.
/// Anything user-facing (Documents, Downloads, Recycle Bin) stays out.
pub fn cleanup_candidates() -> Vec<CleanupCandidate> {
    let mut out = Vec::new();
    let tmp = std::env::temp_dir();
    let mb = dir_size_mb(&tmp, 20_000);
    if mb >= 1.0 {
        out.push(CleanupCandidate {
            id: "temp".into(),
            label: "Temporary files".into(),
            size_mb: mb,
            detail: tmp.to_string_lossy().into(),
        });
    }
    if let Some(local) = dirs::cache_dir() {
        let ie_cache = local.join("Microsoft").join("Windows").join("INetCache");
        if ie_cache.is_dir() {
            let mb = dir_size_mb(&ie_cache, 20_000);
            if mb >= 1.0 {
                out.push(CleanupCandidate {
                    id: "inetcache".into(),
                    label: "Windows web cache".into(),
                    size_mb: mb,
                    detail: ie_cache.to_string_lossy().into(),
                });
            }
        }
    }
    out
}

/// Deletes the contents (not the folder) of a whitelisted cleanup id.
/// Locked/in-use files are skipped silently; that is normal on Windows.
/// Returns freed megabytes (measured before/after, so partial success shows).
pub fn apply_cleanup(ids: &[String]) -> Result<f64, String> {
    let before: f64 = cleanup_candidates().iter().map(|c| c.size_mb).sum();
    for id in ids {
        let target = match id.as_str() {
            "temp" => std::env::temp_dir(),
            "inetcache" => match dirs::cache_dir() {
                Some(local) => local.join("Microsoft").join("Windows").join("INetCache"),
                None => continue,
            },
            other => return Err(format!("unknown cleanup id: {other}")),
        };
        if let Ok(rd) = std::fs::read_dir(&target) {
            for entry in rd.flatten() {
                let path = entry.path();
                if path.is_dir() {
                    let _ = std::fs::remove_dir_all(&path);
                } else {
                    let _ = std::fs::remove_file(&path);
                }
            }
        }
    }
    let after: f64 = cleanup_candidates().iter().map(|c| c.size_mb).sum();
    Ok((before - after).max(0.0))
}

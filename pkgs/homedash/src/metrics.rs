//! Machine metrics, sampled on an interval.

use std::{path::PathBuf, time::Duration};

use sysinfo::System;
use tokio::sync::watch;

const SAMPLE: Duration = Duration::from_secs(2);

#[derive(Debug, Clone, Default)]
pub struct Metrics {
    /// Percent across all cores.
    pub cpu: f32,
    pub memory_used: u64,
    pub memory_total: u64,
    pub load: [f64; 3],
    /// Seconds.
    pub uptime: u64,
    pub disks: Vec<Disk>,
}

#[derive(Debug, Clone)]
pub struct Disk {
    pub mount: String,
    pub used: u64,
    pub total: u64,
}

impl Metrics {
    pub fn memory_text(&self) -> String {
        format!("{} / {}", bytes(self.memory_used), bytes(self.memory_total))
    }

    pub fn memory_percent(&self) -> u64 {
        percent(self.memory_used, self.memory_total)
    }

    pub fn uptime_text(&self) -> String {
        let days = self.uptime / 86_400;
        let hours = self.uptime % 86_400 / 3_600;
        let minutes = self.uptime % 3_600 / 60;

        match days {
            0 => format!("{hours}h {minutes}m"),
            _ => format!("{days}d {hours}h"),
        }
    }
}

impl Disk {
    pub fn usage_text(&self) -> String {
        format!("{} / {}", bytes(self.used), bytes(self.total))
    }

    pub fn percent(&self) -> u64 {
        percent(self.used, self.total)
    }
}

fn percent(part: u64, whole: u64) -> u64 {
    if whole == 0 {
        return 0;
    }

    part * 100 / whole
}

const UNITS: [&str; 5] = ["B", "KiB", "MiB", "GiB", "TiB"];

fn bytes(n: u64) -> String {
    let mut value = n as f64;
    let mut unit = 0;
    while value >= 1024.0 && unit < UNITS.len() - 1 {
        value /= 1024.0;
        unit += 1;
    }

    format!("{value:.1} {}", UNITS[unit])
}

pub fn spawn(disks: Vec<PathBuf>) -> watch::Receiver<Metrics> {
    let (tx, rx) = watch::channel(Metrics::default());

    // A thread, not a task: statvfs on a hung share blocks.
    std::thread::spawn(move || {
        let mut system = System::new().expect("sysinfo supports Linux");
        loop {
            // Usage is measured since the previous refresh.
            system.refresh_cpu_usage();
            system.refresh_memory();

            let load = System::load_average().unwrap_or_default();
            let metrics = Metrics {
                cpu: system.global_cpu_usage(),
                memory_used: system.used_memory(),
                memory_total: system.total_memory(),
                load: [load.one, load.five, load.fifteen],
                uptime: System::uptime().unwrap_or_default(),
                disks: disks.iter().filter_map(disk).collect(),
            };

            if tx.send(metrics).is_err() {
                return;
            }
            std::thread::sleep(SAMPLE);
        }
    });

    rx
}

/// Only the configured mounts, so a down network share can't stall sampling.
fn disk(mount: &PathBuf) -> Option<Disk> {
    let stat = rustix::fs::statvfs(mount)
        .inspect_err(|err| eprintln!("{}: {err}", mount.display()))
        .ok()?;

    // As df counts it: blocks reserved for root are neither used nor free.
    let used = (stat.f_blocks - stat.f_bfree) * stat.f_frsize;
    let available = stat.f_bavail * stat.f_frsize;

    Some(Disk {
        mount: mount.display().to_string(),
        used,
        total: used + available,
    })
}

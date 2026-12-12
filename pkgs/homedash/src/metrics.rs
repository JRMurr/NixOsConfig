//! Machine metrics, sampled on an interval.

use std::{collections::VecDeque, path::PathBuf, time::Duration};

use sysinfo::{ProcessRefreshKind, ProcessesToUpdate, System, UpdateKind, Users};
use tokio::sync::watch;

use crate::{
    chart::{Chart, chart},
    processes::{Process, SortBy, top},
};

const SAMPLE: Duration = Duration::from_secs(2);

/// Samples charted: five minutes.
const HISTORY: usize = 150;

/// Rows in each process table.
const TOP_PROCESSES: usize = 15;

/// Samples between rereads of the user list, for process owners.
const USERS_SAMPLES: u32 = 30;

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
    /// Percent per core.
    pub cores: Vec<f32>,
    pub cpu_chart: Chart,
    pub memory_chart: Chart,
    pub top_cpu: Vec<Process>,
    pub top_memory: Vec<Process>,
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

impl Process {
    pub fn memory_text(&self) -> String {
        bytes(self.memory)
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
        let mut users = Users::new().expect("sysinfo supports Linux");
        let mut cpu_history = VecDeque::with_capacity(HISTORY);
        let mut memory_history = VecDeque::with_capacity(HISTORY);

        for samples in 0.. {
            if samples % USERS_SAMPLES == 0 {
                users.refresh();
            }

            // Usage is measured since the previous refresh.
            system.refresh_cpu_usage();
            system.refresh_memory();
            system.refresh_processes_specifics(
                ProcessesToUpdate::All,
                true,
                ProcessRefreshKind::nothing()
                    .with_cpu()
                    .with_memory()
                    .with_user(UpdateKind::OnlyIfNotSet),
            );

            let cpu = system.global_cpu_usage();
            let memory_used = system.used_memory();
            let memory_total = system.total_memory();
            record(&mut cpu_history, cpu);
            record(
                &mut memory_history,
                percent(memory_used, memory_total) as f32,
            );

            let processes = processes(&system, &users);
            let load = System::load_average().unwrap_or_default();
            let metrics = Metrics {
                cpu,
                memory_used,
                memory_total,
                load: [load.one, load.five, load.fifteen],
                uptime: System::uptime().unwrap_or_default(),
                disks: disks.iter().filter_map(disk).collect(),
                cores: system.cpus().iter().map(|core| core.usage()).collect(),
                cpu_chart: chart(cpu_history.make_contiguous(), HISTORY),
                memory_chart: chart(memory_history.make_contiguous(), HISTORY),
                top_cpu: top(&processes, SortBy::Cpu, TOP_PROCESSES),
                top_memory: top(&processes, SortBy::Memory, TOP_PROCESSES),
            };

            if tx.send(metrics).is_err() {
                return;
            }
            std::thread::sleep(SAMPLE);
        }
    });

    rx
}

fn record(history: &mut VecDeque<f32>, sample: f32) {
    if history.len() == HISTORY {
        history.pop_front();
    }
    history.push_back(sample);
}

/// Processes, not their threads, with CPU as a share of the whole machine.
fn processes(system: &System, users: &Users) -> Vec<Process> {
    let cores = system.cpus().len().max(1) as f32;

    system
        .processes()
        .values()
        .filter(|process| process.thread_kind().is_none())
        .map(|process| Process {
            pid: process.pid().as_u32(),
            name: process.name().to_string_lossy().into_owned(),
            user: process
                .user_id()
                .and_then(|uid| users.get_user_by_id(uid))
                .map(|user| user.name().to_owned())
                .unwrap_or_default(),
            cpu: process.cpu_usage() / cores,
            memory: process.memory(),
        })
        .collect()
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

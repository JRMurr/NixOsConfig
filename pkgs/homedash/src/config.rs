use std::{net::SocketAddr, path::PathBuf};

use serde::Deserialize;

/// Written by the NixOS module; see hosts/thicc-server/homedash.nix.
#[derive(Debug, Deserialize)]
pub struct Config {
    pub listen: SocketAddr,
    pub assets: PathBuf,
    pub links: Vec<Link>,
    pub jobs: Vec<JobConfig>,
    /// Mount points to report usage for.
    pub disks: Vec<PathBuf>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct Link {
    pub name: String,
    pub url: String,
}

#[derive(Debug, Clone, Deserialize)]
pub struct JobConfig {
    /// systemd unit, e.g. `nix-cache-build.service`.
    pub unit: String,
    pub label: String,
    /// Expected steps, shown as pending before the job reaches them.
    pub steps: Vec<String>,
    /// The timer that runs it, e.g. `nix-cache-build.timer`.
    pub timer: Option<String>,
}

impl Config {
    pub fn load(path: &str) -> Result<Self, String> {
        let text = std::fs::read_to_string(path).map_err(|err| format!("{path}: {err}"))?;
        serde_json::from_str(&text).map_err(|err| format!("{path}: {err}"))
    }
}

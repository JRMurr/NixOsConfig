//! A home page for the server: links, machine metrics, and jobs to run.
//!
//! Usage: `homedash CONFIG.json`

mod ansi;
mod chart;
mod config;
mod failed;
mod jobs;
mod metrics;
mod processes;
mod progress;
mod systemd;
mod units;
mod web;

use std::{process::ExitCode, sync::Arc};

#[tokio::main]
async fn main() -> ExitCode {
    let Some(path) = std::env::args().nth(1) else {
        eprintln!("usage: homedash CONFIG.json");
        return ExitCode::FAILURE;
    };

    let config = match config::Config::load(&path) {
        Ok(config) => config,
        Err(err) => {
            eprintln!("{err}");
            return ExitCode::FAILURE;
        }
    };

    let app = Arc::new(web::App {
        host: sysinfo::System::host_name().unwrap_or_else(|_| "homedash".into()),
        // The store path's hash, in a build; anything stable otherwise.
        asset_version: config
            .assets
            .file_name()
            .map(|name| name.to_string_lossy().into_owned())
            .unwrap_or_default(),
        links: config.links.clone(),
        jobs: config.jobs.iter().cloned().map(jobs::Job::spawn).collect(),
        metrics: metrics::spawn(config.disks.clone()),
        failed: failed::spawn(),
    });

    let listener = match tokio::net::TcpListener::bind(config.listen).await {
        Ok(listener) => listener,
        Err(err) => {
            eprintln!("{}: {err}", config.listen);
            return ExitCode::FAILURE;
        }
    };

    // No graceful shutdown: it would wait on every open page's event
    // stream, and there is no state to save. SIGTERM just ends the process.
    eprintln!("listening on {}", config.listen);
    let served = axum::serve(listener, web::router(app, &config)).await;

    match served {
        Ok(()) => ExitCode::SUCCESS,
        Err(err) => {
            eprintln!("{err}");
            ExitCode::FAILURE
        }
    }
}

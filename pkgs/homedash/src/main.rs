//! A home page for the server: links, machine metrics, and jobs to run.
//!
//! Usage: `homedash CONFIG.json`

mod chart;
mod config;
mod failed;
mod jobs;
mod metrics;
mod processes;
mod progress;
mod systemd;
mod web;

use std::{process::ExitCode, sync::Arc};

use tokio::signal::unix::{SignalKind, signal};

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

    eprintln!("listening on {}", config.listen);
    let served = axum::serve(listener, web::router(app, &config))
        .with_graceful_shutdown(terminated())
        .await;

    match served {
        Ok(()) => ExitCode::SUCCESS,
        Err(err) => {
            eprintln!("{err}");
            ExitCode::FAILURE
        }
    }
}

async fn terminated() {
    let mut term = signal(SignalKind::terminate()).expect("can listen for SIGTERM");
    tokio::select! {
        _ = term.recv() => {}
        _ = tokio::signal::ctrl_c() => {}
    }
}

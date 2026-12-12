//! Watches for failed systemd units across the machine.

use std::time::Duration;

use tokio::sync::watch;

use crate::systemd;

const POLL: Duration = Duration::from_secs(10);

pub fn spawn() -> watch::Receiver<Vec<String>> {
    let (tx, rx) = watch::channel(Vec::new());

    tokio::spawn(async move {
        loop {
            match systemd::failed_units().await {
                Ok(units) => {
                    tx.send_if_modified(|current| {
                        let changed = *current != units;
                        *current = units;
                        changed
                    });
                }
                Err(err) => eprintln!("failed units: {err}"),
            }

            tokio::time::sleep(POLL).await;
        }
    });

    rx
}

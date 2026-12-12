//! Units and their logs, through systemctl and journalctl.

use std::process::Stdio;

use serde::Deserialize;

use crate::units::{Since, Unit};
use tokio::{
    io::{AsyncBufReadExt, BufReader, Lines},
    process::{Child, ChildStdout, Command},
};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Activity {
    Idle,
    Running,
    Failed,
}

#[derive(Debug)]
pub struct UnitStatus {
    pub activity: Activity,
    /// Empty once systemd unloads a finished unit.
    pub invocation: Option<String>,
}

pub async fn status(unit: &str) -> Result<UnitStatus, String> {
    let out =
        run(Command::new("systemctl").args(["show", unit, "--property=ActiveState,InvocationID"]))
            .await?;

    let mut status = UnitStatus {
        activity: Activity::Idle,
        invocation: None,
    };
    for line in out.lines() {
        let Some((key, value)) = line.split_once('=') else {
            continue;
        };

        match key {
            "ActiveState" => status.activity = activity(value),
            "InvocationID" if !value.is_empty() => status.invocation = Some(value.to_owned()),
            _ => {}
        }
    }

    Ok(status)
}

fn activity(active_state: &str) -> Activity {
    match active_state {
        // A oneshot is `activating` for as long as its script runs.
        "activating" | "deactivating" | "reloading" | "refreshing" => Activity::Running,
        "failed" => Activity::Failed,
        _ => Activity::Idle,
    }
}

/// Queues a start and returns; progress shows up in the journal.
pub async fn start(unit: &str) -> Result<(), String> {
    run(Command::new("systemctl").args(["start", "--no-block", unit]))
        .await
        .map(drop)
}

pub async fn stop(unit: &str) -> Result<(), String> {
    run(Command::new("systemctl").args(["stop", "--no-block", unit]))
        .await
        .map(drop)
}

/// When `timer` next fires, microseconds since the epoch.
pub async fn next_elapse(timer: &str) -> Result<Option<i64>, String> {
    let out = run(Command::new("systemctl").args([
        "show",
        timer,
        "--property=NextElapseUSecRealtime",
        "--timestamp=unix",
    ]))
    .await?;

    Ok(parse_next_elapse(&out))
}

/// `NextElapseUSecRealtime=@SECONDS`, empty when not scheduled.
fn parse_next_elapse(out: &str) -> Option<i64> {
    let seconds: i64 = out
        .trim()
        .strip_prefix("NextElapseUSecRealtime=@")?
        .parse()
        .ok()?;

    Some(seconds * 1_000_000)
}

/// Every unit in the failed state.
pub async fn failed_units() -> Result<Vec<String>, String> {
    let out = run(Command::new("systemctl").args([
        "list-units",
        "--state=failed",
        "--plain",
        "--no-legend",
        "--no-pager",
    ]))
    .await?;

    Ok(out
        .lines()
        .filter_map(|line| line.split_whitespace().next())
        .map(str::to_owned)
        .collect())
}

/// The unit's most recent invocation still in the journal.
pub async fn last_invocation(unit: &str) -> Result<Option<String>, String> {
    let out = run(Command::new("journalctl").args([
        "--unit",
        unit,
        "--reverse",
        "--lines=1",
        "--output=json",
        "--output-fields=_SYSTEMD_INVOCATION_ID,INVOCATION_ID",
        "--no-pager",
    ]))
    .await?;

    let Some(line) = out.lines().next() else {
        return Ok(None);
    };

    let fields: InvocationFields = serde_json::from_str(line).map_err(|err| err.to_string())?;

    // Output carries `_SYSTEMD_`; systemd's own lines about the unit don't.
    Ok(fields.systemd_invocation.or(fields.invocation))
}

#[derive(Deserialize)]
struct InvocationFields {
    #[serde(rename = "_SYSTEMD_INVOCATION_ID")]
    systemd_invocation: Option<String>,
    #[serde(rename = "INVOCATION_ID")]
    invocation: Option<String>,
}

pub struct Entry {
    /// Microseconds since the epoch.
    pub at: i64,
    /// Syslog priority, 0 (emergency) to 7 (debug).
    pub priority: Option<u8>,
    pub message: String,
}

/// Journal lines from the start of a range, then live as they are written.
/// journalctl ends when this is dropped.
pub struct Follow {
    lines: Lines<BufReader<ChildStdout>>,
    _child: Child,
}

/// An invocation's journal from its first line.
pub fn follow(invocation: &str) -> Result<Follow, String> {
    // The unit's output, then systemd's own lines about the run, which carry
    // its real start and end.
    spawn_follow(&[
        &format!("_SYSTEMD_INVOCATION_ID={invocation}"),
        "+",
        &format!("INVOCATION_ID={invocation}"),
        "--lines=all",
    ])
}

/// A unit's journal: the last `lines` lines since `since`.
pub fn follow_unit(unit: &str, since: Since, lines: usize) -> Result<Follow, String> {
    // `=` keeps a name from being read as an option.
    spawn_follow(&[
        &format!("--unit={unit}"),
        since.journalctl_arg(),
        &format!("--lines={lines}"),
    ])
}

fn spawn_follow(args: &[&str]) -> Result<Follow, String> {
    let mut child = Command::new("journalctl")
        .args(args)
        .args([
            "--follow",
            "--output=json",
            "--output-fields=MESSAGE,PRIORITY",
            "--no-pager",
        ])
        .stdout(Stdio::piped())
        .kill_on_drop(true)
        .spawn()
        .map_err(|err| format!("journalctl: {err}"))?;

    let stdout = child.stdout.take().expect("stdout is piped");

    Ok(Follow {
        lines: BufReader::new(stdout).lines(),
        _child: child,
    })
}

/// Every unit systemd has loaded, active or not.
pub async fn list_units() -> Result<Vec<Unit>, String> {
    let out =
        run(Command::new("systemctl").args(["list-units", "--all", "--output=json", "--no-pager"]))
            .await?;

    serde_json::from_str(&out).map_err(|err| format!("list-units: {err}"))
}

impl Follow {
    /// `None` once journalctl exits.
    pub async fn next(&mut self) -> Option<Entry> {
        loop {
            let line = self.lines.next_line().await.ok()??;
            if let Some(entry) = parse_entry(&line) {
                return Some(entry);
            }
        }
    }
}

#[derive(Deserialize)]
struct RawEntry {
    #[serde(rename = "__REALTIME_TIMESTAMP")]
    at: String,
    #[serde(rename = "MESSAGE")]
    message: Option<Message>,
    #[serde(rename = "PRIORITY")]
    priority: Option<String>,
}

/// journalctl prints a message that isn't valid UTF-8 as its bytes.
#[derive(Deserialize)]
#[serde(untagged)]
enum Message {
    Text(String),
    Bytes(Vec<u8>),
}

fn parse_entry(line: &str) -> Option<Entry> {
    let raw: RawEntry = serde_json::from_str(line).ok()?;

    let message = match raw.message? {
        Message::Text(text) => text,
        Message::Bytes(bytes) => String::from_utf8_lossy(&bytes).into_owned(),
    };

    Some(Entry {
        at: raw.at.parse().ok()?,
        priority: raw.priority.and_then(|priority| priority.parse().ok()),
        message,
    })
}

async fn run(command: &mut Command) -> Result<String, String> {
    let out = command
        .output()
        .await
        .map_err(|err| format!("{command:?}: {err}"))?;

    if !out.status.success() {
        return Err(String::from_utf8_lossy(&out.stderr).trim().to_owned());
    }

    Ok(String::from_utf8_lossy(&out.stdout).into_owned())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn next_elapse() {
        assert_eq!(
            parse_next_elapse("NextElapseUSecRealtime=@1797051970\n"),
            Some(1_797_051_970_000_000)
        );
        assert_eq!(parse_next_elapse("NextElapseUSecRealtime=\n"), None);
    }

    #[test]
    fn entry_with_text_message() {
        let entry =
            parse_entry(r#"{"__REALTIME_TIMESTAMP":"1765500000000000","MESSAGE":"OK: desktop"}"#)
                .unwrap();

        assert_eq!(entry.at, 1_765_500_000_000_000);
        assert_eq!(entry.message, "OK: desktop");
        assert_eq!(entry.priority, None);
    }

    #[test]
    fn entry_with_byte_message() {
        let entry = parse_entry(
            r#"{"__REALTIME_TIMESTAMP":"1","PRIORITY":"3","MESSAGE":[27,91,48,109,104,105]}"#,
        )
        .unwrap();

        assert_eq!(entry.message, "\u{1b}[0mhi");
        assert_eq!(entry.priority, Some(3));
    }
}

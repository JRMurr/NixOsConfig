//! Watches each job's unit and keeps a view of its latest run.

use std::{collections::VecDeque, time::Duration};

use tokio::{sync::watch, task::JoinHandle};

use crate::{
    config::JobConfig,
    progress::{Progress, StepState},
    systemd::{self, Activity},
};

const POLL: Duration = Duration::from_secs(1);

/// Polls between timer reads; its next run only moves when it fires.
const TIMER_POLLS: u32 = 30;

/// Lines kept for the log panel.
const LOG_LINES: usize = 300;

#[derive(Debug, Clone)]
pub struct JobView {
    pub config: JobConfig,
    pub activity: Activity,
    /// First and latest line of the run, microseconds since the epoch.
    pub started: Option<i64>,
    pub latest: Option<i64>,
    /// When the job's timer next fires, microseconds since the epoch.
    pub next_run: Option<i64>,
    pub progress: Progress,
    pub log: VecDeque<String>,
}

/// A step as shown: a step left running by a stopped unit was cut short.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StepView {
    Pending,
    Running,
    Ok,
    Failed,
    Skipped,
    Interrupted,
}

impl JobView {
    fn new(config: JobConfig) -> Self {
        let progress = Progress::new(&config.steps);

        Self {
            config,
            activity: Activity::Idle,
            started: None,
            latest: None,
            next_run: None,
            progress,
            log: VecDeque::new(),
        }
    }

    pub fn running(&self) -> bool {
        self.activity == Activity::Running
    }

    pub fn steps(&self) -> Vec<(&str, StepView)> {
        let running = self.running();

        self.progress
            .steps()
            .iter()
            .map(|step| {
                let view = match step.state {
                    StepState::Pending => StepView::Pending,
                    StepState::Running if running => StepView::Running,
                    StepState::Running => StepView::Interrupted,
                    StepState::Ok => StepView::Ok,
                    StepState::Failed => StepView::Failed,
                    StepState::Skipped => StepView::Skipped,
                };
                (step.name.as_str(), view)
            })
            .collect()
    }

    /// When the run started, in local time.
    pub fn started_at(&self) -> Option<String> {
        local_time(self.started?)
    }

    pub fn next_run_at(&self) -> Option<String> {
        local_time(self.next_run?)
    }

    /// How long the run has taken: so far while running, in all once done.
    pub fn duration_text(&self) -> Option<String> {
        let started = self.started?;
        let end = match self.running() {
            true => jiff::Timestamp::now().as_microsecond(),
            false => self.latest?,
        };

        Some(duration_text(end - started))
    }

    fn reset(&mut self) {
        self.started = None;
        self.latest = None;
        self.progress = Progress::new(&self.config.steps);
        self.log.clear();
    }

    fn push(&mut self, entry: systemd::Entry) {
        self.started.get_or_insert(entry.at);
        self.latest = Some(entry.at);
        self.progress.apply(&entry.message);

        if self.log.len() == LOG_LINES {
            self.log.pop_front();
        }
        self.log.push_back(entry.message);
    }
}

#[derive(Debug, Clone, Copy, serde::Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Action {
    Start,
    Stop,
}

pub struct Job {
    pub config: JobConfig,
    view: watch::Sender<JobView>,
}

impl Job {
    pub fn spawn(config: JobConfig) -> std::sync::Arc<Self> {
        let (view, _) = watch::channel(JobView::new(config.clone()));
        let job = std::sync::Arc::new(Self { config, view });

        tokio::spawn(watch_unit(job.clone()));

        job
    }

    pub fn subscribe(&self) -> watch::Receiver<JobView> {
        self.view.subscribe()
    }

    pub fn view(&self) -> JobView {
        self.view.borrow().clone()
    }

    pub async fn run(&self, action: Action) -> Result<(), String> {
        match action {
            Action::Start => systemd::start(&self.config.unit).await,
            Action::Stop => systemd::stop(&self.config.unit).await,
        }
    }
}

struct Following {
    invocation: String,
    task: JoinHandle<()>,
}

async fn watch_unit(job: std::sync::Arc<Job>) {
    let unit = &job.config.unit;
    let mut following: Option<Following> = None;
    let mut polls = 0;

    loop {
        if let Some(timer) = &job.config.timer
            && polls % TIMER_POLLS == 0
        {
            let next_run = systemd::next_elapse(timer).await.unwrap_or_else(|err| {
                eprintln!("{timer}: {err}");
                None
            });
            job.view.send_if_modified(|view| {
                let changed = view.next_run != next_run;
                view.next_run = next_run;
                changed
            });
        }
        polls += 1;

        let status = match systemd::status(unit).await {
            Ok(status) => status,
            Err(err) => {
                eprintln!("{unit}: {err}");
                tokio::time::sleep(POLL).await;
                continue;
            }
        };

        // An unloaded unit no longer names its last run, so ask the journal.
        let invocation = match (status.invocation, &following) {
            (Some(id), _) => Some(id),
            (None, Some(_)) => None,
            (None, None) => systemd::last_invocation(unit).await.unwrap_or_else(|err| {
                eprintln!("{unit}: {err}");
                None
            }),
        };

        if let Some(invocation) = invocation {
            let is_new = following
                .as_ref()
                .is_none_or(|f| f.invocation != invocation);
            if is_new {
                if let Some(old) = following.take() {
                    old.task.abort();
                }

                job.view.send_modify(JobView::reset);
                following = Some(Following {
                    task: tokio::spawn(read_log(job.clone(), invocation.clone())),
                    invocation,
                });
            }
        }

        job.view.send_if_modified(|view| {
            let changed = view.activity != status.activity;
            view.activity = status.activity;
            changed
        });

        tokio::time::sleep(POLL).await;
    }
}

fn local_time(micros: i64) -> Option<String> {
    let at = jiff::Timestamp::from_microsecond(micros).ok()?;

    Some(
        at.to_zoned_datetime(jiff::tz::TimeZone::system())
            .strftime("%a %b %-d, %H:%M")
            .to_string(),
    )
}

/// `micros` as its two largest units, e.g. `1h 12m`.
fn duration_text(micros: i64) -> String {
    let seconds = micros.max(0) / 1_000_000;
    let (hours, minutes) = (seconds / 3_600, seconds % 3_600 / 60);

    match (hours, minutes) {
        (0, 0) => format!("{seconds}s"),
        (0, _) => format!("{minutes}m {}s", seconds % 60),
        _ => format!("{hours}h {minutes}m"),
    }
}

async fn read_log(job: std::sync::Arc<Job>, invocation: String) {
    let mut follow = match systemd::follow(&invocation) {
        Ok(follow) => follow,
        Err(err) => {
            eprintln!("{}: {err}", job.config.unit);
            return;
        }
    };

    while let Some(entry) = follow.next().await {
        job.view.send_modify(|view| view.push(entry));
    }
}

#[cfg(test)]
mod tests {
    use super::duration_text;

    const SECOND: i64 = 1_000_000;

    #[test]
    fn durations() {
        assert_eq!(duration_text(-SECOND), "0s");
        assert_eq!(duration_text(42 * SECOND), "42s");
        assert_eq!(duration_text(125 * SECOND), "2m 5s");
        assert_eq!(duration_text((3 * 3_600 + 7 * 60 + 9) * SECOND), "3h 7m");
    }
}

//! Watches each job's unit and keeps a view of its latest run.

use std::{collections::VecDeque, time::Duration};

use tokio::{sync::watch, task::JoinHandle};

use crate::{
    config::JobConfig,
    progress::{Progress, StepState},
    systemd::{self, Activity},
};

const POLL: Duration = Duration::from_secs(1);

/// Lines kept for the log panel.
const LOG_LINES: usize = 300;

#[derive(Debug, Clone)]
pub struct JobView {
    pub config: JobConfig,
    pub activity: Activity,
    /// First line of the run, microseconds since the epoch.
    pub started: Option<i64>,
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
        let at = jiff::Timestamp::from_microsecond(self.started?).ok()?;

        Some(
            at.to_zoned_datetime(jiff::tz::TimeZone::system())
                .strftime("%a %b %-d, %H:%M")
                .to_string(),
        )
    }

    fn reset(&mut self) {
        self.started = None;
        self.progress = Progress::new(&self.config.steps);
        self.log.clear();
    }

    fn push(&mut self, entry: systemd::Entry) {
        self.started.get_or_insert(entry.at);
        self.progress.apply(&entry.message);

        if self.log.len() == LOG_LINES {
            self.log.pop_front();
        }
        self.log.push_back(entry.message);
    }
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

    pub async fn start(&self) -> Result<(), String> {
        systemd::start(&self.config.unit).await
    }
}

struct Following {
    invocation: String,
    task: JoinHandle<()>,
}

async fn watch_unit(job: std::sync::Arc<Job>) {
    let unit = &job.config.unit;
    let mut following: Option<Following> = None;

    loop {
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

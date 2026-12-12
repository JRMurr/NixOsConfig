//! Pages, fragments and the live update stream.

use std::{convert::Infallible, sync::Arc, time::Duration};

use askama::Template;
use axum::{
    Router,
    extract::{Path, Query, State},
    http::{HeaderMap, StatusCode},
    response::{
        Html, IntoResponse, Response,
        sse::{Event, KeepAlive, Sse},
    },
    routing::{get, post},
};
use serde::Deserialize;
use tokio::sync::{mpsc, watch};
use tokio_stream::{StreamExt, wrappers::ReceiverStream};
use tower_http::services::ServeDir;

use crate::{
    ansi,
    config::{Config, Link},
    jobs::{Action, Job, JobView, StepView},
    metrics::Metrics,
    processes::Process,
    systemd::{self, Activity, Entry},
    units::{self, Kind, Severity, Since, Unit},
};

/// How often a client is sent what changed, at most. Batches log lines.
const FLUSH: Duration = Duration::from_millis(250);

/// Lines a unit's log opens with.
const LOG_BACKLOG: usize = 500;

/// Lines a unit's log keeps in the page as it follows.
const MAX_LOG_LINES: usize = 2000;

pub struct App {
    pub host: String,
    /// Changes with every build, so a deploy never serves cached assets.
    pub asset_version: String,
    pub links: Vec<Link>,
    pub jobs: Vec<Arc<Job>>,
    pub metrics: watch::Receiver<Metrics>,
    pub failed: watch::Receiver<Vec<String>>,
}

pub fn router(app: Arc<App>, config: &Config) -> Router {
    Router::new()
        .route("/", get(index))
        .route("/events", get(events))
        .route("/jobs/{index}/{action}", post(act))
        .route("/units", get(units_page))
        .route("/units/list", get(unit_list))
        .route("/units/log", get(unit_log))
        .nest_service("/assets", ServeDir::new(&config.assets))
        .with_state(app)
}

#[derive(Template)]
#[template(path = "index.html")]
struct Index<'a> {
    host: &'a str,
    asset_version: &'a str,
    links: &'a [Link],
    metrics: Metrics,
    failed: Vec<String>,
    jobs: Vec<JobView>,
}

#[derive(Template)]
#[template(path = "processes.html")]
struct ProcessesPart<'a> {
    processes: &'a [Process],
}

#[derive(Template)]
#[template(path = "failed.html")]
struct FailedPart<'a> {
    failed: &'a [String],
}

#[derive(Template)]
#[template(path = "metrics.html")]
struct MetricsPart<'a> {
    metrics: &'a Metrics,
}

#[derive(Template)]
#[template(path = "job_status.html")]
struct JobStatusPart<'a> {
    index: usize,
    job: &'a JobView,
}

#[derive(Template)]
#[template(path = "action_error.html")]
struct ActionError {
    message: String,
}

#[derive(Template)]
#[template(path = "job_log.html")]
struct JobLogPart<'a> {
    job: &'a JobView,
}

async fn index(State(app): State<Arc<App>>) -> Response {
    let page = Index {
        host: &app.host,
        asset_version: &app.asset_version,
        links: &app.links,
        metrics: app.metrics.borrow().clone(),
        failed: app.failed.borrow().clone(),
        jobs: app.jobs.iter().map(|job| job.view()).collect(),
    };

    render(&page)
}

async fn act(
    State(app): State<Arc<App>>,
    Path((index, action)): Path<(usize, Action)>,
    headers: HeaderMap,
) -> Response {
    // A cross-site form can't set this header, so it stands in for a CSRF token.
    if !headers.contains_key("hx-request") {
        return StatusCode::FORBIDDEN.into_response();
    }

    let Some(job) = app.jobs.get(index) else {
        return StatusCode::NOT_FOUND.into_response();
    };

    // The body replaces the job's error slot; the stream shows the run.
    match job.run(action).await {
        Ok(()) => Html(String::new()).into_response(),
        Err(message) => render(&ActionError { message }),
    }
}

#[derive(Deserialize)]
struct UnitsQuery {
    unit: Option<String>,
    #[serde(default)]
    q: String,
    #[serde(default)]
    kind: Kind,
    #[serde(default)]
    since: Since,
    #[serde(default)]
    grep: String,
}

impl UnitsQuery {
    /// The unit to show, if it could be one.
    fn selected(&self) -> Option<String> {
        self.unit.clone().filter(|unit| units::valid_name(unit))
    }
}

#[derive(Template)]
#[template(path = "units.html")]
struct UnitsPage<'a> {
    host: &'a str,
    asset_version: &'a str,
    units: Vec<Unit>,
    query: String,
    kind: Kind,
    selected: Option<String>,
    since: Since,
    grep: String,
    max_lines: usize,
}

#[derive(Template)]
#[template(path = "unit_list.html")]
struct UnitListPart {
    units: Vec<Unit>,
    query: String,
    kind: Kind,
    selected: Option<String>,
    since: Since,
}

struct LogLine {
    time: String,
    severity: Severity,
    /// Escaped, with the message's terminal colours as spans.
    html: String,
}

#[derive(Template)]
#[template(path = "log_lines.html")]
struct LogLinesPart<'a> {
    lines: &'a [LogLine],
}

#[derive(Template)]
#[template(path = "log_reset.html")]
struct LogResetPart<'a> {
    lines: &'a [LogLine],
    since: Since,
    grep: &'a str,
}

async fn units_page(State(app): State<Arc<App>>, Query(query): Query<UnitsQuery>) -> Response {
    let units = match systemd::list_units().await {
        Ok(all) => units::select(&all, &query.q, query.kind),
        Err(err) => return (StatusCode::INTERNAL_SERVER_ERROR, err).into_response(),
    };

    render(&UnitsPage {
        host: &app.host,
        asset_version: &app.asset_version,
        units,
        selected: query.selected(),
        query: query.q,
        kind: query.kind,
        since: query.since,
        grep: query.grep,
        max_lines: MAX_LOG_LINES,
    })
}

async fn unit_list(Query(query): Query<UnitsQuery>) -> Response {
    let units = match systemd::list_units().await {
        Ok(all) => units::select(&all, &query.q, query.kind),
        Err(err) => return (StatusCode::INTERNAL_SERVER_ERROR, err).into_response(),
    };

    render(&UnitListPart {
        units,
        selected: query.selected(),
        query: query.q,
        kind: query.kind,
        since: query.since,
    })
}

async fn unit_log(Query(query): Query<UnitsQuery>) -> Response {
    let Some(unit) = query.selected() else {
        return StatusCode::BAD_REQUEST.into_response();
    };

    let (tx, rx) = mpsc::channel(8);
    tokio::spawn(stream_log(unit, query.since, query.grep, tx));

    Sse::new(ReceiverStream::new(rx).map(Ok::<_, Infallible>))
        .keep_alive(KeepAlive::default())
        .into_response()
}

/// Sends a unit's log in batches until the client goes. The first batch
/// replaces the panel, so a reconnect doesn't repeat lines.
async fn stream_log(unit: String, since: Since, grep: String, tx: mpsc::Sender<Event>) {
    let mut follow = match systemd::follow_unit(&unit, since, LOG_BACKLOG) {
        Ok(follow) => follow,
        Err(err) => {
            eprintln!("{unit}: {err}");
            return;
        }
    };

    let mut batch = Vec::new();
    let mut first = true;
    let mut tick = tokio::time::interval(FLUSH);
    loop {
        tokio::select! {
            entry = follow.next() => {
                // journalctl ended; the page reconnects and starts over.
                let Some(entry) = entry else { return };
                if units::matches(&entry.message, &grep) {
                    batch.push(log_line(entry));
                }
            }
            _ = tick.tick() => {
                if batch.is_empty() && !first {
                    continue;
                }

                let event = match first {
                    true => event("reset", &LogResetPart { lines: &batch, since, grep: &grep }),
                    false => event("lines", &LogLinesPart { lines: &batch }),
                };
                if tx.send(event).await.is_err() {
                    return;
                }

                batch.clear();
                first = false;
            }
            // A quiet unit sends nothing to fail on, so watch for the close.
            _ = tx.closed() => return,
        }
    }
}

fn log_line(entry: Entry) -> LogLine {
    let time = jiff::Timestamp::from_microsecond(entry.at)
        .map(|at| {
            at.to_zoned_datetime(jiff::tz::TimeZone::system())
                .strftime("%b %-d %H:%M:%S")
                .to_string()
        })
        .unwrap_or_default();

    LogLine {
        time,
        severity: units::severity(entry.priority),
        html: ansi::to_html(&entry.message),
    }
}

async fn events(State(app): State<Arc<App>>) -> impl IntoResponse {
    let (tx, rx) = mpsc::channel(32);
    tokio::spawn(pump(app, tx));

    Sse::new(ReceiverStream::new(rx).map(Ok::<_, Infallible>)).keep_alive(KeepAlive::default())
}

/// Sends a client every part that changed, until it disconnects.
async fn pump(app: Arc<App>, tx: mpsc::Sender<Event>) {
    let mut metrics = app.metrics.clone();
    let mut failed = app.failed.clone();
    let mut jobs: Vec<_> = app.jobs.iter().map(|job| job.subscribe()).collect();

    // The page may be stale by the time the stream opens.
    metrics.mark_changed();
    failed.mark_changed();
    for job in &mut jobs {
        job.mark_changed();
    }

    let mut tick = tokio::time::interval(FLUSH);
    loop {
        tick.tick().await;

        let mut events = Vec::new();

        if metrics.has_changed().unwrap_or(false) {
            let metrics = metrics.borrow_and_update().clone();
            events.push(event("metrics", &MetricsPart { metrics: &metrics }));
            events.push(event(
                "processes-cpu",
                &ProcessesPart {
                    processes: &metrics.top_cpu,
                },
            ));
            events.push(event(
                "processes-memory",
                &ProcessesPart {
                    processes: &metrics.top_memory,
                },
            ));
        }

        if failed.has_changed().unwrap_or(false) {
            let failed = failed.borrow_and_update().clone();
            events.push(event("failed", &FailedPart { failed: &failed }));
        }

        for (index, job) in jobs.iter_mut().enumerate() {
            if !job.has_changed().unwrap_or(false) {
                continue;
            }

            let job = job.borrow_and_update().clone();
            events.push(event(
                &format!("job-{index}-status"),
                &JobStatusPart { index, job: &job },
            ));
            events.push(event(
                &format!("job-{index}-log"),
                &JobLogPart { job: &job },
            ));
        }

        for event in events {
            if tx.send(event).await.is_err() {
                return;
            }
        }
    }
}

fn event(name: &str, part: &impl Template) -> Event {
    let html = part.render().unwrap_or_else(|err| format!("render: {err}"));
    Event::default().event(name).data(html)
}

fn render(page: &impl Template) -> Response {
    match page.render() {
        Ok(html) => Html(html).into_response(),
        Err(err) => (StatusCode::INTERNAL_SERVER_ERROR, err.to_string()).into_response(),
    }
}

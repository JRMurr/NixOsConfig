//! Pages, fragments and the live update stream.

use std::{convert::Infallible, sync::Arc, time::Duration};

use askama::Template;
use axum::{
    Router,
    extract::{Path, State},
    http::{HeaderMap, StatusCode},
    response::{
        Html, IntoResponse, Response,
        sse::{Event, KeepAlive, Sse},
    },
    routing::{get, post},
};
use tokio::sync::{mpsc, watch};
use tokio_stream::{StreamExt, wrappers::ReceiverStream};
use tower_http::services::ServeDir;

use crate::{
    config::{Config, Link},
    jobs::{Job, JobView, StepView},
    metrics::Metrics,
    systemd::Activity,
};

/// How often a client is sent what changed, at most. Batches log lines.
const FLUSH: Duration = Duration::from_millis(250);

pub struct App {
    pub host: String,
    pub links: Vec<Link>,
    pub jobs: Vec<Arc<Job>>,
    pub metrics: watch::Receiver<Metrics>,
}

pub fn router(app: Arc<App>, config: &Config) -> Router {
    Router::new()
        .route("/", get(index))
        .route("/events", get(events))
        .route("/jobs/{index}/start", post(start))
        .nest_service("/assets", ServeDir::new(&config.assets))
        .with_state(app)
}

#[derive(Template)]
#[template(path = "index.html")]
struct Index<'a> {
    host: &'a str,
    links: &'a [Link],
    metrics: Metrics,
    jobs: Vec<JobView>,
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
#[template(path = "start_error.html")]
struct StartError {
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
        links: &app.links,
        metrics: app.metrics.borrow().clone(),
        jobs: app.jobs.iter().map(|job| job.view()).collect(),
    };

    render(&page)
}

async fn start(
    State(app): State<Arc<App>>,
    Path(index): Path<usize>,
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
    match job.start().await {
        Ok(()) => Html(String::new()).into_response(),
        Err(message) => render(&StartError { message }),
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
    let mut jobs: Vec<_> = app.jobs.iter().map(|job| job.subscribe()).collect();

    // The page may be stale by the time the stream opens.
    metrics.mark_changed();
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

//! Web integration-test tier (`R32` F129, `R69`–`R77`, `R80`, `R83`).
//!
//! Lives in `crates/web/tests/web/main.rs` with no file-level `#![cfg(feature = "web")]`
//! because `rs-launch-blueprint-web` is an optional workspace member (`R69` revision 11).

#[path = "../common/mod.rs"]
mod common;
mod contract_mapper;
mod idempotency;
mod middleware_settings_probes;
mod problems;
mod projects_and_pagination;
mod rate_limit_and_cors;
mod settings_and_edges;
mod telemetry_contract;
mod web_properties;
mod web_serve_contract;

use std::collections::BTreeMap;
use std::sync::{Arc, Mutex, OnceLock};

use axum::body::{Body, to_bytes};
use axum::http::Response;
use serde_json::Value;
use tracing::field::{Field, Visit};
use tracing::instrument::WithSubscriber as _;
use tracing::metadata::LevelFilter;
use tracing::subscriber::Interest;
use tracing::{Dispatch, Event, Id, Metadata, Subscriber};

/// Decode a response body as JSON, asserting valid UTF-8 and valid JSON syntax.
pub(crate) async fn response_json(res: Response<Body>) -> Value {
    let bytes = to_bytes(res.into_body(), usize::MAX)
        .await
        .expect("read response body");
    serde_json::from_slice(&bytes).unwrap_or_else(|err| {
        panic!(
            "expected valid JSON body, got error `{err}` on bytes: {:?}",
            String::from_utf8_lossy(&bytes)
        )
    })
}

/// Captured tracing event record for testing access logs and panic events without adding
/// `tracing-subscriber` to `crates/web` (`R58`, `R75`).
#[derive(Debug, Clone)]
pub(crate) struct CapturedEvent {
    pub(crate) target: String,
    pub(crate) level: tracing::Level,
    pub(crate) fields: BTreeMap<String, String>,
}

#[derive(Default)]
struct MapVisitor(BTreeMap<String, String>);

impl Visit for MapVisitor {
    fn record_debug(&mut self, field: &Field, value: &dyn std::fmt::Debug) {
        self.0.insert(field.name().to_owned(), format!("{value:?}"));
    }

    fn record_str(&mut self, field: &Field, value: &str) {
        self.0.insert(field.name().to_owned(), value.to_owned());
    }

    fn record_u64(&mut self, field: &Field, value: u64) {
        self.0.insert(field.name().to_owned(), value.to_string());
    }

    fn record_i64(&mut self, field: &Field, value: i64) {
        self.0.insert(field.name().to_owned(), value.to_string());
    }

    fn record_f64(&mut self, field: &Field, value: f64) {
        self.0.insert(field.name().to_owned(), value.to_string());
    }

    fn record_bool(&mut self, field: &Field, value: bool) {
        self.0.insert(field.name().to_owned(), value.to_string());
    }
}

/// Keeps `tracing-core`'s `LOCKED_DISPATCHERS` above 1 live entry without setting a global
/// default subscriber (`has_been_set()` stays false for `telemetry_contract`). Without a second
/// registered dispatcher, `tracing-core` 0.1.36 sets `has_just_one = true`, causing concurrent
/// threads with no thread-local subscriber to register callsites via `Rebuilder::JustOne` against
/// `NoSubscriber` and poison shared callsites with `Interest::never()`.
struct ScopedDispatchAnchor;

impl Subscriber for ScopedDispatchAnchor {
    fn register_callsite(&self, _metadata: &'static Metadata<'static>) -> Interest {
        Interest::sometimes()
    }

    fn enabled(&self, _metadata: &Metadata<'_>) -> bool {
        false
    }

    fn max_level_hint(&self) -> Option<LevelFilter> {
        Some(LevelFilter::TRACE)
    }

    fn new_span(&self, _span: &tracing::span::Attributes<'_>) -> Id {
        Id::from_u64(1)
    }

    fn record(&self, _span: &Id, _values: &tracing::span::Record<'_>) {}

    fn record_follows_from(&self, _span: &Id, _follows: &Id) {}

    fn event(&self, _event: &Event<'_>) {}

    fn enter(&self, _span: &Id) {}

    fn exit(&self, _span: &Id) {}
}

fn ensure_scoped_dispatch_anchor() {
    static ANCHOR: OnceLock<Dispatch> = OnceLock::new();
    let _ = ANCHOR.get_or_init(|| Dispatch::new(ScopedDispatchAnchor));
}

/// Minimal thread-safe capturing recorder for scoped async test assertions without installing a
/// global subscriber (`R58`, `R75`).
#[derive(Clone, Default)]
pub(crate) struct CapturingSubscriber {
    events: Arc<Mutex<Vec<CapturedEvent>>>,
}

impl Subscriber for CapturingSubscriber {
    fn enabled(&self, _metadata: &Metadata<'_>) -> bool {
        true
    }

    fn max_level_hint(&self) -> Option<LevelFilter> {
        Some(LevelFilter::TRACE)
    }

    fn new_span(&self, _span: &tracing::span::Attributes<'_>) -> Id {
        Id::from_u64(1)
    }

    fn record(&self, _span: &Id, _values: &tracing::span::Record<'_>) {}

    fn record_follows_from(&self, _span: &Id, _follows: &Id) {}

    fn event(&self, event: &Event<'_>) {
        self.record_event(event);
    }

    fn enter(&self, _span: &Id) {}

    fn exit(&self, _span: &Id) {}
}

impl CapturingSubscriber {
    pub(crate) fn new() -> Self {
        ensure_scoped_dispatch_anchor();
        Self::default()
    }

    pub(crate) fn events(&self) -> Vec<CapturedEvent> {
        self.events.lock().expect("events lock").clone()
    }

    fn record_event(&self, event: &Event<'_>) {
        let mut visitor = MapVisitor::default();
        event.record(&mut visitor);
        let meta = event.metadata();
        self.events
            .lock()
            .expect("events lock")
            .push(CapturedEvent {
                target: meta.target().to_owned(),
                level: *meta.level(),
                fields: visitor.0,
            });
    }

    /// Run `fut` with all tracing events emitted on this task routed exclusively into `self`.
    pub(crate) async fn capture<F: std::future::Future>(&self, fut: F) -> F::Output {
        ensure_scoped_dispatch_anchor();
        async {
            tracing::callsite::rebuild_interest_cache();
            fut.await
        }
        .with_subscriber(self.clone())
        .await
    }
}

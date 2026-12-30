//! Property-based tests for `crates/web` invariants (`R33`, `R72`, `R73`, `R74`, ADR 0002).
//!
//! Covers three high-ROI stateful/parser seams in `cargo test --workspace`
//! (or `cargo test -p rs-launch-blueprint-web --test web web_properties::`):
//! 1. Opaque base64 cursor pagination (`pagination.rs`)
//! 2. Compare-and-set stateful idempotency store model check (`idempotency_store.rs`)
//! 3. Rate-limit policy parsing and GCRA admission/capacity invariants (`rate_limit.rs`)

use std::collections::{BTreeMap, BTreeSet};
use std::net::{IpAddr, Ipv4Addr};
use std::num::NonZeroU32;
use std::str::FromStr;
use std::sync::{Arc, OnceLock};
use std::time::{Duration, Instant};

use axum::extract::{FromRef, FromRequestParts};
use axum::http::{Request, StatusCode};
use base64::Engine as _;
use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use proptest::prelude::*;
use rs_launch_blueprint::{PortError, Project};
use rs_launch_blueprint_web::{
    CachedResponse, ClaimToken, CompletedOutcome, CursorError, FakeClock, IdempotencyBegin,
    IdempotencyCacheKey, IdempotencyStore, InMemoryIdempotencyStore, InMemoryRateLimitStore,
    MAX_PAGE_LIMIT, PageRequest, Pagination, PaginationLimits, PayloadFingerprint, RateLimitKey,
    RateLimitPolicy, RateLimitStore, WebError, WebSettings, compute_fingerprint, decode_cursor,
    encode_cursor, paginate_slice, retry_after_seconds,
};

fn test_runtime() -> &'static tokio::runtime::Runtime {
    static RT: OnceLock<tokio::runtime::Runtime> = OnceLock::new();
    RT.get_or_init(|| {
        tokio::runtime::Builder::new_current_thread()
            .build()
            .expect("build current-thread tokio runtime for extractor tests")
    })
}

#[derive(Clone, Default)]
struct PaginationState {
    limits: PaginationLimits,
    settings: WebSettings,
}

impl FromRef<PaginationState> for PaginationLimits {
    fn from_ref(input: &PaginationState) -> Self {
        input.limits
    }
}

impl FromRef<PaginationState> for WebSettings {
    fn from_ref(input: &PaginationState) -> Self {
        input.settings.clone()
    }
}

fn extract_pagination(query: &str) -> Result<PageRequest, WebError> {
    let uri = if query.is_empty() {
        "/v1/projects".to_owned()
    } else {
        format!("/v1/projects?{query}")
    };
    let req = Request::builder()
        .uri(&uri)
        .body(())
        .expect("build synthetic request");
    let (mut parts, ()) = req.into_parts();
    let state = PaginationState::default();
    test_runtime()
        .block_on(Pagination::from_request_parts(&mut parts, &state))
        .map(|Pagination(page_req)| page_req)
}

fn percent_encode_query_value(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    for byte in raw.bytes() {
        let unreserved = byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'_' | b'.' | b'~');
        if unreserved {
            out.push(char::from(byte));
        } else {
            use std::fmt::Write as _;
            let _ = write!(&mut out, "%{byte:02X}");
        }
    }
    out
}

fn non_empty_unicode_strategy() -> impl Strategy<Value = String> {
    proptest::collection::vec(any::<char>(), 1..=64).prop_map(|chars| chars.into_iter().collect())
}

fn corrupted_cursor_strategy() -> impl Strategy<Value = String> {
    let padded = non_empty_unicode_strategy().prop_map(|s| format!("{}=", encode_cursor(&s)));
    let truncated_mod_1 = proptest::collection::vec(
        prop::sample::select(
            b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_".to_vec(),
        ),
        0..=16,
    )
    .prop_map(|mut bytes| {
        // Length `4*k + 1` is always invalid unpadded base64.
        let rem = bytes.len() % 4;
        let pad = (5 - rem) % 4;
        bytes.extend(std::iter::repeat_n(b'A', pad));
        String::from_utf8(bytes).expect("ASCII base64 bytes")
    });
    let illegal_char = (
        "[A-Za-z0-9_-]{0,12}",
        prop::sample::select(vec!['!', '+', '/', '=', ' ', '@', '*', '$']),
        "[A-Za-z0-9_-]{0,12}",
    )
        .prop_map(|(a, bad, b)| format!("{a}{bad}{b}"));
    let invalid_utf8 = proptest::collection::vec(any::<u8>(), 0..=16).prop_map(|mut tail| {
        let mut raw = Vec::with_capacity(tail.len() + 2);
        raw.push(0xff);
        raw.push(0xfe);
        raw.append(&mut tail);
        URL_SAFE_NO_PAD.encode(raw)
    });

    prop_oneof![
        Just(String::new()),
        padded,
        truncated_mod_1,
        illegal_char,
        invalid_utf8,
    ]
}

fn scrambled_projects_strategy() -> impl Strategy<Value = Vec<Project>> {
    proptest::collection::btree_set("[a-z0-9_-]{1,20}", 0..60).prop_flat_map(|ids| {
        let count = ids.len();
        let id_vec: Vec<String> = ids.into_iter().collect();
        proptest::collection::vec(
            (
                any::<u32>(),
                "[A-Za-z0-9 _-]{1,16}",
                prop::option::of("[a-z]{2,8}"),
            ),
            count..=count,
        )
        .prop_map(move |metas| {
            let mut pairs: Vec<(u32, Project)> = id_vec
                .iter()
                .cloned()
                .zip(metas)
                .map(|(id, (rank, name, workspace))| {
                    (
                        rank,
                        Project {
                            id,
                            name,
                            workspace,
                        },
                    )
                })
                .collect();
            pairs.sort_by_key(|(rank, _)| *rank);
            pairs.into_iter().map(|(_, p)| p).collect()
        })
    })
}

// ============================================================================
// 1. Opaque base64 cursor pagination (`pagination.rs`)
// ============================================================================

proptest! {
    #[test]
    fn cursor_encode_decode_round_trips_for_any_non_empty_id(id in non_empty_unicode_strategy()) {
        let encoded = encode_cursor(&id);
        prop_assert!(!encoded.is_empty());
        prop_assert!(!encoded.contains('='), "cursor must be unpadded base64");
        prop_assert!(
            !encoded.contains('+') && !encoded.contains('/'),
            "cursor must be URL-safe base64"
        );
        prop_assert_eq!(decode_cursor(&encoded), Ok(id));
    }

    #[test]
    fn decode_cursor_never_panics_on_arbitrary_strings(raw in any::<String>()) {
        match decode_cursor(&raw) {
            Ok(decoded) => {
                prop_assert!(!raw.is_empty());
                prop_assert_eq!(decode_cursor(&encode_cursor(&decoded)), Ok(decoded));
            }
            Err(CursorError::Empty) => prop_assert!(raw.is_empty()),
            Err(CursorError::InvalidBase64 | CursorError::InvalidUtf8) => {
                prop_assert!(!raw.is_empty());
            }
        }
    }

    #[test]
    fn corrupted_or_truncated_cursors_always_produce_invalid_cursor_error(
        bad in corrupted_cursor_strategy(),
    ) {
        prop_assert!(
            decode_cursor(&bad).is_err(),
            "expected invalid cursor error for {bad:?}"
        );
        let query = format!("cursor={}", percent_encode_query_value(&bad));
        let err = extract_pagination(&query).expect_err("extractor must reject corrupted cursor");
        prop_assert_eq!(err.status(), StatusCode::BAD_REQUEST);
        prop_assert_eq!(err.code(), "invalid_cursor");
    }

    #[test]
    fn pagination_extractor_rejects_out_of_range_limits_with_422(
        limit in prop_oneof![Just(0u32), (MAX_PAGE_LIMIT + 1)..=10_000u32],
    ) {
        let err = extract_pagination(&format!("limit={limit}"))
            .expect_err("out-of-range limit must be rejected without clamping");
        prop_assert_eq!(err.status(), StatusCode::UNPROCESSABLE_ENTITY);
        prop_assert_eq!(err.code(), "validation_failed");
    }

    #[test]
    fn cursor_pagination_walk_yields_exact_sorted_dataset_without_duplicates_or_drops(
        projects in scrambled_projects_strategy(),
        limit in 1u32..=MAX_PAGE_LIMIT,
    ) {
        let mut expected = projects.clone();
        expected.sort_by(|a, b| a.id.cmp(&b.id));

        let mut collected: Vec<Project> = Vec::with_capacity(projects.len());
        let mut cursor: Option<String> = None;
        let max_pages = projects.len() + 1;
        let mut page_count = 0usize;

        loop {
            page_count += 1;
            prop_assert!(
                page_count <= max_pages,
                "cursor walk exceeded upper bound ({max_pages} pages)"
            );

            let query = match &cursor {
                Some(c) => format!("limit={limit}&cursor={c}"),
                None => format!("limit={limit}"),
            };
            let req = extract_pagination(&query).expect("valid pagination query");
            prop_assert_eq!(
                req.limit.as_usize(),
                limit as usize,
                "extractor must preserve requested limit without clamping"
            );
            let page = paginate_slice(projects.clone(), &req, |p| p.id.as_str());

            prop_assert!(page.items.len() <= limit as usize);
            let has_more = collected.len() + page.items.len() < expected.len();
            prop_assert_eq!(
                page.next_cursor.is_some(),
                has_more,
                "next_cursor must be present if and only if more items remain"
            );
            if page.next_cursor.is_some() {
                prop_assert_eq!(
                    page.items.len(),
                    limit as usize,
                    "non-final pages must be full"
                );
            }
            for pair in page.items.windows(2) {
                prop_assert!(
                    pair[0].id < pair[1].id,
                    "page items must be strictly ascending"
                );
            }
            if let Some(prev_cursor) = &cursor {
                let prev_id = decode_cursor(prev_cursor).expect("decode emitted cursor");
                for item in &page.items {
                    prop_assert!(
                        item.id > prev_id,
                        "every item on subsequent page must sort strictly after cursor"
                    );
                }
            }

            collected.extend(page.items);
            match page.next_cursor {
                Some(next) => cursor = Some(next),
                None => break,
            }
        }

        prop_assert_eq!(collected, expected);

        // Cursor strictly past every ASCII project ID yields empty page with next_cursor: None.
        let past_end_cursor = encode_cursor("~");
        let past_req = extract_pagination(&format!("limit={limit}&cursor={past_end_cursor}"))
            .expect("valid past-end cursor");
        let past_page = paginate_slice(projects, &past_req, |p| p.id.as_str());
        prop_assert!(past_page.items.is_empty());
        prop_assert!(past_page.next_cursor.is_none());
    }
}

// ============================================================================
// 2. Compare-and-set stateful idempotency store (`idempotency_store.rs`)
// ============================================================================

#[derive(Debug, Clone)]
enum TokenSelection {
    /// Active in-flight claim token for the target key (falls back to observed/bogus if absent).
    ActiveForKey,
    /// Previously observed token from any key/generation (exercises stale & cross-key rejection).
    Observed(usize),
    /// Unissued synthetic token.
    Bogus(u64),
}

#[derive(Debug, Clone)]
enum StoreOp {
    Begin {
        key_idx: usize,
        fp_idx: usize,
    },
    Complete {
        key_idx: usize,
        token_sel: TokenSelection,
        replayable: bool,
        status_offset: u16,
        body_tag: u8,
    },
    Abandon {
        key_idx: usize,
        token_sel: TokenSelection,
    },
    AdvanceTime {
        secs: u64,
    },
}

fn token_selection_strategy() -> impl Strategy<Value = TokenSelection> {
    prop_oneof![
        4 => Just(TokenSelection::ActiveForKey),
        3 => (0usize..32).prop_map(TokenSelection::Observed),
        1 => prop_oneof![Just(0u64), Just(999_999u64)].prop_map(TokenSelection::Bogus),
    ]
}

fn store_op_strategy() -> impl Strategy<Value = StoreOp> {
    prop_oneof![
        5 => (0usize..6, 0usize..3).prop_map(|(key_idx, fp_idx)| StoreOp::Begin { key_idx, fp_idx }),
        3 => (0usize..6, token_selection_strategy(), any::<bool>(), 0u16..=4, any::<u8>()).prop_map(
            |(key_idx, token_sel, replayable, status_offset, body_tag)| StoreOp::Complete {
                key_idx,
                token_sel,
                replayable,
                status_offset,
                body_tag,
            },
        ),
        2 => (0usize..6, token_selection_strategy()).prop_map(|(key_idx, token_sel)| StoreOp::Abandon {
            key_idx,
            token_sel,
        }),
        2 => (0u64..=12).prop_map(|secs| StoreOp::AdvanceTime { secs }),
    ]
}

#[derive(Debug, Clone)]
enum ModelSlot {
    InFlight {
        token: ClaimToken,
        fingerprint: PayloadFingerprint,
        expires_at: Instant,
    },
    Done {
        fingerprint: PayloadFingerprint,
        outcome: CompletedOutcome,
        expires_at: Instant,
        last_used: u64,
    },
}

impl ModelSlot {
    fn expires_at(&self) -> Instant {
        match self {
            Self::InFlight { expires_at, .. } | Self::Done { expires_at, .. } => *expires_at,
        }
    }
}

#[derive(Debug)]
struct ReferenceIdempotencyModel {
    ttl: Duration,
    in_flight_deadline: Duration,
    max_entries: usize,
    now: Instant,
    tick: u64,
    entries: BTreeMap<usize, ModelSlot>,
}

#[derive(Debug, PartialEq, Eq)]
enum ModelBeginResult {
    Fresh,
    InFlight,
    Replay(CachedResponse),
    Completed,
    Mismatch,
    Unavailable,
}

impl ReferenceIdempotencyModel {
    fn new(
        ttl: Duration,
        in_flight_deadline: Duration,
        max_entries: usize,
        start: Instant,
    ) -> Self {
        Self {
            ttl,
            in_flight_deadline,
            max_entries: max_entries.max(1),
            now: start,
            tick: 0,
            entries: BTreeMap::new(),
        }
    }

    fn advance(&mut self, delta: Duration) {
        self.now += delta;
    }

    fn active_token(&self, key_idx: usize) -> Option<ClaimToken> {
        match self.entries.get(&key_idx) {
            Some(ModelSlot::InFlight { token, .. }) => Some(*token),
            _ => None,
        }
    }

    fn begin(&mut self, key_idx: usize, fingerprint: PayloadFingerprint) -> ModelBeginResult {
        if self
            .entries
            .get(&key_idx)
            .is_some_and(|slot| self.now >= slot.expires_at())
        {
            self.entries.remove(&key_idx);
        }

        self.tick = self.tick.saturating_add(1);
        let tick = self.tick;

        if let Some(slot) = self.entries.get_mut(&key_idx) {
            return match slot {
                ModelSlot::InFlight {
                    fingerprint: fp, ..
                } => {
                    if *fp != fingerprint {
                        ModelBeginResult::Mismatch
                    } else {
                        ModelBeginResult::InFlight
                    }
                }
                ModelSlot::Done {
                    fingerprint: fp,
                    outcome,
                    last_used,
                    ..
                } => {
                    if *fp != fingerprint {
                        ModelBeginResult::Mismatch
                    } else {
                        *last_used = tick;
                        match outcome {
                            CompletedOutcome::Replayable(cached) => {
                                ModelBeginResult::Replay(cached.clone())
                            }
                            CompletedOutcome::Unreplayable => ModelBeginResult::Completed,
                        }
                    }
                }
            };
        }

        if self.entries.len() >= self.max_entries {
            let now = self.now;
            self.entries.retain(|_, slot| now < slot.expires_at());
        }

        if self.entries.len() >= self.max_entries {
            let victim = self
                .entries
                .iter()
                .filter_map(|(k, slot)| match slot {
                    ModelSlot::Done { last_used, .. } => Some((*k, *last_used)),
                    ModelSlot::InFlight { .. } => None,
                })
                .min_by_key(|(_, used)| *used)
                .map(|(k, _)| k);

            match victim {
                Some(evict_key) => {
                    self.entries.remove(&evict_key);
                }
                None => return ModelBeginResult::Unavailable,
            }
        }

        ModelBeginResult::Fresh
    }

    fn record_fresh(&mut self, key_idx: usize, token: ClaimToken, fingerprint: PayloadFingerprint) {
        self.entries.insert(
            key_idx,
            ModelSlot::InFlight {
                token,
                fingerprint,
                expires_at: self.now + self.in_flight_deadline,
            },
        );
    }

    fn complete(&mut self, key_idx: usize, token: ClaimToken, outcome: CompletedOutcome) -> bool {
        self.tick = self.tick.saturating_add(1);
        let tick = self.tick;
        let matched = match self.entries.get(&key_idx) {
            Some(ModelSlot::InFlight {
                token: current,
                fingerprint,
                ..
            }) if *current == token => Some(*fingerprint),
            _ => None,
        };
        if let Some(fingerprint) = matched {
            self.entries.insert(
                key_idx,
                ModelSlot::Done {
                    fingerprint,
                    outcome,
                    expires_at: self.now + self.ttl,
                    last_used: tick,
                },
            );
            true
        } else {
            false
        }
    }

    fn abandon(&mut self, key_idx: usize, token: ClaimToken) -> bool {
        let matches = matches!(
            self.entries.get(&key_idx),
            Some(ModelSlot::InFlight { token: current, .. }) if *current == token
        );
        if matches {
            self.entries.remove(&key_idx);
            true
        } else {
            false
        }
    }
}

fn cache_key_for(idx: usize) -> IdempotencyCacheKey {
    IdempotencyCacheKey {
        method: "POST".to_owned(),
        path: "/v1/projects".to_owned(),
        query: if idx.is_multiple_of(2) {
            String::new()
        } else {
            format!("scope={}", idx / 2)
        },
        idempotency_key: format!("key-{}", idx % 3),
    }
}

fn pick_token(
    model: &ReferenceIdempotencyModel,
    key_idx: usize,
    sel: &TokenSelection,
    observed: &[ClaimToken],
) -> ClaimToken {
    match sel {
        TokenSelection::ActiveForKey => model
            .active_token(key_idx)
            .or_else(|| observed.last().copied())
            .unwrap_or_else(|| ClaimToken::new(0)),
        TokenSelection::Observed(idx) => {
            if observed.is_empty() {
                ClaimToken::new(0)
            } else {
                observed[idx % observed.len()]
            }
        }
        TokenSelection::Bogus(raw) => ClaimToken::new(*raw),
    }
}

proptest! {
    #[test]
    fn idempotency_store_matches_reference_model_for_cas_ttl_and_capacity(
        max_entries in 1usize..=5,
        ops in proptest::collection::vec(store_op_strategy(), 1..=60),
    ) {
        let ttl = Duration::from_secs(10);
        let in_flight_deadline = Duration::from_secs(3);
        let start = Instant::now();
        let clock = Arc::new(FakeClock::new(start));
        let store = InMemoryIdempotencyStore::with_clock(
            ttl,
            in_flight_deadline,
            max_entries,
            Arc::clone(&clock),
        );
        let mut model = ReferenceIdempotencyModel::new(ttl, in_flight_deadline, max_entries, start);

        let keys: Vec<IdempotencyCacheKey> = (0..6).map(cache_key_for).collect();
        let fps: [PayloadFingerprint; 3] = [
            compute_fingerprint(b"payload-alpha"),
            compute_fingerprint(b"payload-beta"),
            compute_fingerprint(b"payload-gamma"),
        ];

        let mut observed_tokens: Vec<ClaimToken> = Vec::new();
        let mut last_token_raw = 0u64;

        for op in ops {
            match op {
                StoreOp::Begin { key_idx, fp_idx } => {
                    let key = &keys[key_idx];
                    let fp = fps[fp_idx];
                    let expected = model.begin(key_idx, fp);
                    let actual = store.begin(key, fp);

                    match (expected, actual) {
                        (ModelBeginResult::Fresh, Ok(IdempotencyBegin::Fresh(tok))) => {
                            prop_assert!(
                                tok.raw() > last_token_raw,
                                "claim tokens must be strictly monotonic: {} <= {}",
                                tok.raw(),
                                last_token_raw
                            );
                            last_token_raw = tok.raw();
                            observed_tokens.push(tok);
                            model.record_fresh(key_idx, tok, fp);
                        }
                        (ModelBeginResult::InFlight, Ok(IdempotencyBegin::InFlight))
                        | (ModelBeginResult::Completed, Ok(IdempotencyBegin::Completed))
                        | (ModelBeginResult::Mismatch, Ok(IdempotencyBegin::Mismatch)) => {}
                        (
                            ModelBeginResult::Replay(exp_resp),
                            Ok(IdempotencyBegin::Replay(act_resp)),
                        ) => {
                            prop_assert_eq!(act_resp, exp_resp);
                        }
                        (ModelBeginResult::Unavailable, Err(PortError::Unavailable { .. })) => {
                            // Store may only refuse capacity when every slot holds an active InFlight claim.
                            prop_assert_eq!(model.entries.len(), max_entries);
                            for slot in model.entries.values() {
                                prop_assert!(
                                    matches!(slot, ModelSlot::InFlight { .. }),
                                    "Unavailable returned while non-InFlight slot existed"
                                );
                            }
                        }
                        (exp, act) => {
                            prop_assert!(
                                false,
                                "begin divergence for key {key_idx}: expected {exp:?}, got {act:?}"
                            );
                        }
                    }
                }
                StoreOp::Complete {
                    key_idx,
                    token_sel,
                    replayable,
                    status_offset,
                    body_tag,
                } => {
                    let key = &keys[key_idx];
                    let token = pick_token(&model, key_idx, &token_sel, &observed_tokens);
                    let outcome = if replayable {
                        CompletedOutcome::Replayable(CachedResponse {
                            status: 200 + status_offset,
                            headers: vec![(
                                "content-type".to_owned(),
                                b"application/json".to_vec(),
                            )],
                            body: vec![body_tag; 4],
                        })
                    } else {
                        CompletedOutcome::Unreplayable
                    };
                    let expected = model.complete(key_idx, token, outcome.clone());
                    let actual = store
                        .complete(key, token, outcome)
                        .expect("complete must not fail on unpoisoned store");
                    prop_assert_eq!(actual, expected, "complete mismatch for key {}", key_idx);
                }
                StoreOp::Abandon { key_idx, token_sel } => {
                    let key = &keys[key_idx];
                    let token = pick_token(&model, key_idx, &token_sel, &observed_tokens);
                    let expected = model.abandon(key_idx, token);
                    let actual = store
                        .abandon(key, token)
                        .expect("abandon must not fail on unpoisoned store");
                    prop_assert_eq!(actual, expected, "abandon mismatch for key {}", key_idx);
                }
                StoreOp::AdvanceTime { secs } => {
                    let delta = Duration::from_secs(secs);
                    clock.advance(delta);
                    model.advance(delta);
                }
            }

            prop_assert!(
                model.entries.len() <= max_entries,
                "model entry count {} exceeded max_entries {max_entries}",
                model.entries.len()
            );
        }
    }
}

// ============================================================================
// 3. Rate-limit policy parsing and GCRA invariants (`rate_limit.rs`)
// ============================================================================

#[derive(Debug, Clone, Copy)]
struct UnitSpec {
    alias: &'static str,
    canonical: &'static str,
    period_secs: u64,
}

fn unit_spec_strategy() -> impl Strategy<Value = UnitSpec> {
    prop_oneof![
        Just(UnitSpec {
            alias: "s",
            canonical: "second",
            period_secs: 1
        }),
        Just(UnitSpec {
            alias: "sec",
            canonical: "second",
            period_secs: 1
        }),
        Just(UnitSpec {
            alias: "second",
            canonical: "second",
            period_secs: 1
        }),
        Just(UnitSpec {
            alias: "m",
            canonical: "minute",
            period_secs: 60
        }),
        Just(UnitSpec {
            alias: "min",
            canonical: "minute",
            period_secs: 60
        }),
        Just(UnitSpec {
            alias: "minute",
            canonical: "minute",
            period_secs: 60
        }),
        Just(UnitSpec {
            alias: "h",
            canonical: "hour",
            period_secs: 3_600
        }),
        Just(UnitSpec {
            alias: "hr",
            canonical: "hour",
            period_secs: 3_600
        }),
        Just(UnitSpec {
            alias: "hour",
            canonical: "hour",
            period_secs: 3_600
        }),
        Just(UnitSpec {
            alias: "d",
            canonical: "day",
            period_secs: 86_400
        }),
        Just(UnitSpec {
            alias: "day",
            canonical: "day",
            period_secs: 86_400
        }),
    ]
}

fn rate_count_strategy() -> impl Strategy<Value = u32> {
    prop_oneof![
        3 => 1u32..=1_000u32,
        1 => Just(u32::MAX),
        2 => 1u32..=u32::MAX,
    ]
}

fn invalid_policy_strategy() -> impl Strategy<Value = String> {
    let valid_units: BTreeSet<&str> = [
        "s", "sec", "second", "m", "min", "minute", "h", "hr", "hour", "d", "day",
    ]
    .into_iter()
    .collect();
    let bad_unit = "[a-zA-Z]{1,12}".prop_filter("must not be a supported unit", move |u| {
        !valid_units.contains(u.to_ascii_lowercase().as_str())
    });

    prop_oneof![
        Just(String::new()),
        Just("   ".to_owned()),
        unit_spec_strategy().prop_map(|u| format!("0/{}", u.alias)),
        (1u32..=10_000, unit_spec_strategy()).prop_map(|(n, u)| format!("-{n}/{}", u.alias)),
        (1u32..=10_000).prop_map(|n| n.to_string()),
        (1u32..=10_000, unit_spec_strategy()).prop_map(|(n, u)| format!("{n}/{}/extra", u.alias)),
        (1u32..=10_000, bad_unit).prop_map(|(n, u)| format!("{n}/{u}")),
        unit_spec_strategy().prop_map(|u| format!("abc/{}", u.alias)),
    ]
}

proptest! {
    #[test]
    fn rate_limit_policy_display_and_from_str_round_trip(
        count in rate_count_strategy(),
        unit in unit_spec_strategy(),
        uppercase in any::<bool>(),
        pad_left in "[ ]{0,2}",
        pad_mid in "[ ]{0,2}",
        pad_right in "[ ]{0,2}",
        burst in 1u32..=1_000u32,
    ) {
        let alias = if uppercase {
            unit.alias.to_ascii_uppercase()
        } else {
            unit.alias.to_owned()
        };
        let raw = format!("{pad_left}{count}{pad_mid}/{pad_mid}{alias}{pad_right}");
        let parsed = RateLimitPolicy::from_str(&raw).expect("valid policy must parse");

        prop_assert_eq!(parsed.rate().get(), count);
        prop_assert_eq!(parsed.period(), Duration::from_secs(unit.period_secs));
        prop_assert_eq!(parsed.burst().get(), count);
        prop_assert_eq!(
            parsed.policy_header_value(),
            format!("\"default\";q={count};w={}", unit.period_secs)
        );

        let rendered = parsed.to_string();
        prop_assert_eq!(&rendered, &format!("{count}/{}", unit.canonical));

        let reparsed: RateLimitPolicy = rendered.parse().expect("rendered policy must re-parse");
        prop_assert_eq!(reparsed, parsed);
        prop_assert_eq!(reparsed.to_string(), rendered.as_str());

        let with_custom_burst = parsed.with_burst(NonZeroU32::new(burst).expect("non-zero burst"));
        prop_assert_eq!(with_custom_burst.burst().get(), burst);
        prop_assert_eq!(with_custom_burst.to_string(), rendered.as_str());
    }

    #[test]
    fn rate_limit_policy_parse_never_panics_and_rejects_malformed_inputs(
        arbitrary in any::<String>(),
        malformed in invalid_policy_strategy(),
    ) {
        if let Ok(parsed) = arbitrary.parse::<RateLimitPolicy>() {
            let round_tripped: RateLimitPolicy = parsed
                .to_string()
                .parse()
                .expect("parsed policy Display form must always re-parse");
            prop_assert_eq!(round_tripped, parsed);
        }

        prop_assert!(
            malformed.parse::<RateLimitPolicy>().is_err(),
            "malformed policy must fail to parse: {malformed:?}"
        );
    }

    #[test]
    fn retry_after_seconds_is_always_positive_tight_ceiling(
        secs in 0u64..=10_000_000u64,
        nanos in 0u32..1_000_000_000u32,
    ) {
        let wait = Duration::new(secs, nanos);
        let rounded = retry_after_seconds(wait);
        prop_assert!(rounded >= 1, "Retry-After must never be zero");
        prop_assert!(
            Duration::from_secs(rounded) >= wait,
            "Retry-After ({rounded}s) truncated below true wait ({wait:?})"
        );
        if wait >= Duration::from_secs(1) {
            prop_assert!(
                Duration::from_secs(rounded - 1) < wait,
                "Retry-After ({rounded}s) is not tight ceiling for {wait:?}"
            );
        } else {
            prop_assert_eq!(rounded, 1);
        }
    }

    #[test]
    fn gcra_rate_limit_store_enforces_burst_recovery_and_capacity_bound(
        rate in 1u32..=50u32,
        burst in 1u32..=16u32,
        max_entries in 1usize..=8usize,
        unit in prop_oneof![Just("second"), Just("minute"), Just("hour")],
    ) {
        let policy = format!("{rate}/{unit}")
            .parse::<RateLimitPolicy>()
            .expect("valid policy")
            .with_burst(NonZeroU32::new(burst).expect("non-zero burst"));
        let store = InMemoryRateLimitStore::new(max_entries);
        let t0 = Instant::now();
        let primary = RateLimitKey::Ip(IpAddr::V4(Ipv4Addr::new(198, 51, 100, 1)));

        // Exactly `burst` instantaneous requests are admitted with descending remaining tokens.
        for idx in 0..burst {
            let decision = store.check(&primary, &policy, t0);
            prop_assert!(decision.allowed, "request {} within burst {burst} denied", idx + 1);
            prop_assert_eq!(decision.remaining, burst - 1 - idx);
            prop_assert!(decision.retry_after_seconds.is_none());
        }

        // Next request at the same instant is throttled with positive Retry-After.
        let denied = store.check(&primary, &policy, t0);
        prop_assert!(!denied.allowed);
        prop_assert_eq!(denied.remaining, 0);
        prop_assert!(denied.retry_after_seconds.is_some_and(|s| s >= 1));

        // One nanosecond before the emission interval elapses, the bucket is still throttled.
        let t_before = t0 + policy.emission_interval() - Duration::from_nanos(1);
        let still_denied = store.check(&primary, &policy, t_before);
        prop_assert!(
            !still_denied.allowed,
            "request 1 ns before emission interval must remain denied"
        );
        prop_assert_eq!(still_denied.remaining, 0);
        prop_assert!(still_denied.retry_after_seconds.is_some_and(|s| s >= 1));

        // At exactly one emission interval, one token has recovered and the request is admitted.
        let t1 = t0 + policy.emission_interval();
        let recovered = store.check(&primary, &policy, t1);
        prop_assert!(recovered.allowed, "request at emission interval should recover");

        // Distinct client IPs fill free slots up to `max_entries`, then fail open without
        // exceeding capacity or resetting existing live buckets.
        prop_assert_eq!(store.len(), 1);
        for octet in 2..=(u8::try_from(max_entries + 6).expect("small capacity fits in u8")) {
            let key = RateLimitKey::Ip(IpAddr::V4(Ipv4Addr::new(198, 51, 100, octet)));
            let decision = store.check(&key, &policy, t1);
            prop_assert!(decision.allowed);
            prop_assert_eq!(
                store.len(),
                (octet as usize).min(max_entries),
                "store must track new keys until max_entries, then hold steady"
            );
        }

        // Primary IP spent its recovered token at `t1` and must still be throttled after saturation.
        let primary_after_overflow = store.check(&primary, &policy, t1);
        prop_assert!(
            !primary_after_overflow.allowed,
            "saturation must preserve the existing primary bucket"
        );
    }
}

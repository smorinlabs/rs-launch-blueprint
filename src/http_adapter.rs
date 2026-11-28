//! Synchronous HTTP adapter for [`ProjectsPort`] backed by `ureq`.
//!
//! Gated behind the root library's default-on `http` feature so minimal library consumers can
//! opt out with `default-features = false`. Every HTTP status and schema-drift condition is
//! mapped explicitly per operation.

use std::fmt;
use std::sync::Arc;
use std::time::Duration;

use rs_launch_blueprint_core::{
    CreateProjectInput, PortError, Project, ProjectQuery, ProjectsPort, Token,
};
use serde::{Deserialize, Serialize};
use zeroize::Zeroizing;

/// Default global request timeout applied by [`HttpProjectsPort::new`].
pub const DEFAULT_HTTP_TIMEOUT: Duration = Duration::from_secs(30);

type HeaderInjector = Arc<dyn Fn() -> Vec<(String, String)> + Send + Sync>;

/// Concrete HTTP [`ProjectsPort`] adapter using blocking `ureq`.
///
/// Cheap to clone: cloning shares the underlying HTTP connection pool and optional header
/// injector callback.
///
/// The internal module cannot be deep-imported by external consumers:
///
/// ```compile_fail,E0603
/// use rs_launch_blueprint::http_adapter::HttpProjectsPort;
/// ```
///
/// # Examples
///
/// ```
/// use std::time::Duration;
/// use rs_launch_blueprint::{HttpProjectsPort, Token};
///
/// let port = HttpProjectsPort::with_timeout(
///     "https://api.example.com/v1/",
///     Token::new("demo-token"),
///     Duration::from_secs(10),
/// )
/// .with_header_injector(|| vec![("x-tenant".to_owned(), "acme".to_owned())]);
///
/// assert_eq!(port.base_url(), "https://api.example.com/v1");
/// ```
#[derive(Clone)]
pub struct HttpProjectsPort {
    base_url: String,
    token: Token,
    agent: ureq::Agent,
    header_injector: Option<HeaderInjector>,
}

impl fmt::Debug for HttpProjectsPort {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("HttpProjectsPort")
            .field("base_url", &self.base_url)
            .field("token", &self.token)
            .field("has_header_injector", &self.header_injector.is_some())
            .finish_non_exhaustive()
    }
}

impl HttpProjectsPort {
    /// Construct an [`HttpProjectsPort`] targeting `base_url` with [`DEFAULT_HTTP_TIMEOUT`].
    #[must_use]
    pub fn new(base_url: impl Into<String>, token: Token) -> Self {
        Self::with_timeout(base_url, token, DEFAULT_HTTP_TIMEOUT)
    }

    /// Construct an [`HttpProjectsPort`] with an explicit global request timeout.
    #[must_use]
    pub fn with_timeout(base_url: impl Into<String>, token: Token, timeout: Duration) -> Self {
        let base_url = base_url.into().trim_end_matches('/').to_owned();
        let config = ureq::Agent::config_builder()
            .http_status_as_error(false)
            .timeout_global(Some(timeout))
            .build();
        let agent = config.new_agent();
        Self {
            base_url,
            token,
            agent,
            header_injector: None,
        }
    }

    /// Attach an optional callback invoked on every outbound HTTP request to supply additional
    /// headers (for example, W3C Trace Context `traceparent` / `tracestate` or tenant headers).
    #[must_use]
    pub fn with_header_injector<F>(mut self, injector: F) -> Self
    where
        F: Fn() -> Vec<(String, String)> + Send + Sync + 'static,
    {
        self.header_injector = Some(Arc::new(injector));
        self
    }

    /// Return the normalized base URL (without trailing slash).
    #[must_use]
    pub fn base_url(&self) -> &str {
        &self.base_url
    }

    fn bearer_header(&self) -> Zeroizing<String> {
        Zeroizing::new(format!("Bearer {}", self.token.expose_secret()))
    }

    fn outbound_headers(&self) -> Vec<(String, String)> {
        self.header_injector
            .as_ref()
            .map_or_else(Vec::new, |inject| inject())
    }
}

#[derive(Debug, Deserialize)]
struct Envelope<T> {
    data: T,
}

#[derive(Debug, Deserialize)]
#[serde(untagged)]
enum WireId {
    Str(String),
    Uint(u64),
    Int(i64),
}

impl WireId {
    fn into_string(self) -> String {
        match self {
            Self::Str(s) => s,
            Self::Uint(n) => n.to_string(),
            Self::Int(n) => n.to_string(),
        }
    }
}

#[derive(Debug, Deserialize)]
struct WireWorkspaceObject {
    name: String,
}

#[derive(Debug, Deserialize)]
#[serde(untagged)]
enum WireWorkspace {
    Object(WireWorkspaceObject),
    Name(String),
}

impl WireWorkspace {
    fn into_name(self) -> String {
        match self {
            Self::Object(obj) => obj.name,
            Self::Name(name) => name,
        }
    }
}

#[derive(Debug, Deserialize)]
struct WireProject {
    gid: Option<WireId>,
    id: Option<WireId>,
    name: String,
    workspace: Option<WireWorkspace>,
}

impl WireProject {
    fn into_domain(self) -> Result<Project, PortError> {
        let id = self
            .gid
            .or(self.id)
            .map(WireId::into_string)
            .filter(|s| !s.is_empty())
            .ok_or_else(|| PortError::RemoteApi {
                detail: "remote project payload missing 'gid'/'id' field".to_owned(),
                source: None,
            })?;
        Ok(Project {
            id,
            name: self.name,
            workspace: self.workspace.map(WireWorkspace::into_name),
        })
    }
}

#[derive(Debug, Serialize)]
struct CreateProjectPayload<'a> {
    name: &'a str,
    #[serde(skip_serializing_if = "Option::is_none")]
    workspace: Option<&'a str>,
}

fn map_error_status(operation: &str, status: u16) -> PortError {
    match status {
        401 | 403 => PortError::Unauthorized {
            detail: format!("{operation} rejected with HTTP {status}"),
            source: None,
        },
        409 => PortError::Conflict {
            detail: format!("{operation} reported conflict (HTTP 409)"),
            source: None,
        },
        _ => PortError::RemoteApi {
            detail: format!("{operation} returned unexpected HTTP {status}"),
            source: None,
        },
    }
}

fn read_json_body<T: serde::de::DeserializeOwned>(
    operation: &str,
    mut response: ureq::http::Response<ureq::Body>,
) -> Result<T, PortError> {
    let raw = response
        .body_mut()
        .read_to_string()
        .map_err(|err| PortError::Transport {
            source: Box::new(err),
        })?;
    serde_json::from_str::<T>(&raw).map_err(|err| PortError::RemoteApi {
        detail: format!("{operation} returned invalid or drifted JSON payload: {err}"),
        source: Some(Box::new(err)),
    })
}

fn percent_encode(input: &str) -> String {
    let mut encoded = String::with_capacity(input.len());
    for byte in input.bytes() {
        let unreserved = byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'_' | b'.' | b'~');
        if unreserved {
            encoded.push(char::from(byte));
        } else {
            use std::fmt::Write as _;
            let _ = write!(&mut encoded, "%{byte:02X}");
        }
    }
    encoded
}

impl ProjectsPort for HttpProjectsPort {
    fn list(&self, query: &ProjectQuery) -> Result<Vec<Project>, PortError> {
        let mut url = format!("{}/projects", self.base_url);
        let mut sep = '?';
        if let Some(workspace) = &query.workspace {
            url.push(sep);
            url.push_str("workspace=");
            url.push_str(&percent_encode(workspace));
            sep = '&';
        }
        if let Some(limit) = query.limit {
            use std::fmt::Write as _;
            let _ = write!(&mut url, "{sep}limit={limit}");
        }

        let span = tracing::info_span!(
            "http.client.request",
            otel.kind = "client",
            http.request.method = "GET"
        );
        let _enter = span.enter();
        let auth = self.bearer_header();
        let mut req = self
            .agent
            .get(&url)
            .header("Authorization", auth.as_str())
            .header("Accept", "application/json");
        for (name, val) in self.outbound_headers() {
            req = req.header(&name, &val);
        }
        let response = req.call().map_err(|err| PortError::Transport {
            source: Box::new(err),
        })?;
        let status = response.status().as_u16();
        // HTTP 404 on a collection endpoint is an upstream error, never Ok(vec![]).
        if status != 200 {
            return Err(map_error_status("GET /projects", status));
        }

        let envelope: Envelope<Vec<WireProject>> = read_json_body("GET /projects", response)?;
        envelope
            .data
            .into_iter()
            .map(WireProject::into_domain)
            .collect()
    }

    fn get(&self, id: &str) -> Result<Option<Project>, PortError> {
        let url = format!("{}/projects/{}", self.base_url, percent_encode(id));
        let span = tracing::info_span!(
            "http.client.request",
            otel.kind = "client",
            http.request.method = "GET"
        );
        let _enter = span.enter();
        let auth = self.bearer_header();
        let mut req = self
            .agent
            .get(&url)
            .header("Authorization", auth.as_str())
            .header("Accept", "application/json");
        for (name, val) in self.outbound_headers() {
            req = req.header(&name, &val);
        }
        let response = req.call().map_err(|err| PortError::Transport {
            source: Box::new(err),
        })?;
        let status = response.status().as_u16();
        match status {
            200 => {
                // Malformed 200 payload is Err(RemoteApi), never Ok(None).
                let envelope: Envelope<WireProject> =
                    read_json_body("GET /projects/{id}", response)?;
                Ok(Some(envelope.data.into_domain()?))
            }
            404 => Ok(None),
            other => Err(map_error_status("GET /projects/{id}", other)),
        }
    }

    fn create(&self, input: &CreateProjectInput) -> Result<Project, PortError> {
        let url = format!("{}/projects", self.base_url);
        let payload = CreateProjectPayload {
            name: &input.name,
            workspace: input.workspace.as_deref(),
        };

        let span = tracing::info_span!(
            "http.client.request",
            otel.kind = "client",
            http.request.method = "POST"
        );
        let _enter = span.enter();
        let auth = self.bearer_header();
        let mut req = self
            .agent
            .post(&url)
            .header("Authorization", auth.as_str())
            .header("Accept", "application/json");
        for (name, val) in self.outbound_headers() {
            req = req.header(&name, &val);
        }
        let response = req
            .send_json(&payload)
            .map_err(|err| PortError::Transport {
                source: Box::new(err),
            })?;
        let status = response.status().as_u16();
        match status {
            200 | 201 => {
                let envelope: Envelope<WireProject> = read_json_body("POST /projects", response)?;
                envelope.data.into_domain()
            }
            other => Err(map_error_status("POST /projects", other)),
        }
    }

    fn delete(&self, id: &str) -> Result<bool, PortError> {
        let url = format!("{}/projects/{}", self.base_url, percent_encode(id));
        let span = tracing::info_span!(
            "http.client.request",
            otel.kind = "client",
            http.request.method = "DELETE"
        );
        let _enter = span.enter();
        let auth = self.bearer_header();
        let mut req = self
            .agent
            .delete(&url)
            .header("Authorization", auth.as_str())
            .header("Accept", "application/json");
        for (name, val) in self.outbound_headers() {
            req = req.header(&name, &val);
        }
        let response = req.call().map_err(|err| PortError::Transport {
            source: Box::new(err),
        })?;
        let status = response.status().as_u16();
        match status {
            200 | 202 | 204 => Ok(true),
            404 => Ok(false),
            other => Err(map_error_status("DELETE /projects/{id}", other)),
        }
    }
}

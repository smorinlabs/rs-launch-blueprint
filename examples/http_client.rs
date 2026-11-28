//! Blocking HTTP client composition example (`http` feature).
//!
//! Run with:
//! `cargo run --example http_client`
//!
//! Set `RSLBP_API_BASE_URL` and `RSLBP_TOKEN` to issue a live `GET /projects` request;
//! without `RSLBP_API_BASE_URL`, this example demonstrates client wiring offline.

use std::sync::Arc;
use std::time::Duration;

use rs_launch_blueprint::{
    DEFAULT_API_BASE_URL, HttpProjectsPort, ProjectQuery, ProjectsPort, TOKEN_ENV_VAR, Token,
    build_projects_service,
};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let base_url =
        std::env::var("RSLBP_API_BASE_URL").unwrap_or_else(|_| DEFAULT_API_BASE_URL.to_owned());
    let token =
        Token::new(std::env::var(TOKEN_ENV_VAR).unwrap_or_else(|_| "demo-token".to_owned()));

    let port = HttpProjectsPort::with_timeout(base_url, token, Duration::from_secs(10))
        .with_header_injector(|| vec![("x-client".to_owned(), "rslbp-example".to_owned())]);

    println!("Configured HttpProjectsPort for {}", port.base_url());

    let erased: Arc<dyn ProjectsPort> = Arc::new(port);
    let service = build_projects_service(erased);

    if std::env::var_os("RSLBP_API_BASE_URL").is_some() {
        match service.list_projects(&ProjectQuery::new()) {
            Ok(projects) => println!("Fetched {} remote project(s)", projects.len()),
            Err(err) => {
                eprintln!(
                    "Request failed (code={}, retryable={}, auth={}): {err}",
                    err.error_code(),
                    err.is_retryable(),
                    err.is_auth()
                );
                return Err(Box::new(err));
            }
        }
    } else {
        println!("Set RSLBP_API_BASE_URL to issue a live request (service={service:?}).");
    }

    Ok(())
}

//! Consolidated root library integration test binary (Matklad single-binary pattern).

#[cfg(feature = "config")]
mod config_and_secrets_contract;
mod error_contract;
#[cfg(feature = "http")]
mod http_adapter_boundary;
mod library_api_contract;
mod ports_contract;
mod properties;

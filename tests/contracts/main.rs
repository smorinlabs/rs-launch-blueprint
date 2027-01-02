//! Consolidated repository-contract integration test binary (Matklad single-binary pattern).
//!
//! Template-only `tests/bootstrap_acceptance.rs` and `tests/parity_audit.rs` stay standalone
//! so Template Press removes them cleanly in stamped child repositories.

mod community_contract;
mod docs_contract;
mod justfile_contract;
mod press_source;
// press:template-only start
mod press_verify;
// press:template-only end
mod release_contract;
mod repo_hygiene;
mod workflows_contract;
mod workspace_edges;

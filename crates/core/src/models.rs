//! Shared domain models.
//!
//! Serialized directly by both the CLI and the optional web service (when the `serde` feature is
//! enabled) so neither front end maintains a duplicate mirror struct.

use std::num::NonZeroU32;

#[cfg(feature = "serde")]
use serde::{Deserialize, Serialize};

/// Default maximum number of projects returned when [`ProjectQuery::limit`] is `None`.
pub const DEFAULT_PROJECT_LIMIT: u32 = 200;

/// A single project returned by a [`crate::ProjectsPort`] implementation.
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
#[cfg_attr(feature = "serde", derive(Serialize, Deserialize))]
pub struct Project {
    /// Unique identifier assigned by the backing store.
    pub id: String,
    /// Human-readable project name.
    pub name: String,
    /// Optional workspace name owning this project.
    pub workspace: Option<String>,
}

/// Filter and pagination parameters for listing projects.
///
/// # Examples
///
/// ```
/// use std::num::NonZeroU32;
/// use rs_launch_blueprint_core::ProjectQuery;
///
/// let limit = NonZeroU32::new(25).expect("non-zero");
/// let query = ProjectQuery::new().with_workspace("eng").with_limit(limit);
/// assert_eq!(query.workspace.as_deref(), Some("eng"));
/// assert_eq!(query.limit_or_default(), 25);
/// ```
#[derive(Debug, Clone, PartialEq, Eq, Hash, Default)]
#[cfg_attr(feature = "serde", derive(Serialize, Deserialize))]
pub struct ProjectQuery {
    /// Optional workspace name filter.
    pub workspace: Option<String>,
    /// Optional positive result cap; falls back to [`DEFAULT_PROJECT_LIMIT`] when `None`.
    pub limit: Option<NonZeroU32>,
}

impl ProjectQuery {
    /// Construct an unfiltered query using [`DEFAULT_PROJECT_LIMIT`].
    #[must_use]
    pub const fn new() -> Self {
        Self {
            workspace: None,
            limit: None,
        }
    }

    /// Filter returned projects to a specific workspace.
    #[must_use]
    pub fn with_workspace(mut self, workspace: impl Into<String>) -> Self {
        self.workspace = Some(workspace.into());
        self
    }

    /// Cap the maximum number of returned projects.
    #[must_use]
    pub const fn with_limit(mut self, limit: NonZeroU32) -> Self {
        self.limit = Some(limit);
        self
    }

    /// Return the configured limit or [`DEFAULT_PROJECT_LIMIT`].
    #[must_use]
    pub const fn limit_or_default(&self) -> u32 {
        match self.limit {
            Some(n) => n.get(),
            None => DEFAULT_PROJECT_LIMIT,
        }
    }
}

/// Input payload for creating a new project.
///
/// # Examples
///
/// ```
/// use rs_launch_blueprint_core::CreateProjectInput;
///
/// let input = CreateProjectInput::new("Roadmap").with_workspace("eng");
/// assert_eq!(input.name, "Roadmap");
/// assert_eq!(input.workspace.as_deref(), Some("eng"));
/// ```
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
#[cfg_attr(feature = "serde", derive(Serialize, Deserialize))]
pub struct CreateProjectInput {
    /// Non-empty human-readable project name.
    pub name: String,
    /// Optional workspace name.
    pub workspace: Option<String>,
}

impl CreateProjectInput {
    /// Construct a new project creation input with no workspace assigned.
    #[must_use]
    pub fn new(name: impl Into<String>) -> Self {
        Self {
            name: name.into(),
            workspace: None,
        }
    }

    /// Assign an owning workspace name to the new project.
    #[must_use]
    pub fn with_workspace(mut self, workspace: impl Into<String>) -> Self {
        self.workspace = Some(workspace.into());
        self
    }
}

//! Application use-case layer over [`ProjectsPort`].
//!
//! This module is the sole translation site converting port absence (`Ok(None)` / `Ok(false)`)
//! into [`DomainError::NotFound`] (`RSLB301`).

use std::fmt;
use std::sync::Arc;

use crate::error::DomainError;
use crate::models::{CreateProjectInput, Project, ProjectQuery};
use crate::ports::ProjectsPort;

/// Transport-neutral application service orchestrating a [`ProjectsPort`].
///
/// Generic for zero-overhead library callers; erased at composition roots via
/// [`ErasedProjectsService`].
///
/// # Examples
///
/// ```
/// use rs_launch_blueprint_core::{
///     CreateProjectInput, InMemoryProjectsPort, ProjectQuery, ProjectsService,
/// };
///
/// # fn main() -> Result<(), rs_launch_blueprint_core::DomainError> {
/// let service = ProjectsService::new(InMemoryProjectsPort::new());
/// let created = service.create_project(&CreateProjectInput::new("Demo"))?;
/// assert_eq!(service.get_project(&created.id)?, created);
/// assert_eq!(service.list_projects(&ProjectQuery::default())?.len(), 1);
/// # Ok(())
/// # }
/// ```
pub struct ProjectsService<P> {
    port: P,
}

impl<P> fmt::Debug for ProjectsService<P> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("ProjectsService")
            .field("port", &std::any::type_name::<P>())
            .finish()
    }
}

impl<P: Clone> Clone for ProjectsService<P> {
    fn clone(&self) -> Self {
        Self {
            port: self.port.clone(),
        }
    }
}

impl<P> From<P> for ProjectsService<P> {
    fn from(port: P) -> Self {
        Self::new(port)
    }
}

/// Erased service instantiation shared by dynamic composition roots.
pub type ErasedProjectsService = ProjectsService<Arc<dyn ProjectsPort>>;

impl<P> ProjectsService<P> {
    /// Construct a new [`ProjectsService`] backed by `port`.
    #[must_use]
    pub const fn new(port: P) -> Self {
        Self { port }
    }

    /// Borrow the underlying port implementation.
    #[must_use]
    pub const fn port(&self) -> &P {
        &self.port
    }

    /// Unwrap and return the underlying port implementation.
    #[must_use]
    pub fn into_inner(self) -> P {
        self.port
    }
}

impl<P: ProjectsPort> ProjectsService<P> {
    /// List projects matching `query`. An empty result is `Ok(vec![])`, never `NotFound`.
    ///
    /// # Errors
    ///
    /// Returns [`DomainError::Port`] if the underlying [`ProjectsPort`] fails.
    pub fn list_projects(&self, query: &ProjectQuery) -> Result<Vec<Project>, DomainError> {
        tracing::debug!(
            workspace = query.workspace.as_deref().unwrap_or("*"),
            limit = query.limit_or_default(),
            "listing projects"
        );
        Ok(self.port.list(query)?)
    }

    /// Fetch a project by identity, translating `Ok(None)` into [`DomainError::NotFound`].
    ///
    /// Forgetting the absence translation is a compile error:
    ///
    /// ```compile_fail,E0308
    /// use rs_launch_blueprint_core::{DomainError, Project, ProjectsPort};
    ///
    /// fn broken(port: &dyn ProjectsPort, id: &str) -> Result<Project, DomainError> {
    ///     Ok(port.get(id)?)
    /// }
    /// ```
    ///
    /// # Errors
    ///
    /// Returns [`DomainError::NotFound`] when no project with `id` exists, or
    /// [`DomainError::Port`] if the underlying [`ProjectsPort`] fails.
    pub fn get_project(&self, id: &str) -> Result<Project, DomainError> {
        tracing::debug!(project_id = id, "fetching project");
        self.port.get(id)?.ok_or_else(|| DomainError::NotFound {
            kind: "project",
            id: id.to_owned(),
        })
    }

    /// Fetch a project by identity, preserving `Ok(None)` for callers that treat absence as normal.
    ///
    /// # Errors
    ///
    /// Returns [`DomainError::Port`] if the underlying [`ProjectsPort`] fails.
    pub fn find_project(&self, id: &str) -> Result<Option<Project>, DomainError> {
        tracing::debug!(project_id = id, "looking up optional project");
        Ok(self.port.get(id)?)
    }

    /// Validate input and create a new project.
    ///
    /// # Errors
    ///
    /// Returns [`DomainError::Usage`] if `input.name` is blank after trimming, or
    /// [`DomainError::Port`] if the underlying [`ProjectsPort`] fails.
    pub fn create_project(&self, input: &CreateProjectInput) -> Result<Project, DomainError> {
        let trimmed = input.name.trim();
        if trimmed.is_empty() {
            return Err(DomainError::Usage {
                message: "project name must not be empty".to_owned(),
                hint: Some("provide a non-empty project name".to_owned()),
            });
        }
        let normalized = CreateProjectInput {
            name: trimmed.to_owned(),
            workspace: input
                .workspace
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_owned),
        };
        tracing::debug!(
            name = normalized.name.as_str(),
            workspace = normalized.workspace.as_deref().unwrap_or("-"),
            "creating project"
        );
        Ok(self.port.create(&normalized)?)
    }

    /// Delete a project by identity, translating absence into [`DomainError::NotFound`].
    ///
    /// # Errors
    ///
    /// Returns [`DomainError::NotFound`] if no project with `id` exists, or
    /// [`DomainError::Port`] if the underlying [`ProjectsPort`] fails.
    pub fn delete_project(&self, id: &str) -> Result<(), DomainError> {
        tracing::debug!(project_id = id, "deleting project");
        if self.port.delete(id)? {
            Ok(())
        } else {
            Err(DomainError::NotFound {
                kind: "project",
                id: id.to_owned(),
            })
        }
    }

    /// Delete a project if it exists, returning `Ok(false)` when already absent.
    ///
    /// # Errors
    ///
    /// Returns [`DomainError::Port`] if the underlying [`ProjectsPort`] fails.
    pub fn delete_project_if_exists(&self, id: &str) -> Result<bool, DomainError> {
        tracing::debug!(project_id = id, "deleting project if exists");
        Ok(self.port.delete(id)?)
    }
}

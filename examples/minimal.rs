//! Minimal offline example using only the `--no-default-features` library surface.
//!
//! Run with:
//! `cargo run --no-default-features --example minimal`

use std::num::NonZeroU32;

use rs_launch_blueprint::{
    CreateProjectInput, DomainError, ProjectQuery, in_memory_service, workspace_info,
};

fn main() -> Result<(), DomainError> {
    let info = workspace_info();
    println!("Running {info}");

    let service = in_memory_service([]);
    let created =
        service.create_project(&CreateProjectInput::new("Roadmap").with_workspace("eng"))?;
    println!("Created project: {} ({})", created.name, created.id);

    let limit = NonZeroU32::new(10).unwrap_or(NonZeroU32::MIN);
    let projects =
        service.list_projects(&ProjectQuery::new().with_workspace("eng").with_limit(limit))?;
    println!("Listed {} project(s) in workspace 'eng'", projects.len());

    let fetched = service.get_project(&created.id)?;
    println!("Fetched project by id: {}", fetched.name);

    service.delete_project(&created.id)?;
    if let Err(err) = service.get_project(&created.id)
        && err.is_not_found()
    {
        println!("Confirmed deleted ({}): {err}", err.error_code());
    }

    Ok(())
}

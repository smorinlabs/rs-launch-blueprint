# Post-Initialization Notes

After stamping a new repository from this blueprint with Template Press:

1. Inspect `press/press-receipt.toml` to confirm
   `verified = true` and verify the target identity fields.
2. Work through [`PROJECT_SETUP.md`](PROJECT_SETUP.md) to configure GitHub
   Actions secrets, environments, branch protection rulesets, crates.io
   publishing, GHCR visibility, GitHub Pages, and Code Scanning setup.
3. Run `just setup && just check` locally and verify `ci-ok` and `press-verify`
   are green on the initialization pull request.
4. If you use Flox: after the first push, replace the commit in the `ryl.flake`
   line of `.flox/env/manifest.toml` with one from this repository, run
   `flox activate` once, and commit both files in `.flox/env/`. Until then,
   `flox activate` cannot find the recipe for `ryl`.
   In a private repository, write the address as
   `git+https://github.com/<owner>/<repo>?dir=nix/ryl&rev=<commit>`, which uses
   your Git login.

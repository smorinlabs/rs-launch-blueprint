# Provenance of the revision-5 snapshots

The documentation files were each fetched once on 2026-12-30 (UTC) and are
stored unedited. The two `runs-*.json` files are trimmed extracts of GitHub
REST API responses and say so in their own `source` and `note` fields.
`../SHA256SUMS` guards every file here.

## GitHub documentation source

Repository `github/docs`, commit `4810584fb4e8cbac9a162cda0bdcad0b35de0dea`
(the `main` head on 2026-12-30 UTC, committed 2026-12-23T20:31:10Z, read from
`GET https://api.github.com/repos/github/docs/commits/main`). Each file was
fetched from
`https://raw.githubusercontent.com/github/docs/4810584fb4e8cbac9a162cda0bdcad0b35de0dea/<path>`.
The file name is `github-docs__` followed by `<path>` with `/` written as `_`.
These are the Markdown sources of the pages on `docs.github.com`; the rendered
pages were not fetched.

| File | `<path>` | Rendered page |
|---|---|---|
| `github-docs__data_reusables_actions_actions-vars-context-example-usage.md` | `data/reusables/actions/actions-vars-context-example-usage.md` | included in the two pages below that describe the `vars` context |
| `github-docs__content_actions_reference_workflows-and-actions_contexts.md` | `content/actions/reference/workflows-and-actions/contexts.md` | `https://docs.github.com/en/actions/reference/workflows-and-actions/contexts` |
| `github-docs__content_actions_how-tos_write-workflows_choose-what-workflows-do_use-variables.md` | `content/actions/how-tos/write-workflows/choose-what-workflows-do/use-variables.md` | `https://docs.github.com/en/actions/how-tos/write-workflows/choose-what-workflows-do/use-variables` |
| `github-docs__content_actions_reference_workflows-and-actions_variables.md` | `content/actions/reference/workflows-and-actions/variables.md` | `https://docs.github.com/en/actions/reference/workflows-and-actions/variables` |
| `github-docs__content_actions_concepts_workflows-and-actions_variables.md` | `content/actions/concepts/workflows-and-actions/variables.md` | `https://docs.github.com/en/actions/concepts/workflows-and-actions/variables` |
| `github-docs__content_actions_reference_workflows-and-actions_expressions.md` | `content/actions/reference/workflows-and-actions/expressions.md` | `https://docs.github.com/en/actions/reference/workflows-and-actions/expressions` |
| `github-docs__content_actions_reference_security_secure-use.md` | `content/actions/reference/security/secure-use.md` | `https://docs.github.com/en/actions/reference/security/secure-use` |
| `github-docs__data_reusables_actions_self-hosted-runner-security.md` | `data/reusables/actions/self-hosted-runner-security.md` | reusable paragraph |
| `github-docs__data_reusables_actions_workflow-run-approve-public-fork.md` | `data/reusables/actions/workflow-run-approve-public-fork.md` | reusable paragraph |
| `github-docs__data_reusables_actions_forked-secrets.md` | `data/reusables/actions/forked-secrets.md` | reusable sentence |
| `github-docs__data_reusables_developer-site_pull_request_forked_repos_link.md` | `data/reusables/developer-site/pull_request_forked_repos_link.md` | reusable section, included under the pull-request events of `events-that-trigger-workflows` |

## GitHub REST API extracts

Both files describe the public repository `smorinlabs/rs-launch-blueprint` and
were built from unauthenticated requests on 2026-12-30 (UTC). Each holds the
repository's visibility, the state of pull request 73 at the time of the
request, and every job of every workflow run the API listed for one commit:
the workflow file, the job name, the event, the conclusion, the runner labels
the job was given, and its runner group. No account name and no runner name is
kept.

| File | Commit | Requests made |
|---|---|---|
| `runs-pr73-03e0bdbe.json` | `03e0bdbe8a0ddbe1b4073c95408d8f61fa8ad245`, the head of pull request 73 | between 07:05Z and 07:14Z, while the pull request was open |
| `runs-main-adfeef6a.json` | `adfeef6a690934070b701285a270f5f18bc0b0a7`, the merge of pull request 73 into `main` | between 07:23Z and 07:32Z, after the merge at 07:22:32Z |

The requests, with `<sha>` and `<run_id>` filled in from the table and from the
first response:

- `GET https://api.github.com/repos/smorinlabs/rs-launch-blueprint`
- `GET https://api.github.com/repos/smorinlabs/rs-launch-blueprint/pulls/73`
- `GET https://api.github.com/repos/smorinlabs/rs-launch-blueprint/actions/runs?head_sha=<sha>&per_page=50`
- `GET https://api.github.com/repos/smorinlabs/rs-launch-blueprint/actions/runs/<run_id>/jobs?per_page=100`

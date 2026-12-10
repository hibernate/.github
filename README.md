# .github

GitHub-related files for the Hibernate organization.

## Publishing Hibernate projects

See the [publishing guide](PUBLISHING.md) for release, snapshot, and website publishing.

<a name="ci-runner-selection"></a>

## CI runners

[Runner policy and contention analysis guide](CI_RUNNERS.md)

## Shared workflows and actions

### Reusable workflows

| Workflow | Purpose |
| --- | --- |
| [actionlint](.github/workflows/actionlint.yml) | Lints GitHub Actions workflows when a pull request changes them. |
| [ci-reporting](.github/workflows/ci-reporting.yml) | Processes completed CI runs, publishes configured build scans and Sonar analysis, and deploys documentation previews. |
| [pr-cleanup](.github/workflows/pr-cleanup.yml) | Removes a closed pull request’s documentation preview and updates its preview comment. |
| [publish-project](.github/workflows/publish-project.yml) | See [PUBLISHING.md](PUBLISHING.md). |
| [reproducible-build-check](.github/workflows/reproducible-build-check.yml) | Builds the same revision twice and compares the artifacts for reproducibility. |

### Shared actions

| Action | Purpose |
| --- | --- |
| [build-docs-preview](actions/build-docs-preview/action.yml) | Detects documentation changes and uploads the built preview for CI reporting to deploy. |
| [check-publishing-permissions](actions/check-publishing-permissions/action.yml) | Checks who requested or retried a publishing run against the target project’s permissions. |
| [load-ci-credentials](actions/load-ci-credentials/README.md) | Retrieves Develocity, Sonar, or Surge credentials for CI jobs and skips credential retrieval on pull request builds. |
| [resolve-ci-config](actions/resolve-ci-config/action.yml) | Resolves a repository’s CI and publishing settings with its branch-specific overrides. |
| [resolve-publishing-config](actions/resolve-publishing-config/action.yml) | Resolves publishing settings for Hibernate projects from the configuration on `main`. |

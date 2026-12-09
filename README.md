# .github

GitHub-related files for the Hibernate organization.

## Publishing Hibernate projects

See the [publishing guide](PUBLISHING.md) for release, snapshot, and website publishing.

## CI runner selection

Use repository custom properties to share CI runner assignments across Hibernate projects.
GitHub can read the base repository’s custom properties when scheduling a cross-fork pull
request, including jobs in reusable workflows.

In the [organization’s custom properties settings](https://github.com/organizations/hibernate/settings/custom-properties),
define a string property for the workload and set its organization default to a runner label.
For example, projects testing against Spanner can share `RUNNER_DB_SPANNER` with the default
`runs-on/fleet=linux-standard/env=commonhaus`. Repositories inherit that value automatically.

In a test matrix, give each entry a `runner-property` field naming the property for its
workload. This job uses the configured runner and falls back to `ubuntu-latest` when the
property is unset.

```yaml
runs-on: ${{ github.event.repository.custom_properties[matrix.runner-property] || 'ubuntu-latest' }}
```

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

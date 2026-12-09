# .github

GitHub-related files for the Hibernate organization.

## Publishing Hibernate projects

See the [publishing guide](PUBLISHING.md) for release, snapshot, and website publishing.

## CI runner selection

Hibernate ORM uses repository custom properties to select runners for regular CI. In a
cross-fork pull request, a repository Actions variable resolved to an empty string during
runner selection. The base repository's custom property was available even inside a
reusable workflow. [Variable probe](https://github.com/yrodiere-agent/hibernate-orm/actions/runs/48325966496)
and [custom property probe](https://github.com/hibernate/hibernate-orm/actions/runs/48329561883).

In the [Hibernate organization’s custom properties settings](https://github.com/organizations/hibernate/settings/custom-properties),
create or edit a string property and set its **organization default** to the runner label,
for example `ubuntu-latest` or `runs-on/fleet=linux-standard/env=commonhaus`. Repositories
inherit the default, so the current setup requires no per-repository values.

ORM uses `RUNNER_INITIAL` for compilation, `RUNNER_CHECKS` for checks and documentation,
`RUNNER_JDK` for JDK builds, `RUNNER_TCK` for the TCKs, and `RUNNER_DB_*` for database
tests. For example, the Spanner matrix entry sets `runner-property` to `RUNNER_DB_SPANNER`.
Read the property directly in the job’s `runs-on` expression so GitHub can select the runner
before any steps start:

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

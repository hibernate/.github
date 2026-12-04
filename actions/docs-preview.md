# Documentation Preview for Pull Requests

Deploy documentation previews automatically when PRs change documentation,
so reviewers can see rendered HTML without building locally.

## How it works

Three reusable pieces, all managed from this repository:

1. **`build-docs-preview` action** — runs in your existing CI workflow. Detects doc
   changes, checks author permissions, and uploads built docs as an artifact.
2. **`ci-reporting.yml` reusable workflow** — triggered by `workflow_run` after CI
   completes. Downloads the artifact and deploys to Surge. Posts a PR comment with
   the preview link.
3. **`pr-cleanup.yml` workflow** — runs every four hours in `hibernate/.github`.
   It lists active Surge domains, checks the corresponding PRs in configured
   repositories, and removes previews for closed PRs even if previews have since been disabled.
   When comment credentials are configured, it replaces the bot's preview links
   with a removal notice after successful teardown.

Feature flags and per-repo settings live in `actions/resolve-ci-config/config.yml`
in this repository. Adding or removing features requires no changes in project repos.

## Prerequisites

- A `SURGE_PREVIEW_TOKEN` org-level secret with a valid [Surge](https://surge.sh) token.
  Give `hibernate/.github` access to the secret so the scheduled workflow can list
  and remove previews. Project repositories need access to publish previews.
- To authenticate PR lookups and enable comment updates, install a Hibernate-owned GitHub App on
  the Hibernate repositories listed in `actions/resolve-ci-config/config.yml`.
  Grant the app the **Pull requests**
  repository permission at **Read and write**. In the Actions settings for
  `hibernate/.github`, save the app ID as the variable `PR_CLEANUP_APP_ID`
  and its PEM private key as the secret `PR_CLEANUP_APP_PRIVATE_KEY`.
  At the start of each sweep, the workflow mints a short-lived token for the
  configured repositories and uses it for both PR lookups and comment
  updates. If either setting is absent, cleanup uses anonymous public PR
  lookups and skips comment updates.

## Integrating a new repository

### Step 1: Add to the configuration

In this repository, add your repo to `actions/resolve-ci-config/config.yml`:

```yaml
hibernate/hibernate-example:
  default:
    docs-preview: true
  settings:
    build-system: gradle
    java-version: '25'
```

### Step 2: Add the build step to existing CI

Add a step **after** your documentation build in the CI workflow. The action
detects whether documentation changed and uploads an artifact if so. It does
**not** build the docs itself — they must already be built by a prior step.

```yaml
- name: Upload docs preview
  uses: hibernate/.github/actions/build-docs-preview@main
  with:
    dist-path: 'documentation/target/dist'
    src-paths: |
      documentation/src
```

**Matrix builds**: If your CI uses a build matrix, gate the step with an `if`
condition so only one entry uploads.

### Step 3: Create the reporting workflow

Create `.github/workflows/ci-report.yml` (or add the job to your existing one):

```yaml
# SPDX-License-Identifier: Apache-2.0
# Copyright Red Hat Inc. and Hibernate Authors

name: CI reporting

on:
  workflow_run:
    workflows: ["GH Actions CI"]  # must match your CI workflow's name: field
    types: [completed]

permissions: { }

jobs:
  report:
    uses: hibernate/.github/.github/workflows/ci-reporting.yml@main
    permissions:
      actions: read
      checks: write
      contents: read
      pull-requests: write  # only needed for docs preview comments
    secrets: inherit
```

> **Permissions note:** `checks: write` is required for the CI Reporting Summary
> check run. `pull-requests: write` is only needed if docs preview is enabled
> (it posts PR comments). `contents: read` is only needed if build scans are
> enabled. Repos that only use Sonar can use just `actions: read` and
> `checks: write`.

The cleanup schedule uses the shared config to identify participating repositories.

## Security model

- The `build-docs-preview` action runs in the `pull_request` context (CI), which
  has read-only access. For org members it detects doc changes automatically; for
  external contributors an org member must add a `docs-preview` label.
- The `ci-reporting` workflow runs from the default branch via `workflow_run`.
  The cleanup schedule runs from the default branch of `hibernate/.github`.
  It reads public PR state through the GitHub REST API
  and uses the Surge token to remove previews.
- External contributor workflows require manual approval before running, which
  provides the trust gate — no preview is deployed without an org member's action.
- Secrets are passed via `secrets: inherit` and only accessed by the specific jobs
  that need them.

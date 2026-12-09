# CI credentials

Configure the GitHub Actions secret `CREDENTIALS_CI_SERVICE_ACCOUNT_TOKEN` with a
read-only 1Password service account token for the CI vault. Each invocation
requests one credential.

| Input | CI vault item | Fields | Output |
| --- | --- | --- | --- |
| `develocity` | `DEVELOCITY_ACCESS_KEY` | `hostname`, `credential` | `develocity-access-key` |
| `develocity-pr` | `DEVELOCITY_PR_ACCESS_KEY` | `hostname`, `credential` | `develocity-access-key` |
| `sonar` | `SONAR_TOKEN` | `credential` | `sonar-token` |
| `surge-preview` | `SURGE_PREVIEW_TOKEN` | `credential` | `surge-preview-token` |

The Develocity output uses the `hostname=credential` format. The action skips
the lookup for all `pull_request` events, including same-repository PRs.

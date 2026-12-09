# CI credentials

Configure the GitHub Actions secret `CREDENTIALS_CI_SERVICE_ACCOUNT_TOKEN` with a
read-only 1Password service account token for the CI vault. Pass one or more whitespace-separated names, for example
`credential: sonar surge-preview`. Each requested credential has its own output.

| Input | CI vault item | Fields | Output |
| --- | --- | --- | --- |
| `develocity` | `DEVELOCITY_ACCESS_KEY` | `hostname`, `credential` | `develocity-access-key` |
| `develocity-pr` | `DEVELOCITY_PR_ACCESS_KEY` | `hostname`, `credential` | `develocity-pr-access-key` |
| `sonar` | `SONAR_TOKEN` | `credential` | `sonar-token` |
| `surge-preview` | `SURGE_PREVIEW_TOKEN` | `credential` | `surge-preview-token` |

When only the PR key is requested, it is also available through the original
`develocity-access-key` output. Each Develocity key uses the `hostname=credential` format. The action skips
the lookup for all `pull_request` events, including same-repository PRs.

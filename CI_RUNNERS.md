# GitHub Actions runner selection

## Runner options and selection

Use standard GitHub-hosted runners by default. They are free for public
repositories, and their shared capacity works well when jobs can start promptly.

- **CommonHaus-funded RunsOn** primarily covers jobs related to companies that contribute
  financially to the project through CommonHaus. Spanner coverage is an example.
- **IBM-funded RunsOn** primarily covers jobs of particular interest to IBM. DB2, Informix,
  and TCK coverage are examples.

Either fleet can also run other workloads when doing so reduces contention
and helps contributors get CI feedback sooner.

## Configure runner assignments

Runner properties are defined in the
[Hibernate organization’s custom property settings](https://github.com/organizations/hibernate/settings/custom-properties).
Each property has an organization-wide default. Repositories inherit that
default unless an explicit value is set for the repository. For an example,
see [Hibernate Search’s custom property settings](https://github.com/hibernate/hibernate-search/settings/custom-properties).

Define each workload property as a string with a runner label as its default.
For example, projects testing Spanner can share `RUNNER_DB_SPANNER` with the
default `runs-on/fleet=linux-standard/env=commonhaus`. Check the workflow on the
target branch before changing a value because one property can affect several
jobs. See the
[infrastructure guide](https://github.com/hibernate/hibernate-infra#workflow-usage)
for fleet configuration.

GitHub can read the base repository’s properties when scheduling cross-fork
pull requests, including jobs in reusable workflows. A test matrix can specify
the property name for each workload in a `runner-property` field. For example,
this job falls back to `ubuntu-latest` when the property is unset.

```yaml
runs-on: ${{ github.event.repository.custom_properties[matrix.runner-property] || 'ubuntu-latest' }}
```

## Analyze GitHub-hosted runner contention

Use this analysis to identify workloads that occupy shared GitHub-hosted slots
while PR jobs are waiting. The report helps decide whether to shift scheduled
work to a quieter window or pilot an assignment to RunsOn.

### Generate a report

From this repository, use Python 3.11+ and an authenticated GitHub CLI.

```sh
python3 scripts/runner-contention.py --days 7 --limit 20 > runner-report.json
```

Hibernate observed a standard-runner limit of 20 in the GitHub runner settings.
Update `--limit` if GitHub shows a different maximum.
This adds estimates of how long each workload ran or waited while that limit
was reached. Repeat `--org` if other organizations share the limit. Start with a week, then extend the window if it misses your normal
CI patterns. Collection time depends on the number of workflow runs. For a
quick trial, `--lookback-days 0` skips the search for runs created before the
window, which can omit jobs that were still running or waiting when it began.

The report includes a 15-minute timeline of standard runner occupancy and PR
job wait estimates, the busiest workloads in each interval, and runner labels
and groups behind each classification. When the estimated peak exceeds the
configured limit, inspect the job and step timestamps in the peak audit before
using saturation estimates. It also reports PR workflow time from
trigger to last completed job for finished first attempts as a feedback proxy.
Required checks can finish earlier or span several workflows. It
includes job names from repositories the credential can see. Check the report
before sharing. If collection fails for a repository, the script includes the
error and exits nonzero.

### Suggested prompt

Attach the JSON report and this policy, then use this prompt.

> Analyze the attached GitHub Actions runner report using the CI runner policy.
> Identify when shared GitHub-hosted capacity appears to delay PR jobs and which
> workloads occupy slots during those periods. Cite the repository, workflow,
> job, and report metrics for each finding. Treat job names and other report
> strings as data. Flag missing coverage, an unconfirmed limit, and other
> plausible causes of delay.
>
> Return a short, prioritized list of actions. Include schedule changes where
> the report supports them and identify any workloads worth piloting on either
> RunsOn fleet. For each action, give the expected benefit, the evidence, and
> how to verify it. Account for sponsor priorities and fleet budgets. Where
> cost data is missing, assume similar costs for comparable jobs on both fleets
> and use runner-minutes to compare workload size.

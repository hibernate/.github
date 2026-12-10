# Publishing

A release dry run exercises the configured Jira and website updates. It prepares the Jira update without sending the webhook and commits website metadata in a temporary clone without pushing it.

## Manual publishing

In the project’s **Actions → Publish release or snapshot** workflow, select **Run workflow**
and select the target in GitHub’s **Branch** dropdown. Choose **Release** or **Snapshot**. Select **Dry run** for a rehearsal.
The handler currently accepts dry runs only for releases. You need Maintain or Admin on the project. Leave **Version** blank to infer a stable patch release when the project builds
`x.y.1-SNAPSHOT` or higher on `main` or the matching `x.y` branch. Enter the release version explicitly in other cases.

The project run waits up to five minutes for the publishing handler to acknowledge the request.
Its summary links to the handler, where you can follow publishing to completion. If the handler reports
a failure during that wait, the project run also fails. If the wait expires, the project run fails
with “Publishing handoff unconfirmed”. The handler can still start later, so check the linked deployment before retrying.

See the [examples](#examples) for concrete branch and version choices.

## Onboard a project

Publishing uses the organization’s [GitHub Apps and secrets](#github-apps-and-secrets).
For each project, make these changes manually:

1. **Add publishing configuration.** In the [shared config](project-config.yml),
   set the build system, JDK, release-scripts project, and publishing destinations.
   Override the project JDK on branches that need another version.
2. **Add the project to the [Hibernate Publisher installation](https://github.com/organizations/hibernate/settings/apps/hibernate-publisher/installations).**
   Confirm the installation has approved **Actions: write**, **Contents: write**,
   and **Issues: write**. Hibernate Publishing Requester is installed on `hibernate/.github` alone.
3. **Grant push bypass where required.** Add Hibernate Publisher to the bypass list
   for rulesets that would block the release branch or tag push. As an admin,
   you can use the [branch ruleset helper](#hibernate-publisher-branch-access)
   to add the bypass to all relevant repository-level branch rulesets across
   the Hibernate publishing repositories at once.
4. **Install the launcher.** Copy the [template](.github/templates/publish.yml)
   to `.github/workflows/publish.yml` on the default branch and each branch
   that will publish, including [feature branches](#release-from-wip90). Keep the template’s `contents: read` permission so the shared build can check out the selected commit. Update applicable [Actions policies](#github-apps-and-secrets).
5. **Verify the handoff.** As a maintainer, choose **Release** with **Dry run** checked from the project
   and follow the deployment status to the publishing run in `hibernate/.github`. Once the handoff works,
   switch off the old publishing jobs and enable the desired publishing schedules.
   Set `release.scheduled: true` under each opted-in branch in the shared config.

## How publishing runs

Two requirements shape the handoff between the project repository and
`hibernate/.github`:

- **Security.** Keep publishing credentials out of project workflows and isolate
  them from build jobs where possible. See [Publishing trust decisions](#publishing-trust-decisions).
- **Centralization.** Keep the release process in `hibernate/.github` so it can
  change in one place. Each project branch only needs a small launcher that
  submits the request.

The project's `publish.yml` calls the shared `publish-project.yml`. Its preparation and request jobs both run in the project repository.

```mermaid
---
config:
  flowchart:
    curve: bumpX
---
block-beta
    columns 5
    block:Triggers
        columns 1
        Human("Manual workflow run by maintainer")
        Push("Website branch push")
        Schedule("Scheduled dispatch<br/><code>publish-schedule-dispatch.yml</code>")
    end
    space
    block:Project:3
        columns 3
        ProjectTitle["Project repository<br/><code>publish.yml</code>"]:3
        Prepare["<code>prepare-release</code> / <code>prepare-snapshot</code> / <code>prepare-website</code><br/>Build and validate with read-only access"] space Request["<code>request-publishing</code><br/>Assemble the publishing request"]
        space:3
        space:3
        Files[("Prepared artifacts")] space Proof[("Request artifact")]
    end

    space:5

    block:Shared:5
        columns 9
        SharedTitle["hibernate/.github<br/><code>publish-request-handler.yml</code>"]:2 space:2 Record[("Deployment record")] space:4
        space:9
        Report["<code>report</code><br/>Determine the final status"] space:4 Call["<code>release</code> / <code>snapshot</code> / <code>website</code><br/>Run the selected publishing workflow"]:2 space Verify["<code>verify-request</code><br/>Verify the request and artifact IDs<br/>Authorize the requester"]
    end

    Human -- "1. Run manually" --> Prepare
    Push -- "1. Dispatch" --> Prepare
    Schedule -- "1. Dispatch using Hibernate Publisher GitHub App" --> Prepare
    Prepare -- "2. Upload files" --> Files
    Prepare -- "3. Pass artifact IDs" --> Request
    Request -- "4. Create / 6. Queue<br/>using Hibernate Publishing Requester GitHub App" --> Record
    Request -- "5. Upload request and IDs" --> Proof
    Record -- "7. Trigger handler" --> Verify
    Proof -- "8. Download request<br/>using Hibernate Publisher GitHub App" --> Verify
    Verify -- "9. Pass verified inputs" --> Call
    Files -- "10. Download files by ID<br/>using Hibernate Publisher GitHub App" --> Call
    Call -- "11. Return result" --> Report
    Report -- "12. Update status" --> Record

    style Triggers fill:transparent,stroke:transparent
    classDef title fill:transparent,stroke:transparent
    class ProjectTitle,SharedTitle title
```

Deployment histories are grouped by project and operation, for example `hibernate-orm - release`, `hibernate-orm - snapshot`, and `hibernate.org - website`. Release dry runs appear in the release history. The publishing run summary links back to the requesting project run.

Preparation runs with read-only repository access in the project workflow. The shared publisher downloads the prepared files by ID from that specific project run. The requester App key is used only in a fresh job after preparation. Maven projects need access to the shared `RELEASE_MAVEN_SETTINGS` variable for preparation.

The launcher uploads the request artifact before marking the deployment queued.
Intake verifies the source repository and deployment ID, then takes the branch
and commit from GitHub’s run metadata. Manual requests require Maintain or
Admin on the project. Intake recognizes scheduled requests by Hibernate
Publisher’s bot user ID, which it looks up at runtime. Credentialed jobs recheck authorization, including the retry
actor on reruns. The deployment status links to the publishing run in `hibernate/.github` and its result.

### Release job order

Inside `release.yml`, the jobs below run in this order when enabled. Project configuration and dry-run mode determine which jobs apply. A failure stops later release steps.

```mermaid
flowchart LR
    Policy["<code>policy</code><br/>Read project settings"] -->|"1. Pass plugin validation policy"| Validate["<code>validate-plugin</code><br/>Validate the Gradle plugin"]
    Validate -->|"2. Wait for validation"| Publish["<code>publish</code><br/>Upload docs and stage Maven artifacts<br/>Push refs and create the GitHub release"]
    Publish -->|"3. Pass plugin publishing settings"| Plugin["<code>publish-plugin</code><br/>Publish to the Gradle Plugin Portal"]
    Plugin -->|"4. Wait for plugin publication"| Central["<code>promote-central</code><br/>Promote the staged Maven artifacts"]
    Central -->|"5. Wait for promotion"| Jira["<code>jira</code><br/>Update Jira versions"]
    Jira -->|"6. Wait for Jira update"| Website["<code>website</code><br/>Update website release metadata"]
```

Git tags use the release version. Set `release.tag-strip-final: true` for projects whose stable tags omit `.Final`.

JReleaser reads its primary Maven group ID from `settings.release.group-id` in
`project-config.yml`. Use `group-id-by-major` when older versions use another primary
group. This setting describes the project. The deployers upload the whole staged Maven
repository, including relocation POMs under their original coordinates.

### Jira release automation

After Maven Central promotion, manual and scheduled releases of ORM (`HHH`), Search
(`HSEARCH`), Validator (`HV`), NoSQL (`HNSQL`) and Tools (`HBX`) call the Jira
automation rule **Release webhook (called by script)**. A dry run skips the webhook.
The [release script](https://github.com/hibernate/hibernate-release-scripts/blob/main/jira-release.sh)
sends the project key, release version and next development version using the project's Jira naming convention.

The rule marks the version released. For a stable release it first creates the next version.
For an Alpha, Beta or CR it skips version creation, so the next version must already exist
if issues need moving. For stable Tools releases it also creates an issue to update the ORM
dependency to the next version, assigns it to that version and transitions it to **Release pending**.

Review the issues assigned to the release before starting it. The rule processes each issue
with the released fix version according to its status:

| Issue state | Jira action |
| --- | --- |
| Resolved or Release pending | Close as Fixed. |
| Closed as Fixed | Leave unchanged. |
| Closed with another resolution | Transition through Awaiting contribution, close again with the original resolution, and remove the released fix version. |
| Any other status | Replace the released fix version with the next version. |

When onboarding a Jira project, add its project branch to the Jira rule and its version mapping
to the release script before setting `settings.release.jira: always` in [project-config.yml](project-config.yml).
The issue-processing steps run even for keys without a version-release branch. Commons Annotations
(`HCANN`) stays disabled until the rule handles its versions.

## Scheduled publishing

The dispatcher runs on its regular schedule. Maintainers can also select a batch manually
with **Schedule releases and snapshots** on `hibernate/.github` main. Both entry points
honor the same per-project switches. All projects currently have both switches disabled.
To resume one operation for one project, enable
`settings.release.schedule-releases` or `settings.release.schedule-snapshots` in
[project-config.yml](project-config.yml). Branch rules apply only after that switch is on.
Manual publishing is independent of these switches.

Both release and snapshot schedules in `hibernate/.github` dispatch the project
workflow by filename. Keep `.github/workflows/publish.yml` on the project's
default branch and on every branch selected for scheduled publishing. The
project run submits the selected commit for publishing. Dispatch failures
appear in the scheduler run.

### Scheduled releases

When starting either release batch manually, select **Dry run** to dispatch the same opted-in branches in dry-run mode.

The Sunday release batch excludes Hibernate Tools. Tools runs on Tuesdays after the ORM dependency bump. Set `release.scheduled: true` under the branch
in the [shared project configuration](project-config.yml)
to opt in. Scheduled releases use the same patch-version inference as manual releases.

### Nightly snapshots

Manual and scheduled snapshot uploads share one queue in `hibernate/.github`.
Before deploying, the publisher reads the remote artifact metadata, merges the
version list and refreshes its checksums. A missing remote file (HTTP 404) is a
first publication; other read errors stop the upload. Timestamped metadata
inside the individual snapshot version directory comes from the new build.
This preserves versions still present on Central. During migration, retire
other writers for the same coordinates before enabling this publisher.
See [the JReleaser metadata discussion](https://github.com/jreleaser/jreleaser/discussions/1862#discussioncomment-12979694).


Set `settings.release.snapshots: true` in the shared config to enable snapshots
for a project. Nightly discovery then includes recently updated `main` and numbered
series branches. To opt in a specific branch, set `release.snapshots: true`
under that branch. See the [feature branch example](#publish-a-snapshot-from-wip90).

A branch needs a commit in the last 24 hours to be selected at night.
You can [publish a snapshot manually](#publish-a-snapshot-manually) regardless
of commit age.

## Release recovery

For releases that publish a Gradle plugin, Maven Central promotion waits for the
Gradle Plugin Portal upload to succeed. If the plugin upload fails, check the
staged Central deployment before retrying. The promotion job reuses that
deployment ID.

If a release stops because the branch advanced before the branch and tag were pushed, start a new project run for the new tip. The documentation upload and Maven Central staging happen before this check. If the check fails, inspect those uploads before retrying. GitHub release creation and Central promotion happen after the push. A manual snapshot can still publish the selected commit after the branch advances.

If a release fails after the tag was pushed, treat it as a partial release and investigate before retrying. Keep the tag. Check the failed step and verify the state of each configured destination, including the documentation site, GitHub Releases, Maven Central (including staged deployments), and the Gradle Plugin Portal where applicable. A job can fail after a destination has accepted its upload.

Use **Re-run failed jobs** only after confirming that the failed jobs can safely repeat any steps that already completed. This requires write access to `hibernate/.github` and Maintain or Admin on the project. The main publish job also requires the branch tip and tag to match the prepared release exactly after the push. If the branch has advanced, deleting the tag will still leave the retry blocked. If a replay is unsafe or blocked, use the run logs and destination state to finish or repair the incomplete publication manually.

## Website deployments

Push to `production` or `staging` in `hibernate/hibernate.org` or
`hibernate/in.relation.to` to request an upload. Maintainers can also run
**Publish website** manually. The project run links to the request in
`hibernate/.github` Deployments, where its status links to the publishing run
and, after success, to the site. A superseded build fails before upload and
leaves the site untouched.

Add both site repositories to the Hibernate Publisher installation so it can
read their source runs and request artifacts. Their launchers use the
organization-wide Hibernate Publishing Requester key. The upload job reads
the website SSH key from the **Publishing** vault in 1Password, item
`WEBSITE_DEPLOY_SSH_KEY`, field `private key`. Release documentation uploads use
the same key because the sites and documentation share an SSH host. The website repositories
only need the request credential.

The **Refresh website members** workflow checks organization membership every
Saturday. A change to the public list pushes to `production` and submits an
ordinary publishing request.

## GitHub Apps and secrets

The Hibernate organization uses two GitHub Apps for publishing.

| App | Installation and permissions | Configuration |
| --- | --- | --- |
| [Hibernate Publishing Requester](https://github.com/organizations/hibernate/settings/apps/hibernate-publishing-requester/installations) | `hibernate/.github` only. **Deployments: write**. | The organization Actions variable `HIBERNATE_PUBLISHING_REQUESTER_APP_CLIENT_ID` and secret `HIBERNATE_PUBLISHING_REQUESTER_APP_PRIVATE_KEY` are available to **All repositories**. |
| [Hibernate Publisher](https://github.com/organizations/hibernate/settings/apps/hibernate-publisher) | Participating project repositories. **Actions: write**, **Contents: write**, and **Issues: write**. | The 1Password Publishing vault holds `HIBERNATE_PUBLISHER_APP_PRIVATE_KEY`. The `hibernate/.github` repository has the `CREDENTIALS_PUBLISHING_SERVICE_ACCOUNT_TOKEN` secret and the `HIBERNATE_PUBLISHER_APP_CLIENT_ID` variable. |

Hibernate Publishing Requester has no webhook subscriptions.

If Actions execution policies apply, allow Maintain and Admin and
Hibernate Publisher to dispatch `publish.yml` in projects. Allow
`deployment_status` from Hibernate Publishing Requester for the request intake workflow.

### Hibernate Publisher branch access

Authenticate `gh` with repository Administration write access and run [`./admin/scripts/release-github-app-rule-bypass.sh`](admin/scripts/release-github-app-rule-bypass.sh) to preview the rulesets that can block Hibernate Publisher. The script requires `jq` and `yq` v4. Run it again with `--apply` to grant the exemptions. Repeat when adding a release repository or changing its rulesets.

GitHub’s **Exempt** mode applies to every branch and rule covered by the ruleset and skips bypass logging. The script inspects active repository-level branch rulesets across all branches.

## Publishing trust decisions

- Publishing trusts the project workflow to record the requested operation and
  version. Requests for releases and snapshots must come from a manual or
  scheduled dispatch of a project workflow. Website requests can also come
  from pushes to `production` or `staging`. The site repository’s branch rules
  determine who can push. A push author does not need Maintain access.
- The Hibernate Publishing Requester key is shared across the organization.
  It can write deployment records in `hibernate/.github`. A matching artifact
  and source-run authorization are still required to publish.
- Gradle Plugin Portal validation requires the Portal key even with
  `--validate-only`. The project build receives the Portal key in a separate
  container for validation and publication. The 1Password service account
  stays outside that container.
- Build and deploy use separate runners to keep deployment credentials away
  from project code and its dependencies. That protects the credentials if a
  dependency accidentally logs its environment or has a vulnerability that
  allows remote code execution on the build runner. Publishing still trusts
  the build outputs and can publish a tampered artifact. Handoff checks catch
  mismatched commits, versions, or staging files. The Plugin Portal credential
  is an exception described below.
- Publishing jobs read release scripts from `main` so a retry can pick up a fix.
  Changes to those scripts can affect how an existing artifact is published.
- Release jobs can copy project-generated series metadata into the website
  repository. Website builds use the current Awestruct build image, so an
  image update can affect the generated site.

## Workflow and action reference

| Workflow | Purpose |
| --- | --- |
| [publish-request-handler](.github/workflows/publish-request-handler.yml) | Verifies project deployment requests and reports the publication result. |
| [publish-schedule-dispatch](.github/workflows/publish-schedule-dispatch.yml) | Dispatches opted-in release branches and recently updated snapshot branches. |
| [release](.github/workflows/release.yml) | Consumes a prepared release and runs its configured publishing steps, including dry runs. |
| [release-plugin](.github/workflows/release-plugin.yml) | Validates or publishes a project’s Gradle plugin from the prepared release tag. |
| [snapshot](.github/workflows/snapshot.yml) | Verifies project-built snapshot artifacts, then uploads them to Maven Central. |
| [publish-website](.github/workflows/publish-website.yml) | Deploys the project-built staging or production version of hibernate.org or in.relation.to. |
| [website-members](.github/workflows/website-members.yml) | Refreshes hibernate.org’s public membership list weekly and commits changes for deployment. |

| Action | Purpose |
| --- | --- |
| [check-publishing-permissions](actions/check-publishing-permissions/action.yml) | Checks that the requester and anyone retrying a publication have the required role on the target project. |
| [resolve-publishing-config](actions/resolve-publishing-config/action.yml) | Resolves publishing settings for a project branch or lists scheduling settings for all projects. |

## Examples

Open **Actions → Publish release or snapshot → Run workflow** in the project
repository for each example.

### Release a Beta from main

The build on `main` declares `9.0.0-SNAPSHOT`. Select `main`, choose
**Release**, and enter `9.0.0.Beta1` in **Version**.

### Release a patch from a series branch

The `7.4` branch has `publish.yml` and builds `7.4.2-SNAPSHOT`. Select `7.4`
and choose **Release**. Leave **Version** blank to infer `7.4.2.Final`. The same applies
if `main` builds `7.4.2-SNAPSHOT`.

### Release from wip/9.0

The `wip/9.0` branch has `publish.yml` and builds `9.0.0-SNAPSHOT`. Select
`wip/9.0`, choose **Release**, and enter `9.0.0.Alpha1` explicitly.

### Publish a snapshot manually

The `7.4` branch has `publish.yml` and builds `7.4.2-SNAPSHOT`. When enabled, nightly
publishing covers recently updated series branches. To publish now,
select `7.4`, choose **Snapshot**, and leave **Version** blank.

### Publish a snapshot from wip/9.0

The `wip/9.0` branch has `publish.yml`. Give it a different snapshot version
from `main` to avoid publishing to the same Maven coordinates. For example,
use `9.0.0-SNAPSHOT` while `main` builds `8.0.0-SNAPSHOT`, or use a qualifier
such as `8.0.0-somefeature-SNAPSHOT` or `8.0.0.somefeature-SNAPSHOT`.

To publish manually, select `wip/9.0`, choose **Snapshot**, and leave
**Version** blank. To also publish nightly when the branch has recent commits,
add this under the project’s entry in the [shared config](project-config.yml):

```yaml
branches:
  'wip/9.0':
    release:
      snapshots: true
```

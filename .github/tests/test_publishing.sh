#!/usr/bin/env bash
# Exercise workflow shell steps with local GitHub API and configuration fixtures.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
export GITHUB_OUTPUT="$work/output" GITHUB_STEP_SUMMARY="$work/summary" TMPDIR="$work" RUNNER_TEMP="$work"

step() {
  JOB=$2 STEP=$3 yq -er '.jobs[strenv(JOB)].steps[] | select(.id == strenv(STEP) or .name == strenv(STEP)) | .run' "$root/.github/workflows/$1.yml"
}

run_step() {
  : > "$GITHUB_OUTPUT"
  bash -eo pipefail -c "$script"
}

reject() {
  if run_step >rejected.log 2>&1; then
    cat rejected.log >&2
    echo "Expected rejection: $1" >&2
    exit 1
  fi
}

output() {
  sed -n "s/^$1=//p" "$GITHUB_OUTPUT"
}

script=$(step publish-request-handler verify-request proof)
gh() {
  case "$1 $2" in
    "api repos/hibernate/$PROJECT/actions/runs/9") echo "$RUN" ;;
    "api --paginate") echo 123 ;;
    "run download") echo "$REQUEST" > "${!#}/publishing-request.json" ;;
    *) return 1 ;;
  esac
}
export -f gh
export GITHUB_SERVER_URL=https://github.com GITHUB_API_URL=https://api.github.com GITHUB_REPOSITORY=hibernate/.github
export PROJECT=hibernate-orm SOURCE_RUN=9 DEPLOYMENT_ID=42
export RUN='{"repository":{"full_name":"hibernate/hibernate-orm"},"head_repository":{"full_name":"hibernate/hibernate-orm"},"head_branch":"release/7.4","head_sha":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","event":"workflow_dispatch"}'
export REQUEST='{"deployment_id":"42","prepared":{"commits-artifact-id":"123"},"operation":"Release","dry_run":true,"version":"7.4.1.Final","highlights":"First line\nSecond line"}'
run_step
output request | jq -e --argjson expected "$REQUEST" --argjson run "$RUN" \
  '. == ($expected | del(.deployment_id) | . + {branch:$run.head_branch, sha:$run.head_sha})' >/dev/null
for detail in 'Release dry run' 'release/7.4' '7.4.1.Final' '    Second line' \
    'hibernate/hibernate-orm/actions/runs/9)' 'repos/hibernate/.github/deployments/42)'; do
  grep -Fq "$detail" "$GITHUB_STEP_SUMMARY"
done
DEPLOYMENT_ID=43 reject 'deployment mismatch'
RUN=$(jq '.head_repository.full_name="fork/hibernate-orm"' <<<"$RUN") reject 'fork'
RUN=$(jq '.event="push"' <<<"$RUN") reject 'release on push'
REQUEST=$(jq '.prepared["commits-artifact-id"]="999"' <<<"$REQUEST") reject 'foreign artifact'

REQUEST=$(jq '.operation="Snapshot" | .prepared={"artifact-id":"123"}' <<<"$REQUEST") reject 'snapshot dry run'
grep -q 'Dry run is currently supported only for releases' rejected.log
PROJECT=hibernate.org
RUN=$(jq '.repository.full_name="hibernate/hibernate.org" | .head_repository=.repository | .head_branch="staging" | .event="push"' <<<"$RUN")
REQUEST=$(jq '.operation="Website" | .dry_run=false | .prepared={"artifact-id":"123"} | .version="" | .highlights=""' <<<"$REQUEST")
run_step
output request | jq -e '.operation == "Website"' >/dev/null
RUN=$(jq '.event="pull_request"' <<<"$RUN") reject 'website on pull request'
RUN=$(jq '.head_branch="topic"' <<<"$RUN") reject 'website from topic branch'

(
  export REQUEST_JSON
  # Rejected requests above clear the output file. Recover the verified website fixture.
  run_step
  REQUEST_JSON=$(output request)
  export REQUEST=success WEBSITE=success RELEASE=skipped SNAPSHOT=skipped
  export GITHUB_RUN_ID=100 GITHUB_RUN_ATTEMPT=2
  script=$(step publish-request-handler report 'Report publication result')
  gh() { echo "$*" >> "$RUNNER_TEMP/status-calls"; }
  export -f gh
  : > "$GITHUB_STEP_SUMMARY"
  run_step
  grep -Fq 'Website for hibernate.org: success' "$GITHUB_STEP_SUMMARY"
  grep -Fq '[Published website](https://staging.hibernate.org)' "$GITHUB_STEP_SUMMARY"
  grep -Fq 'description=Website completed for hibernate.org from staging (aaaaaaaaaaaa)' "$RUNNER_TEMP/status-calls"
  grep -Fq 'state=success' "$RUNNER_TEMP/status-calls"
  : > "$GITHUB_STEP_SUMMARY"
  WEBSITE=failure run_step
  grep -Fq 'Website for hibernate.org: failure' "$GITHUB_STEP_SUMMARY"
  ! grep -Fq '[Published website]' "$GITHUB_STEP_SUMMARY" || exit 1
  REQUEST_JSON=$(jq '.operation="Release" | .dry_run=true | .prepared.release="7.4.1.Final"' <<< "$REQUEST_JSON")
  WEBSITE=skipped RELEASE=success PROJECT=hibernate-orm run_step
  grep -Fq 'description=Release dry run 7.4.1.Final completed for hibernate-orm' "$RUNNER_TEMP/status-calls"
)

script=$(step publish-schedule-dispatch discover schedule)
for batch in releases tools-releases; do
  DRY_RUN=true TRIGGER=$batch run_step
  [[ $(output operation) == Release && $(output batch) == "$batch" ]]
done
DRY_RUN=false TRIGGER=releases run_step
[[ $(output operation) == Release ]]
DRY_RUN= TRIGGER='13 2 * * *' run_step
[[ $(output operation) == Snapshot ]]
DRY_RUN=true TRIGGER=snapshots reject 'snapshot dry run'

script=$(step publish-schedule-dispatch discover releases)
export CONFIG='[
  {"repository":"hibernate/hibernate-orm","schedule-releases":true,"scheduled-release-branches":["7.4"]},
  {"repository":"hibernate/hibernate-tools","schedule-releases":true,"scheduled-release-branches":["6.6"]},
  {"repository":"hibernate/unscheduled","schedule-releases":false,"scheduled-release-branches":["main"]}
]'
BATCH=releases run_step
output targets | jq -e '. == [{"project":"hibernate-orm","branch":"7.4"}]' >/dev/null
BATCH=tools-releases run_step
output targets | jq -e '. == [{"project":"hibernate-tools","branch":"6.6"}]' >/dev/null

script=$(step publish-schedule-dispatch discover snapshots)
CONFIG='[
  {"repository":"hibernate/hibernate-orm","schedule-snapshots":true,"snapshot-default":true,"snapshot-branch-overrides":{"wip/9.0":true,"7.4":false}},
  {"repository":"hibernate/disabled","schedule-snapshots":false,"snapshot-default":true,"snapshot-branch-overrides":{}}
]'
gh() {
  [[ "$*" == *"repo=hibernate-orm"* ]] || return 1
  jq -n --arg recent "$(date -u +%FT%TZ)" '{data:{repository:{refs:{nodes:[
    {name:"main",target:{committedDate:$recent}},
    {name:"7.4",target:{committedDate:$recent}},
    {name:"7.3",target:{committedDate:"2000-01-01T00:00:00Z"}},
    {name:"topic",target:{committedDate:$recent}},
    {name:"wip/9.0",target:{committedDate:$recent}}
  ]}}}}'
}
run_step
output targets | jq -e '. == [{"project":"hibernate-orm","branch":"main"},{"project":"hibernate-orm","branch":"wip/9.0"}]' >/dev/null

script=$(step publish-schedule-dispatch dispatch 'Dispatch project publishing')
gh() { return 1; }
PROJECT=hibernate-orm BRANCH=7.4 OPERATION=Release reject 'dispatch failed'

script=$(step publish-website deploy 'Check the current branch tip')
gh() { echo "$TIP"; }
export SITE=hibernate.org BRANCH=staging SHA=current
TIP=current run_step
TIP=newer reject 'stale website'

script=$(yq -er '.runs.steps[0].run' "$root/actions/resolve-publishing-config/action.yml")
curl() { cp "$FIXTURE" "${!#}"; }
export -f curl
export BRANCH=main MERGE_CONFIG="$root/actions/merge-project-config.yq" FIXTURE="$root/project-config.yml"
REPO=all run_step
output projects | jq -e '
  [.[] | select(.["jira-release"] == "always") | .["release-scripts-project"]] | sort ==
  ["hcann", "nosql", "orm", "search", "tools", "validator"]
' >/dev/null
orm=$(output projects | jq 'map(select(.repository == "hibernate/hibernate-orm"))')
REPO=hibernate/hibernate-orm run_step
output projects | jq -e --argjson orm "$orm" '. == $orm and .[0]["release-scripts-project"] == "orm"' >/dev/null
BRANCH=wip/legacy VERSION=5.6.15.Final REPO=hibernate/hibernate-orm run_step
output projects | jq -e '.[0]["group-id"] == "org.hibernate"' >/dev/null
BRANCH=wip/legacy VERSION=6.6.0-SNAPSHOT REPO=hibernate/hibernate-orm run_step
output projects | jq -e '.[0]["group-id"] == "org.hibernate.orm"' >/dev/null
REPO=hibernate/unknown reject 'unknown project'

# Exercise the real status filter, shortening the five-minute timeout for the queued case.
(
  script=$(step publish-project request-publishing 'Confirm publishing handoff')
  gh() { jq -r "$4" <<< "$STATUSES"; }
  timeout() { shift; command timeout 1s "$@"; }
  export -f gh timeout
  export DEPLOYMENT_ID=42 STATUSES
  url=https://github.com/hibernate/.github/actions/runs/123
  for state in in_progress success failure error; do
    STATUSES=$(jq -nc --arg state "$state" --arg url "$url" '[{creator:{login:"github-actions[bot]"},state:$state,log_url:$url}]')
    : > "$GITHUB_STEP_SUMMARY"
    case "$state" in
      in_progress|success) run_step ;;
      failure|error) reject "$state" ;;
    esac
    grep -Fq "$url" "$GITHUB_STEP_SUMMARY"
  done
  STATUSES=$(jq -c '.[0].creator.login="hibernate-publishing-requester[bot]" | .[0].state="queued"' <<< "$STATUSES")
  : > "$GITHUB_STEP_SUMMARY"
  reject 'unacknowledged deployment'
  grep -q 'Publishing handoff unconfirmed' "$GITHUB_STEP_SUMMARY"
)

(
  export GITHUB_EVENT_PATH="$work/event" GITHUB_REPOSITORY GITHUB_RUN_ID=9 DEPLOYMENT_ID=42 DEPLOYMENT_ENVIRONMENT
  gh() {
    if [[ "$2" == */statuses ]]; then return 0; fi
    jq '. + {id:42}' >deployment.json
    jq -r "${!#}" deployment.json
  }
  export -f gh
  for op in Release Snapshot Website 'Release dry run'; do
    GITHUB_REPOSITORY=hibernate/hibernate-orm
    if [[ $op == Website ]]; then GITHUB_REPOSITORY=hibernate/hibernate.org; fi
    operation=${op%% *}
    jq -n --arg op "$operation" --argjson dry "$([[ $op == *' dry run' ]] && echo true || echo false)" \
      '{operation:$op, dry_run:$dry}' >request.json
    script=$(step publish-project request-publishing deployment)
    run_step
    DEPLOYMENT_ENVIRONMENT=$(output environment)
    [[ $DEPLOYMENT_ENVIRONMENT == "${GITHUB_REPOSITORY#*/} - ${operation,,}" ]]
    jq '{deployment:.}' deployment.json >"$GITHUB_EVENT_PATH"
    script=$(step publish-request-handler verify-request source)
    run_step
    [[ $(output project) == "${GITHUB_REPOSITORY#*/}" ]]
    script=$(step publish-request-handler verify-request 'Write publishing request metadata')
    run_step
    jq -e --arg repo "$GITHUB_REPOSITORY" '. == {repository: $repo}' "$RUNNER_TEMP/publishing-request.json" >/dev/null
    script=$(step publish-project request-publishing 'Queue publishing in hibernate/.github')
    run_step
    grep -Fq "/deployments/${DEPLOYMENT_ENVIRONMENT// /%20})" "$GITHUB_STEP_SUMMARY"
  done
)

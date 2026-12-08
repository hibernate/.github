#!/usr/bin/env bash
# Exercise the role gate locally without repository access or publishing credentials.
set -euo pipefail
check=$(realpath "$(dirname "$0")/../check.sh")
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
export PATH="$fixture:$PATH" PROJECT=hibernate-orm GITHUB_REPOSITORY=hibernate/.github
export GITHUB_EVENT_PATH="$fixture/event" GITHUB_RUN_ID=101 GITHUB_RUN_ATTEMPT=1
export GITHUB_EVENT_NAME=deployment_status TRIGGERING_ACTOR=reviewer
export RUN_METADATA_TOKEN=fixture GH_TOKEN=fixture GITHUB_OUTPUT="$fixture/output"
cat > "$fixture/gh" <<'MOCK'
#!/usr/bin/env bash
set -eu
case "$2" in
  repos/hibernate/hibernate-orm/collaborators/author/permission)
    jq -n --arg role "${AUTHOR_ROLE:-maintain}" --argjson id "${AUTHOR_ID:-17}" \
      '{role_name:$role,user:{type:"User",login:"author",id:$id}}' ;;
  repos/hibernate/hibernate-orm/collaborators/reviewer/permission)
    jq -n --arg role "${REVIEWER_ROLE:-admin}" \
      '{role_name:$role,user:{type:"User",login:"reviewer",id:23}}' ;;
  repos/hibernate/hibernate-orm/actions/runs/42)
    jq -n --arg type "${SOURCE_ACTOR_TYPE:-User}" --argjson id "${SOURCE_ACTOR_ID:-17}" \
      '{actor:{type:$type,login:"author",id:$id}}' ;;
  repos/hibernate/hibernate.org/actions/runs/42)
    jq -n --arg event "${SITE_EVENT:-push}"       '{actor:{type:"Bot",login:"automation[bot]",id:47}, event:$event, head_branch:"production"}' ;;
  'users/hibernate-publisher[bot]')
    echo 17 ;;
  repos/hibernate/.github/actions/runs/101/attempts/2)
    jq -n --argjson id "${RETRY_ID:-23}" '{triggering_actor:{type:"User",login:"reviewer",id:$id}}' ;;
  *) exit 1 ;;
esac
MOCK
chmod +x "$fixture/gh"
deny() {
  if env "$@" bash "$check" >"$fixture/denial.log" 2>&1; then
    cat "$fixture/denial.log" >&2
    echo "Expected authorization to fail: $*" >&2
    exit 1
  fi
}

jq -n '{deployment:{payload:{repository:"hibernate/hibernate-orm",run_id:"42"}}}' > "$GITHUB_EVENT_PATH"
bash "$check"
test "$(tail -n 1 "$GITHUB_OUTPUT")" = scheduled=false
AUTHOR_ROLE=admin bash "$check"
export GITHUB_RUN_ATTEMPT=2
bash "$check"
deny RETRY_ID=24
SOURCE_ACTOR_TYPE=Bot GITHUB_RUN_ATTEMPT=1 bash "$check"
test "$(tail -n 1 "$GITHUB_OUTPUT")" = scheduled=true
SOURCE_ACTOR_TYPE=Bot bash "$check"
deny SOURCE_ACTOR_TYPE=Bot REVIEWER_ROLE=read
deny SOURCE_ACTOR_TYPE=Bot SOURCE_ACTOR_ID=18
deny GITHUB_EVENT_NAME=schedule
deny SOURCE_ACTOR_ID=18
deny AUTHOR_ROLE=write
deny REVIEWER_ROLE=write
deny PROJECT=hibernate-search
jq -n '{deployment:{payload:{repository:"hibernate/hibernate.org",run_id:"42"}}}' > "$GITHUB_EVENT_PATH"
PROJECT=hibernate.org GITHUB_RUN_ATTEMPT=1 bash "$check"
deny PROJECT=hibernate.org GITHUB_RUN_ATTEMPT=1 SITE_EVENT=pull_request
echo "Publishing role checks passed"

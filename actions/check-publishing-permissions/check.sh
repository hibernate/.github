#!/usr/bin/env bash
set -euo pipefail

# Bind role checks to GitHub's immutable user IDs, including on reruns.
check_role() {
  local login=$1 expected_id=$2 permission
  permission=$(gh api "repos/hibernate/$PROJECT/collaborators/$login/permission")
  if ! jq -e --arg login "$login" --arg id "$expected_id" '
       (.role_name == "admin" or .role_name == "maintain") and
       .user.type == "User" and (.user.login | ascii_downcase) == ($login | ascii_downcase) and
       (.user.id | type == "number") and (.user.id | tostring) == $id
     ' <<< "$permission" >/dev/null; then
    echo "::error::GitHub must confirm the maintain or admin role for $login on hibernate/$PROJECT."
    exit 1
  fi
}

case "$GITHUB_EVENT_NAME" in
  deployment_status)
    # Re-read the source run so publishing jobs check current permissions.
    source_run=$(jq -er --arg repo "hibernate/$PROJECT" '
      .deployment.payload | select(.repository == $repo) | .run_id |
      select(type == "string" and test("^[0-9]+$"))
    ' "$GITHUB_EVENT_PATH")
    original=$(gh api "repos/hibernate/$PROJECT/actions/runs/$source_run")
    actor_type=$(jq -er '.actor.type' <<< "$original")
    actor_id=$(jq -er '.actor.id | numbers' <<< "$original")
    scheduled=false
    # A site push already passed the website repository’s branch controls.
    if [[ "$PROJECT" == hibernate.org || "$PROJECT" == in.relation.to ]] &&
       jq -e '.event == "push" and (.head_branch == "production" or .head_branch == "staging")' <<< "$original" >/dev/null; then
      :
    elif [[ "$actor_type" == User ]]; then
      login=$(jq -er '.actor.login' <<< "$original")
      check_role "$login" "$actor_id"
    elif [[ "$actor_type" == Bot ]]; then
      publisher_id=$(gh api 'users/hibernate-publisher[bot]' --jq '.id')
      if [[ "$actor_id" != "$publisher_id" ]]; then
        echo "::error::Only Hibernate Publisher can submit scheduled requests."
        exit 1
      fi
      scheduled=true
    else
      echo "::error::Unsupported project workflow actor type."
      exit 1
    fi
    ;;
  *)
    echo "::error::Unsupported publishing trigger."
    exit 1
    ;;
esac

if [[ "$GITHUB_RUN_ATTEMPT" != 1 ]]; then
  # The run-attempt record supplies the retrying actor's numeric ID.
  retry=$(GH_TOKEN="$RUN_METADATA_TOKEN" gh api "repos/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID/attempts/$GITHUB_RUN_ATTEMPT")
  retry_id=$(jq -er --arg login "$TRIGGERING_ACTOR" '
      .triggering_actor | select(.type == "User" and .login == $login) | .id | numbers
    ' <<< "$retry")
  check_role "$TRIGGERING_ACTOR" "$retry_id"
fi

printf 'scheduled=%s\n' "$scheduled" >> "$GITHUB_OUTPUT"

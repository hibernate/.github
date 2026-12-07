#!/usr/bin/env bash
set -euo pipefail

if (( $# > 1 )) || [[ -n ${1:-} && $1 != --apply ]]; then
  echo "Usage: $0 [--apply]" >&2
  [[ ${1:-} == --help && $# == 1 ]] && exit 0
  exit 2
fi

app_id=6022681
config="$(dirname "$0")/../../project-config.yml"
projects=$(yq -r 'to_entries[] | select(.value.settings.release.scripts-project) | .key' "$config")

# The publisher also pushes metadata to the website repository.
for repo in $projects hibernate/hibernate.org; do
  endpoint="repos/$repo/rulesets"
  ids=$(gh api --paginate "$endpoint?targets=branch&includes_parents=false" --jq '.[] | select(.enforcement == "active") | .id')
  if [[ -z $ids ]]; then
    echo "SKIP    $repo: no active repository branch rulesets"
  fi
  for id in $ids; do
    ruleset=$(gh api "$endpoint/$id")
    name=$(jq -r '.name' <<< "$ruleset")
    # A linear push to an existing branch satisfies these rules without an exemption.
    if ! jq -e 'any(.rules[].type; IN("creation", "deletion", "non_fast_forward", "required_linear_history") | not)' <<< "$ruleset" >/dev/null; then
      echo "SKIP    $repo: $name (allows linear updates to existing branches)"
      continue
    fi

    # GitHub replaces the entire bypass list and hides it from callers without write access.
    update=$(jq -c --argjson app "$app_id" '
      if (.bypass_actors | type) != "array" then error("Repository Administration write access required for " + .source + ": " + .name) end |
      .bypass_actors as $actors |
      {actor_type: "Integration", actor_id: $app, bypass_mode: "exempt"} as $publisher |
      select(any($actors[]; {actor_type, actor_id, bypass_mode} == $publisher) | not) |
      {bypass_actors: ([$actors[] | select(.actor_type != "Integration" or .actor_id != $app) |
        {actor_type, actor_id, bypass_mode}] + [$publisher])}' <<< "$ruleset")
    if [[ -z $update ]]; then
      echo "OK      $repo: $name"
    elif [[ ${1:-} == --apply ]]; then
      gh api --method PUT "$endpoint/$id" --input - <<< "$update" >/dev/null
      echo "UPDATED $repo: $name"
    else
      echo "PLAN    $repo: $name"
    fi
  done
done

#!/usr/bin/env bash
set -euo pipefail

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# Fetch both lists before publishing. A failed team lookup must not clear alumni flags.
gh api --paginate --slurp '/orgs/hibernate/teams/alumni/members?per_page=100' > "$tmp/alumni.json"
gh api --paginate --slurp '/orgs/hibernate/public_members?per_page=100' > "$tmp/public.json"
jq -n --slurpfile alumni "$tmp/alumni.json" --slurpfile public "$tmp/public.json" '
  ($alumni[0] | add | map(.login)) as $former |
  $public[0] | add | unique_by(.login) |
  map({login, avatar_url, html_url, alumnus: (.login as $name | $former | index($name) != null)})
' > "$tmp/members.json"

file='repos/hibernate/hibernate.org/contents/_data/members.json'
current=$(gh api "$file?ref=production" --jq .sha)
if [[ "$current" == "$(git hash-object "$tmp/members.json")" ]]; then
  echo 'Public membership is unchanged.'
  exit 0
fi
# Update this file only. GitHub checks its blob SHA, preserving concurrent edits.
jq -n --arg current "$current" --rawfile members "$tmp/members.json" '
  {branch:"production", message:"Update members.json", sha:$current, content:($members | @base64)}
' | gh api --method PUT "$file" --input - --jq .commit.html_url

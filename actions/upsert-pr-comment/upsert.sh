#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright Red Hat Inc. and Hibernate Authors

set -euo pipefail

repository=$1
pr_number=$2
comments="repos/$repository/issues/$pr_number/comments"
body=$(printf '%s\n%s' "$MARKER" "$CONTENT")

if ! pages=$(gh api --paginate "$comments"); then
  echo "::warning::Failed to list comments for $repository#$pr_number"
  [[ -z "${COMMENT_AUTHOR:-}" ]] || exit 1
  pages='[]'
fi
ids=$(jq -sr --arg marker "$MARKER" --arg author "${COMMENT_AUTHOR:-}" '
  [.[][] | select((.body | startswith($marker)) and ($author == "" or .user.login == $author)) | .id]
  | if $author == "" then .[:1] else . end | .[]
' <<< "$pages")

if [[ -n "$ids" ]]; then
  while read -r id; do
    gh api --silent --method PATCH "repos/$repository/issues/comments/$id" -f body="$body"
  done <<< "$ids"
elif [[ "$UPDATE_ONLY" != true ]]; then
  gh api --silent --method POST "$comments" -f body="$body"
fi

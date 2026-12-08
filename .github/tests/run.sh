#!/usr/bin/env bash
# Keep successful CI steps quiet and print their command trace and output on failure.
set -eu
log=$(mktemp)
trap 'rm -f "$log"' EXIT
if PS4='+ ${BASH_SOURCE}:${LINENO}: ' bash -x "$1" >"$log" 2>&1; then
  echo "Passed $1"
else
  status=$?
  cat "$log" >&2
  exit "$status"
fi

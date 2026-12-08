#!/usr/bin/env bash
# Exercise the Maven metadata merger against a disposable HTTP repository.
set -euo pipefail
script=$(realpath "$(dirname "$0")/../scripts/MergeSnapshotMetadata.java")
maven_bin=$(dirname "$(realpath "$(command -v mvn)")")
work=$(mktemp -d)
cd "$work"
coordinate=org/example/test/maven-metadata.xml
local_file=stage/$coordinate
published=remote/$coordinate
version=2.3.0-SNAPSHOT
newer=10.0.0-SNAPSHOT
timestamped=$(dirname "$local_file")/$version/maven-metadata.xml
mkdir -p "$(dirname "$published")" "$(dirname "$timestamped")"
metadata() {
  echo "<metadata><groupId>org.example</groupId><artifactId>test</artifactId><versioning><latest>$1</latest><versions><version>$1</version></versions><lastUpdated>20261208140000</lastUpdated></versioning></metadata>"
}
metadata "$version" > "$local_file"
metadata "$newer" > "$published"
echo '<metadata/>' > "$timestamped"

# Let the JDK's static file server choose a free loopback port.
# Ubuntu runners expose JDK 21 here even when an older Java is the default.
if [[ -n ${JAVA_HOME_21_X64:-} ]]; then export PATH="$JAVA_HOME_21_X64/bin:$PATH"; fi
jwebserver -b 127.0.0.1 -p 0 -d "$work/remote" >server.log 2>&1 &
server=$!
cleanup() {
  status=$?
  kill "$server" 2>/dev/null || true
  wait "$server" 2>/dev/null || true
  if (( status != 0 )); then
    for file in server.log invalid.log "$local_file" "$published"; do
      if [[ -f "$file" ]]; then
        echo "--- $file" >&2
        cat "$file" >&2
      fi
    done
  fi
  rm -rf "$work"
}
trap cleanup EXIT
for ((i=0; i<100; i++)); do
  url=$(sed -n 's/^URL \(http:.*\)/\1/p' server.log)
  [[ -z "$url" ]] || break
  sleep 0.1
done
if [[ -z "$url" ]]; then cat server.log >&2; exit 1; fi

merge() {
  java -cp "$maven_bin/../lib/*" "$script" stage "$url" "$version"
}
merge
cp "$local_file" "$published"
merge
yq -p xml -o json '.metadata.versioning' "$local_file" |
  jq -e --arg newer "$newer" --arg version "$version" \
    '.latest == $newer and .versions.version == [$newer, $version]' >/dev/null
[[ $(cat "$timestamped") == '<metadata/>' ]]
for algorithm in md5 sha1 sha256 sha512; do
  echo "$(cat "$local_file.$algorithm")  $local_file" | "${algorithm}sum" --check
done
echo invalid > "$published"
if merge >invalid.log 2>&1; then echo 'Accepted invalid remote metadata' >&2; exit 1; fi
rm "$published"
merge # First deployment has no remote metadata.

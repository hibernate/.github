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
  if [[ -n ${fault_server:-} ]]; then kill "$fault_server" 2>/dev/null || true; fi
  kill "$server" 2>/dev/null || true
  wait "$server" 2>/dev/null || true
  if (( status != 0 )); then
    for file in server.log faults.log recover.log invalid.log "$local_file" "$published"; do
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

# Compile once; use a one-second request deadline and proportional retry delays on loopback.
javac -cp "$maven_bin/../lib/*" -d "$work" "$script"
merge() {
  java -Dsnapshot.metadata.timeoutSeconds=1 -cp "$work:$maven_bin/../lib/*" MergeSnapshotMetadata stage "$url" "$version"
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

# Simulate Central stalling before response headers, then returning a gateway error
# and recovering. For persistent failures the staged metadata must stay intact.
node --input-type=module - "$published" > faults.log 2>&1 <<'JS' &
import http from 'node:http';
import fs from 'node:fs';
let attempts = 0;
const server = http.createServer((req, res) => {
  const scenario = req.url.split('/')[1];
  if (scenario === 'recover') {
    attempts++;
    if (attempts === 1) return;
    if (attempts === 2) { res.writeHead(503).end(); return; }
    res.end(fs.readFileSync(process.argv[2]));
  } else {
    res.writeHead(Number(scenario)).end();
  }
});
server.listen(0, '127.0.0.1', () => console.log(server.address().port));
JS
fault_server=$!
for ((i=0; i<100; i++)); do
  [[ -s faults.log ]] && break
  sleep 0.1
done
origin="http://127.0.0.1:$(head -1 faults.log)"
metadata "$newer" > "$published"
metadata "$version" > "$local_file"
url="$origin/recover/" merge 2>recover.log
grep -q 'HttpTimeoutException.*retrying in 1 second' recover.log
grep -q 'HTTP 503.*retrying in 2 seconds' recover.log
grep -q "$newer" "$local_file"
for status in 503 403; do
  cp "$local_file" unchanged
  if url="$origin/$status/" merge >invalid.log 2>&1; then
    echo "Accepted HTTP $status" >&2; exit 1
  fi
  grep -Fq "$origin/$status/$coordinate" invalid.log
  if [[ $status == 503 ]]; then grep -q 'attempt 3/3' invalid.log
  else ! grep -q 'retrying' invalid.log || exit 1; fi
  cmp unchanged "$local_file"
done

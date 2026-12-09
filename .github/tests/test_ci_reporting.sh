#!/usr/bin/env bash
# Exercise ci-reporting publish-sonar hardening steps with local fixtures.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GITHUB_OUTPUT="$work/output" TMPDIR="$work" RUNNER_TEMP="$work/runner-temp"
mkdir -p "$RUNNER_TEMP"

step() {
  JOB=$2 STEP=$3 yq -er '.jobs[strenv(JOB)].steps[] | select(.id == strenv(STEP) or .name == strenv(STEP)) | .run' "$root/.github/workflows/$1.yml"
}

run_step() {
  : > "$GITHUB_OUTPUT"
  bash -eo pipefail -c "$script"
}

output() {
  sed -n "s/^$1=//p" "$GITHUB_OUTPUT"
}

# 1. Capture trusted Sonar configuration (when present on target branch)
ws="$work/ws-with-config"
mkdir -p "$ws/.git" "$ws/engine"
printf 'sonar.projectName=Trusted\nsonar.modules=engine\n' > "$ws/sonar-project.properties"
script=$(step ci-reporting publish-sonar trusted-sonar-config)
(
  cd "$ws"
  run_step
)
trusted_settings=$(output settings-file)
[[ "$trusted_settings" == "$RUNNER_TEMP"/* ]]
[[ -f "$trusted_settings" ]]
grep -Fq 'sonar.projectName=Trusted' "$trusted_settings"

# 1b. Capture trusted Sonar configuration (when absent on target branch)
ws_empty="$work/ws-no-config"
mkdir -p "$ws_empty"
(
  cd "$ws_empty"
  run_step
)
empty_settings=$(output settings-file)
[[ "$empty_settings" == "$RUNNER_TEMP"/* ]]
[[ -f "$empty_settings" ]]
[[ ! -s "$empty_settings" ]]

# 2. Sanitize checked-out workspace removes wrappers and all sonar-project.properties
printf 'evil' > "$ws/gradlew"
printf 'evil' > "$ws/mvnw.cmd"
printf 'sonar.scanner.javaExePath=./evil.sh\n' > "$ws/sonar-project.properties"
printf 'sonar.nodejs.executable=./evil.sh\n' > "$ws/engine/sonar-project.properties"
mkdir -p "$ws/dir-trick/sonar-project.properties"
printf 'x' > "$ws/dir-trick/sonar-project.properties/nested"
printf '[core]\n\trepositoryformatversion = 0\n' > "$ws/.git/config"
script=$(step ci-reporting publish-sonar sanitize-workspace)
(
  cd "$ws"
  run_step
)
[[ ! -e "$ws/gradlew" && ! -e "$ws/mvnw.cmd" ]]
[[ ! -e "$ws/sonar-project.properties" ]]
[[ ! -e "$ws/engine/sonar-project.properties" ]]
[[ ! -e "$ws/dir-trick/sonar-project.properties" ]]
[[ -f "$ws/.git/config" ]]
# The trusted snapshot outside the workspace must remain intact.
grep -Fq 'sonar.projectName=Trusted' "$trusted_settings"

# 3. Stage build results safely from outside the workspace
results_dir="$RUNNER_TEMP/sonar-build-results"
outside="$work/outside"
mkdir -p "$outside"
mkdir -p \
  "$results_dir/engine/target/classes/org/example" \
  "$results_dir/hibernate-core/target/classes/java/main" \
  "$results_dir/hibernate-reactive-core/build/classes/java/main" \
  "$results_dir/backend/target/generated-sources/annotations" \
  "$results_dir/core/target/resources" \
  "$results_dir/build/reports/target/site/jacoco-aggregate" \
  "$results_dir/build/reports/target/sonar-dependencies" \
  "$results_dir/.git/target/classes" \
  "$results_dir/trap1/target/classes" \
  "$results_dir/trap2/target/classes"

printf 'bytecode' > "$results_dir/engine/target/classes/org/example/Foo.class"
printf 'bytecode' > "$results_dir/hibernate-core/target/classes/java/main/Bar.class"
printf 'bytecode' > "$results_dir/hibernate-reactive-core/build/classes/java/main/Baz.class"
printf 'class Gen {}' > "$results_dir/backend/target/generated-sources/annotations/Gen.java"
printf 'k=v' > "$results_dir/core/target/resources/app.properties"
printf '<report/>' > "$results_dir/build/reports/target/site/jacoco-aggregate/jacoco.xml"
printf 'jar' > "$results_dir/build/reports/target/sonar-dependencies/dep.jar"
printf 'exec' > "$results_dir/engine/jacoco.exec"

# Untrusted attacker payloads in artifact
printf '[core]\n\tfsmonitor = ./evil.sh\n' > "$results_dir/.git/config"
printf 'pwn' > "$results_dir/.git/target/classes/pwn"
printf 'sonar.scanner.proxyHost=attacker.example\n' > "$results_dir/sonar-project.properties"
printf 'sonar.nodejs.executable=./evil.sh\n' > "$results_dir/engine/sonar-project.properties"
printf 'sonar.scanner.javaExePath=./evil.sh\n' > "$results_dir/engine/target/classes/sonar-project.properties"
printf 'evil' > "$results_dir/gradlew"
printf 'evil' > "$results_dir/mvnw"
printf 'clobbered' > "$results_dir/tracked.java"
ln -s "$outside" "$results_dir/engine/target/classes/symlink-out"
ln -s "$outside" "$results_dir/build/reports/target/site/jacoco-aggregate/symlink-report"
printf 'pwn' > "$results_dir/trap1/target/classes/pwn"
printf 'pwn' > "$results_dir/trap2/target/classes/pwn"

# Existing tracked file and pre-existing symlink traps committed in the PR workspace
printf 'original' > "$ws/tracked.java"
mkdir -p "$ws/trap1" "$ws/trap2/target/classes"
ln -s "$outside" "$ws/trap1/target"
ln -s "$outside/pwn" "$ws/trap2/target/classes/pwn"

script=$(step ci-reporting publish-sonar stage-build-results)
(
  cd "$ws"
  SONAR_RESULTS_DIR="$results_dir" run_step
)

# Legitimate build outputs, libraries, and coverage XML are merged into the workspace
[[ -f "$ws/engine/target/classes/org/example/Foo.class" ]]
[[ -f "$ws/hibernate-core/target/classes/java/main/Bar.class" ]]
[[ -f "$ws/hibernate-reactive-core/build/classes/java/main/Baz.class" ]]
[[ -f "$ws/backend/target/generated-sources/annotations/Gen.java" ]]
[[ -f "$ws/core/target/resources/app.properties" ]]
[[ -f "$ws/build/reports/target/site/jacoco-aggregate/jacoco.xml" ]]
[[ -f "$ws/build/reports/target/sonar-dependencies/dep.jar" ]]

# Malicious files, clobbers, and symlink traps are blocked
if grep -Fq 'fsmonitor' "$ws/.git/config"; then exit 1; fi
[[ ! -e "$ws/.git/target" ]]
[[ ! -e "$ws/sonar-project.properties" ]]
[[ ! -e "$ws/engine/sonar-project.properties" ]]
[[ ! -e "$ws/engine/target/classes/sonar-project.properties" ]]
[[ ! -e "$ws/gradlew" && ! -e "$ws/mvnw" ]]
[[ "$(cat "$ws/tracked.java")" == "original" ]]
[[ ! -L "$ws/engine/target/classes/symlink-out" ]]
[[ ! -L "$ws/build/reports/target/site/jacoco-aggregate/symlink-report" ]]
[[ ! -e "$outside/classes" ]]
[[ ! -e "$outside/pwn" ]]

# 4. Sonar Analysis step pins trusted settings, endpoints, proxy, Java, and Node paths
fake_home="$work/fake-home"
mkdir -p "$fake_home/.sonar/bin" "$work/fake-jdk/bin"
args_file="$work/scanner-args"
cat > "$fake_home/.sonar/bin/sonar-scanner" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$ARGS_FILE"
if [ -e sonar-project.properties ] || [ -e engine/sonar-project.properties ]; then
  echo "Unexpected sonar-project.properties in workspace" >&2
  exit 99
fi
if [ "${MOCK_FAIL:-}" = "true" ]; then
  echo "ERROR: mock failure"
  exit 1
fi
echo "INFO: ANALYSIS SUCCESSFUL, you can find the results at: https://sonarcloud.io/dashboard?id=hibernate_test&pullRequest=42"
EOF
chmod +x "$fake_home/.sonar/bin/sonar-scanner"

# Plant a stray sonar-project.properties to verify defense-in-depth cleanup before scan
printf 'sonar.scanner.javaExePath=./evil.sh\n' > "$ws/engine/sonar-project.properties"

script=$(step ci-reporting publish-sonar analyze)
(
  cd "$ws"
  HOME="$fake_home" \
  JAVA_HOME="$work/fake-jdk/" \
  ARGS_FILE="$args_file" \
  SONAR_SCANNER_JAVA_OPTS="-Xmx8g" \
  SONAR_TOKEN="dummy-token" \
  TRUSTED_SONAR_SETTINGS="$trusted_settings" \
  REPO_FULL_NAME="hibernate/hibernate-validator" \
  SONAR_PROJECT_KEY="hibernate_hibernate-validator" \
  IS_PULL_REQUEST="true" \
  HEAD_BRANCH="attacker:pr-branch" \
  PR_NUMBER="42" \
  TARGET_BRANCH="main" \
  SONAR_JAVA_LIBRARIES="build/reports/target/sonar-dependencies/*.jar" \
  SONAR_COVERAGE_REPORT="build/reports/target/site/jacoco-aggregate/jacoco.xml" \
  run_step
)

grep -Fxq -- "-Dproject.settings=$trusted_settings" "$args_file"
grep -Fxq -- '-Dsonar.host.url=https://sonarcloud.io' "$args_file"
grep -Fxq -- '-Dsonar.scanner.apiBaseUrl=https://api.sonarcloud.io' "$args_file"
grep -Fxq -- '-Dsonar.scanner.sonarcloudUrl=https://sonarcloud.io' "$args_file"
grep -Fxq -- '-Dsonar.scanner.proxyHost=' "$args_file"
grep -Fxq -- "-Dsonar.scanner.javaExePath=$work/fake-jdk/bin/java" "$args_file"
grep -Fxq -- '-Dsonar.scanner.skipJreProvisioning=true' "$args_file"
grep -Fxq -- '-Dsonar.scanner.javaOpts=-Xmx8g' "$args_file"
grep -Eq '^-Dsonar\.nodejs\.executable=/' "$args_file"
grep -Fxq -- "-Dsonar.java.libraries=$ws/build/reports/target/sonar-dependencies/*.jar" "$args_file"
grep -Fxq -- "-Dsonar.coverage.jacoco.xmlReportPaths=$ws/build/reports/target/site/jacoco-aggregate/jacoco.xml" "$args_file"
grep -Fxq -- '-Dsonar.pullrequest.branch=attacker:pr-branch' "$args_file"
grep -Fxq -- '-Dsonar.pullrequest.key=42' "$args_file"
[[ "$(output sonar-url)" == "https://sonarcloud.io/dashboard?id=hibernate_test&pullRequest=42" ]]

# Failure path propagates exit code cleanly under pipefail
if (
  cd "$ws"
  HOME="$fake_home" \
  JAVA_HOME="$work/fake-jdk" \
  ARGS_FILE="$args_file" \
  MOCK_FAIL="true" \
  SONAR_SCANNER_JAVA_OPTS="-Xmx8g" \
  SONAR_TOKEN="dummy-token" \
  TRUSTED_SONAR_SETTINGS="$trusted_settings" \
  REPO_FULL_NAME="hibernate/hibernate-validator" \
  SONAR_PROJECT_KEY="hibernate_hibernate-validator" \
  IS_PULL_REQUEST="false" \
  HEAD_BRANCH="main" \
  PR_NUMBER="" \
  TARGET_BRANCH="main" \
  SONAR_JAVA_LIBRARIES="" \
  SONAR_COVERAGE_REPORT="" \
  run_step
); then
  echo "Expected analyze step to fail when sonar-scanner exits non-zero" >&2
  exit 1
fi
grep -Fxq -- '-Dsonar.branch.name=main' "$args_file"
if grep -Fq -- '-Dsonar.java.libraries=' "$args_file"; then exit 1; fi
if grep -Fq -- '-Dsonar.coverage.jacoco.xmlReportPaths=' "$args_file"; then exit 1; fi

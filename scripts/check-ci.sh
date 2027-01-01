#!/usr/bin/env bash
# The gate for this repository. The GitHub workflow runs exactly this script, so
# the local run and the workflow cannot disagree. Run it before every merge.
set -uo pipefail
cd "$(dirname "$0")/.."

fail=0
pass() { printf 'PASS  %s\n' "$1"; }
bad()  { printf 'FAIL  %s -- %s\n' "$1" "$2"; fail=1; }

step_build() {
    if ./gradlew --no-daemon makeJar > /tmp/check-ci-build.log 2>&1; then
        pass "Build the extension jar (./gradlew makeJar)"
    else
        bad "Build the extension jar (./gradlew makeJar)" "see /tmp/check-ci-build.log"
        sed -n '/FAILURE/,$p' /tmp/check-ci-build.log | head -20
        return 1
    fi
}

step_jar_contents() {
    local jar
    jar=$(ls build/libs/*.jar 2>/dev/null | head -1)
    if [[ -z "$jar" ]]; then
        bad "Jar contents" "the build produced no jar"
        return 1
    fi
    if ! unzip -t "$jar" > /dev/null 2>&1; then
        bad "Jar contents" "$jar is not a readable archive"
        return 1
    fi
    local embedded
    embedded=$(unzip -Z1 "$jar" | grep -cE '^burp/I[A-Z].*\.class$' || true)
    if [[ "$embedded" -ne 0 ]]; then
        bad "Jar contents" "$jar embeds $embedded Burp API class(es); Burp supplies those itself"
        return 1
    fi
    if ! unzip -Z1 "$jar" | grep -q '^burp/BurpExtender\.class$'; then
        bad "Jar contents" "burp/BurpExtender.class is missing from $jar"
        return 1
    fi
    pass "Jar contents ($(basename "$jar"): entry class present, no Burp API packaged)"
}

step_build || true
step_jar_contents || true

echo
if [[ "$fail" -eq 0 ]]; then
    echo "gate: all passed"
else
    echo "gate: FAILED"
fi
exit "$fail"

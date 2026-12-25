#!/bin/bash

# Contract: a failed preflight exits 78 and names what failed. On 2026-12-25 a
# missing /opt/homebrew/bin/timeout was shown only as "invalid configuration".

set -u

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "$ROOT_DIR/tests/runner/test-support.bash"

FIXTURE_DIR=$(runner_fixture_create "$ROOT_DIR" "preflight-failure")
STATE_DIR="$FIXTURE_DIR/state"
mkdir -p "$STATE_DIR"
trap 'runner_fixture_cleanup "$FIXTURE_DIR"' EXIT

MISSING_BINARY="$FIXTURE_DIR/bin/missing-lockf"
sed "s#/usr/bin/lockf#$MISSING_BINARY#g" "$ROOT_DIR/lib/run_preflight.sh" \
    >"$FIXTURE_DIR/lib/run_preflight.sh"

PATH="$FIXTURE_DIR/bin:/opt/homebrew/bin:/usr/bin:/bin" HOME="$FIXTURE_DIR/home" NO_COLOR=1 \
    RUNNER_TEST_STATE="$STATE_DIR" \
    /bin/bash "$FIXTURE_DIR/RocketUpdater.sh" --preflight-only >"$STATE_DIR/output" 2>&1
status=$?

if [ "$status" -ne 78 ]; then
    cat "$STATE_DIR/output"
    echo "RED preflight failure: expected exit 78, got $status"
    exit 1
fi
if ! grep -q "Preflight failed:.*missing_binary:$MISSING_BINARY" "$STATE_DIR/output"; then
    cat "$STATE_DIR/output"
    echo "RED preflight failure: the missing binary is not named"
    exit 1
fi

echo "preflight failure reason contract passed"

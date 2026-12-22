#!/bin/bash

# Contract: a node that cannot start does not block its own upgrade. On
# 2026-12-22 the simdjson upgrade removed the library the installed node was
# linked against; npm then died, the npm snapshot failed, and the plugin
# skipped the one upgrade that repaired node.

set -u

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

FIXTURE_DIR=$(mktemp -d "$ROOT_DIR/.plugin-fixture-homebrew-node-broken.XXXXXX")
STATE_DIR="$FIXTURE_DIR/state"
mkdir -p "$FIXTURE_DIR/bin" "$STATE_DIR" "$FIXTURE_DIR/lib/node_modules"
trap '/bin/rm -rf -- "$FIXTURE_DIR"' EXIT

# npm starts only once the fixture brew has upgraded node.
cat >"$FIXTURE_DIR/bin/npm" <<'EOF_NPM'
#!/bin/bash
[ -f "$PLUGIN_TEST_STATE/node-repaired" ] || exit 134
if [ "$1 $2" = "root -g" ]; then
    printf '%s\n' "$NPM_TEST_GLOBAL_ROOT"
fi
exit 0
EOF_NPM

cat >"$FIXTURE_DIR/bin/brew" <<'EOF_BREW'
#!/bin/bash
printf '%s\n' "$*" >>"$PLUGIN_TEST_STATE/brew.log"
case "$*" in
'outdated --formula --quiet') printf 'node\n' ;;
'upgrade --formula node')
    [ -n "${NODE_TEST_STAYS_BROKEN:-}" ] || : >"$PLUGIN_TEST_STATE/node-repaired"
    ;;
esac
exit 0
EOF_BREW
chmod +x "$FIXTURE_DIR/bin/"*

run_plugin() {
    PATH="$FIXTURE_DIR/bin:/usr/bin:/bin" \
        PLUGIN_TEST_STATE="$STATE_DIR" \
        NPM_TEST_GLOBAL_ROOT="$FIXTURE_DIR/lib/node_modules" \
        ROCKETUPDATER_EVENT_LOG="$STATE_DIR/events.log" \
        SUDO_AVAILABLE=true \
        /bin/bash "$ROOT_DIR/scripts/run-plugin.sh" \
        "$ROOT_DIR/plugins/homebrew.sh" update_homebrew </dev/null >"$1" 2>&1
}

run_plugin "$STATE_DIR/repaired"
REPAIRED_STATUS=$?

if [ "$REPAIRED_STATUS" -ne 0 ] || ! grep -qx 'upgrade --formula node' "$STATE_DIR/brew.log"; then
    cat "$STATE_DIR/repaired"
    echo "RED homebrew broken node: the upgrade that repairs node was not run"
    exit 1
fi

/bin/rm -f -- "$STATE_DIR/node-repaired"
NODE_TEST_STAYS_BROKEN=1 run_plugin "$STATE_DIR/still-broken"
STILL_BROKEN_STATUS=$?

if [ "$STILL_BROKEN_STATUS" -ne 1 ] || ! grep -q 'Homebrew items failed: node' "$STATE_DIR/still-broken"; then
    cat "$STATE_DIR/still-broken"
    echo "RED homebrew broken node: a node still broken after its upgrade was reported as success"
    exit 1
fi

echo "homebrew broken node contract passed"

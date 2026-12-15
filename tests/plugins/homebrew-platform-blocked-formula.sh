#!/bin/bash

# Contract: an outdated formula whose new version requires Linux is a warning,
# never an upgrade attempt or a failure. hcxtools 8.1.0 dropped macOS on
# 2026-12-14; the installed 8.0.0 still works, and `brew upgrade` on it exits
# 1 with "An unsatisfied requirement failed this build" on every run.

set -u

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

FIXTURE_DIR=$(mktemp -d "$ROOT_DIR/.plugin-fixture-homebrew-platform.XXXXXX")
STATE_DIR="$FIXTURE_DIR/state"
mkdir -p "$FIXTURE_DIR/bin" "$STATE_DIR"
trap '/bin/rm -rf -- "$FIXTURE_DIR"' EXIT

cat >"$FIXTURE_DIR/bin/brew" <<'EOF_BREW'
#!/bin/bash
case "$*" in
'update') exit 0 ;;
'outdated --formula --quiet')
    printf 'linuxonly\nportable\n'
    exit 0
    ;;
'info --json=v2 --formula linuxonly')
    printf '{"formulae":[{"name":"linuxonly","requirements":[{"name": "linux","cask": null}]}],"casks":[]}\n'
    exit 0
    ;;
'info --json=v2 --formula portable')
    printf '{"formulae":[{"name":"portable","requirements":[]}],"casks":[]}\n'
    exit 0
    ;;
upgrade*)
    printf '%s\n' "$*" >>"$PLUGIN_TEST_STATE/upgrades"
    case "$*" in
    *linuxonly*)
        echo 'Error: linuxonly: An unsatisfied requirement failed this build.' >&2
        exit 1
        ;;
    esac
    exit 0
    ;;
*) exit 0 ;;
esac
EOF_BREW
chmod +x "$FIXTURE_DIR/bin/brew"

set +e
PATH="$FIXTURE_DIR/bin:/usr/bin:/bin" PLUGIN_TEST_STATE="$STATE_DIR" /bin/bash -c '
    set -u
    source "'"$ROOT_DIR"'/lib/print_message.sh"
    source "'"$ROOT_DIR"'/lib/echo_info.sh"
    source "'"$ROOT_DIR"'/lib/echo_success.sh"
    source "'"$ROOT_DIR"'/lib/echo_warning.sh"
    source "'"$ROOT_DIR"'/lib/echo_error.sh"
    source "'"$ROOT_DIR"'/lib/echo_skip.sh"
    source "'"$ROOT_DIR"'/lib/echo_note.sh"
    source "'"$ROOT_DIR"'/lib/echo_change.sh"
    source "'"$ROOT_DIR"'/lib/command_exists.sh"
    source "'"$ROOT_DIR"'/lib/formula_requires_linux.sh"
    source "'"$ROOT_DIR"'/plugins/homebrew.sh"
    update_homebrew
' >"$STATE_DIR/output" 2>&1
STATUS=$?
set -e

if [ "$STATUS" -ne 0 ]; then
    echo "RED homebrew plugin: a Linux-only formula failed the plugin (status $STATUS)"
    cat "$STATE_DIR/output"
    exit 1
fi
if grep -q linuxonly "$STATE_DIR/upgrades"; then
    echo "RED homebrew plugin: brew upgrade ran on a formula that requires Linux"
    exit 1
fi
if ! grep -qx 'upgrade --formula portable' "$STATE_DIR/upgrades"; then
    echo "RED homebrew plugin: the portable formula was not upgraded"
    exit 1
fi
if ! grep -q 'linuxonly now requires Linux' "$STATE_DIR/output"; then
    echo "RED homebrew plugin: the Linux-only formula was not reported"
    cat "$STATE_DIR/output"
    exit 1
fi

echo "GREEN homebrew plugin: a formula that dropped macOS is a warning, not an upgrade"

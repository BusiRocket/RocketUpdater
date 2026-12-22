#!/bin/bash

# Contract: node is upgraded before the other formulae. On 2026-12-22 simdjson
# went first, removed the library node was linked to, and every Node tool on
# the machine failed until node itself was upgraded.

set -u

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "$ROOT_DIR/tests/plugins/plugin-test-support.bash"

FIXTURE_DIR=$(mktemp -d "$ROOT_DIR/.plugin-fixture-homebrew-node-first.XXXXXX")
trap '/bin/rm -rf -- "$FIXTURE_DIR"' EXIT
mkdir -p "$FIXTURE_DIR/bin"
export BREW_LOG="$FIXTURE_DIR/brew.log"
export SUDO_AVAILABLE=true

cat >"$FIXTURE_DIR/bin/brew" <<'EOF_BREW'
#!/bin/bash
printf '%s\n' "$*" >>"$BREW_LOG"
[ "$*" != 'outdated --formula --quiet' ] || printf 'libnghttp2\nnode\nnode@24\nsimdjson\n'
exit 0
EOF_BREW
chmod +x "$FIXTURE_DIR/bin/brew"

# No npm on PATH: the order is what is under test, not the package comparison.
source "$ROOT_DIR/lib/formula_requires_linux.sh"
export -f formula_requires_linux
run_plugin_function "$ROOT_DIR" "$ROOT_DIR/plugins/homebrew.sh" update_homebrew \
    "$FIXTURE_DIR/bin" "$FIXTURE_DIR/output"

UPGRADED=$(sed -n 's/^upgrade --formula //p' "$BREW_LOG" | tr '\n' ' ')
if [ "$UPGRADED" != "node libnghttp2 node@24 simdjson " ]; then
    cat "$FIXTURE_DIR/output"
    echo "RED homebrew node first: formulae were upgraded in the order: $UPGRADED"
    exit 1
fi

echo "homebrew node first contract passed"

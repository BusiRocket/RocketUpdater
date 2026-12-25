#!/bin/bash

# sdkmanager gets a working Java path without spaces, the link is removed
# afterwards, and a failed update still fails the plugin.

set -u

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "$ROOT_DIR/tests/plugins/plugin-test-support.bash"

FIXTURE_DIR=$(mktemp -d "$ROOT_DIR/.plugin-fixture-androidsdk.XXXXXX")
trap '/bin/rm -rf -- "$FIXTURE_DIR"' EXIT
export HOME="$FIXTURE_DIR/home"
export PLUGIN_TEST_STATE="$FIXTURE_DIR/state"
export ANDROID_HOME="$FIXTURE_DIR/sdk"
export JAVA_HOME="$FIXTURE_DIR/Android Studio.app/Home"
SDKMANAGER="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
mkdir -p "$FIXTURE_DIR/bin" "$HOME" "$PLUGIN_TEST_STATE" "$JAVA_HOME/bin" "${SDKMANAGER%/*}"

printf '#!/bin/bash\nexit 1\n' >"$FIXTURE_DIR/bin/pgrep"
printf '#!/bin/bash\nexit 0\n' >"$JAVA_HOME/bin/java"
cat >"$SDKMANAGER" <<'EOF2'
#!/bin/bash
printf '%s\n' "$JAVA_HOME" >"$PLUGIN_TEST_STATE/java-home"
[ -x "$JAVA_HOME/bin/java" ] || exit 9
exit "${PLUGIN_TEST_SDK_STATUS:-0}"
EOF2
chmod +x "$FIXTURE_DIR/bin/pgrep" "$JAVA_HOME/bin/java" "$SDKMANAGER"

run_case() {
    set +e
    run_plugin_function "$ROOT_DIR" "$ROOT_DIR/plugins/androidsdk.sh" update_androidsdk "$FIXTURE_DIR/bin" "$FIXTURE_DIR/output"
    STATUS=$?
    set -e
    USED_JAVA_HOME=$(cat "$PLUGIN_TEST_STATE/java-home")
}

run_case
if [ "$STATUS" -ne 0 ] || [[ $USED_JAVA_HOME == *" "* ]] || [ -L "$USED_JAVA_HOME" ]; then
    cat "$FIXTURE_DIR/output"
    echo "RED androidsdk: Java path '$USED_JAVA_HOME' has a space or was left behind ($STATUS)"
    exit 1
fi

PLUGIN_TEST_SDK_STATUS=3 run_case
if [ "$STATUS" -ne 1 ] || [ -L "$USED_JAVA_HOME" ]; then
    cat "$FIXTURE_DIR/output"
    echo "RED androidsdk: a failed update returned $STATUS or left its link behind"
    exit 1
fi

echo "androidsdk Java path contract passed"

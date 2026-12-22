#!/bin/bash

PLUGIN_NAME="Homebrew"
PLUGIN_VERSION="2.1.0"
DISABLE=false
PLUGIN_PRIORITY=10
PLUGIN_TIMEOUT_SECONDS=1800
PLUGIN_SCHEDULE_ACTION=run
# Bootstrap: the other plugins update binaries Homebrew installs, so it goes first.

check_homebrew() {
    command_exists brew
}

# run_brew_step NAME MAX_ATTEMPTS COMMAND [ARG...] runs the exact argv without
# a shell round-trip; the caller chooses how many attempts the step deserves.
run_brew_step() {
    local step_name=$1
    local max_attempts=$2
    shift 2
    local attempt=1
    local step_status

    while [ "$attempt" -le "$max_attempts" ]; do
        "$@" 2>&1
        step_status=$?

        if [ "$step_status" -eq 0 ]; then
            return 0
        fi

        if [ "$attempt" -lt "$max_attempts" ]; then
            echo_warning "$step_name failed on attempt $attempt/$max_attempts. Retrying in 5 seconds..."
            sleep 5
        fi

        attempt=$((attempt + 1))
    done

    echo_error "$step_name reported errors"
    return 1
}

# Upgrading the node formula replaces the Node/npm runtime, so the global npm
# package tree is snapshotted around it; nothing outside the formula may change.
run_node_formula_upgrade() {
    if ! command_exists npm; then
        run_brew_step "Upgrade of formula node" 1 brew upgrade --formula node
        return $?
    fi

    # A dependency upgraded earlier in the run can leave node unable to start
    # (simdjson on 2026-12-22). npm cannot list anything then, and this upgrade
    # is the repair, so it runs without the comparison.
    if ! npm root -g >/dev/null 2>&1; then
        echo_warning "npm cannot start; upgrading node without comparing the global npm packages"
        run_brew_step "Upgrade of formula node" 1 brew upgrade --formula node || return 1
        if ! npm root -g >/dev/null 2>&1; then
            echo_error "npm still cannot start after upgrading node"
            return 1
        fi
        return 0
    fi

    local before_snapshot
    local after_snapshot
    local upgrade_status
    local violations

    if ! before_snapshot=$(snapshot_global_npm_packages); then
        echo_error "Global npm snapshot failed before upgrading node"
        return 1
    fi

    run_brew_step "Upgrade of formula node" 1 brew upgrade --formula node
    upgrade_status=$?

    if ! after_snapshot=$(snapshot_global_npm_packages); then
        echo_error "Global npm snapshot failed after upgrading node"
        return 1
    fi

    # The formula ships npm itself, so a node upgrade rewrites that package by
    # design; judging it as foreign damage failed every node upgrade (26.8.2 to
    # 26.9.0 on 2026-09-19). Only packages the formula does not own are compared.
    local formula_packages
    formula_packages=$(list_formula_npm_packages node)
    before_snapshot=$(exclude_npm_snapshot_packages "$before_snapshot" "$formula_packages")
    after_snapshot=$(exclude_npm_snapshot_packages "$after_snapshot" "$formula_packages")

    violations=$(compare_global_npm_snapshots "$before_snapshot" "$after_snapshot" "")

    if [ -n "$violations" ]; then
        printf '%s\n' "$violations"
        echo_error "Global npm package tree damaged by the node formula upgrade"
        if declare -F log_event >/dev/null 2>&1 && [ -n "${ROCKETUPDATER_EVENT_LOG:-}" ]; then
            log_event error integrity homebrew failed 0 "target=node $violations" || true
        fi
        return 1
    fi

    return "$upgrade_status"
}

# list_brew_outdated KIND prints one outdated package name per line. Homebrew
# writes deprecation and tap warnings to stderr, so stderr is kept apart from
# the name list: merging them made the plugin try to upgrade a warning line.
#
# Apart, not discarded: those warnings are how Homebrew says a tap is broken or
# a formula is deprecated, so they are echoed to this run's stderr whether the
# enumeration succeeded or failed. Only the temp file's lifetime is short, so a
# killed plugin cannot leave it behind.
list_brew_outdated() {
    local kind=$1
    local names
    local status
    local stderr_file

    stderr_file=$(mktemp -t rocketupdater-brew-outdated) || return 1

    names=$(brew outdated "--$kind" --quiet 2>"$stderr_file")
    status=$?

    if [ -s "$stderr_file" ]; then
        printf 'brew outdated --%s reported:\n' "$kind" >&2
        cat "$stderr_file" >&2
    fi
    /bin/rm -f -- "$stderr_file"

    if [ "$status" -ne 0 ]; then
        return "$status"
    fi

    # A package name is a single token, optionally tap-qualified. Anything else
    # is stray output and must never reach brew upgrade.
    printf '%s\n' "$names" | grep -E '^[A-Za-z0-9@._+-]+(/[A-Za-z0-9@._+-]+){0,2}$' || true
    return 0
}

# formula_left_unlinked NAME succeeds when the formula is installed, is not
# keg-only, and has no linked keg: the upgrade poured it, but `brew link` hit
# files another installer owns. pip writing into Homebrew's Python
# site-packages did exactly that to pillow and pydantic on 2026-10-11.
formula_left_unlinked() {
    local info

    info=$(brew info --json=v1 --formula "$1" 2>/dev/null) || return 1
    case $info in
    *'"keg_only": true'* | *'"keg_only":true'*) return 1 ;;
    esac
    case $info in
    *'"linked_keg": null'* | *'"linked_keg":null'*) return 0 ;;
    esac
    return 1
}

# cask_disabled NAME succeeds when the cask is disabled upstream. brew keeps
# listing such a cask as outdated, and `brew upgrade` on it exits 0 having
# done nothing, so jet-pilot "upgraded" on every run.
cask_disabled() {
    local info

    info=$(brew info --json=v2 --cask "$1" 2>/dev/null) || return 1
    case $info in
    *'"disabled": true'* | *'"disabled":true'*) return 0 ;;
    esac
    return 1
}

# cask_app_needs_sudo NAME succeeds when an app the cask installed into
# /Applications belongs to another user. On a Mac whose Homebrew is shared
# between accounts brew then asks sudo for ownership before replacing the app.
# In a run without sudo that fails only after brew has copied the app into the
# Caskroom as its backup, and that stale copy makes every later upgrade of the
# cask refuse with "It seems there is already an App at ...": on 2026-11-24 one
# unattended run left 34 such copies (about 15 GB) and blocked the next manual
# run entirely.
cask_app_needs_sudo() {
    local app me
    local apps_dir="${ROCKETUPDATER_APPLICATIONS_DIR:-/Applications}"

    me=$(id -un)
    # `brew list --cask` names each app by its Caskroom entry, a link to the
    # copy in /Applications, so the bundle name is what carries over.
    while IFS= read -r app; do
        [ -d "$apps_dir/$app" ] || continue
        [ "$(stat -f %Su "$apps_dir/$app")" = "$me" ] || return 0
    done < <(brew list --cask "$1" 2>/dev/null | grep -oE '[^/]+\.app$' | sort -u)
    return 1
}

update_homebrew() {
    if ! check_homebrew; then
        echo_skip "Homebrew is not installed"
        return 20
    fi

    export HOMEBREW_NO_ASK=1
    # The user installs their own third-party taps deliberately, but the blanket
    # HOMEBREW_NO_REQUIRE_TAP_TRUST is deprecated and printed a warning on every
    # brew call. Trust is now recorded per tap in ~/.homebrew/trust.json via
    # `brew trust --tap`; a tap added later is reported here rather than trusted
    # silently, which is the point of the supported mechanism.
    # Only these casks auto-update themselves in ways worth overriding; a
    # blanket --greedy retries deterministic postflight failures forever.
    # Warp, Lightkey and Flutter sat behind their casks for releases because
    # Brew left them to updaters that never ran. macFUSE installs a pkg, which
    # needs sudo, so it joins only a run that holds it. Never miniforge: its
    # uninstall step removes the base prefix with every environment in it.
    # Never gcloud-cli: its components update through the gcloud plugin and a
    # cask reinstall would drop them.
    local greedy_casks="codexbar goplaces flutter lightkey warp"
    if [ "${SUDO_AVAILABLE:-false}" = true ]; then
        greedy_casks="$greedy_casks macfuse"
    fi
    export HOMEBREW_UPGRADE_GREEDY_CASKS="$greedy_casks"

    # Some cask upgrades call sudo (dotnet-sdk uninstalls its old packages
    # that way). Plugins have no stdin, so without a grant that prompt never
    # returns: on 2026-09-12 a scheduled run waited on it until the plugin
    # timeout killed brew. Brew adds `-A` to sudo whenever SUDO_ASKPASS is set
    # and passes the variable through its environment filter, so pointing it
    # at /usr/bin/false makes the prompt fail at once and the cask fail on its
    # own, leaving the rest of the run untouched. A run holding cached
    # credentials keeps the plain sudo path, which needs no prompt.
    if [ "${SUDO_AVAILABLE:-false}" != true ]; then
        export SUDO_ASKPASS=/usr/bin/false
    fi

    local failed_items=""

    echo_info 'Homebrew: Updating...'
    if ! run_brew_step "Homebrew update" 3 brew update; then
        return 1
    fi

    echo_info 'Homebrew: Enumerating outdated formulae...'
    local outdated_formulae
    if ! outdated_formulae=$(list_brew_outdated formula); then
        echo_error "Homebrew could not enumerate outdated formulae"
        return 1
    fi

    # Node goes first, with the libraries it needs: upgrading one of those on
    # its own can remove the version node is linked to and leave it unable to
    # start (simdjson on 2026-12-22).
    if printf '%s\n' "$outdated_formulae" | grep -qxF node; then
        outdated_formulae=$(printf 'node\n%s\n' "$(printf '%s\n' "$outdated_formulae" | grep -vxF node)")
    fi

    # Upgrade one item at a time so one broken formula or cask cannot mask or
    # abort the rest, and never retry a deterministic upgrade failure.
    #
    # The list is fed on fd 3, not stdin: `brew upgrade` reads stdin and drained
    # the rest of the list, so a run upgraded one package and then behaved as if
    # the remaining ones were already done.
    #
    # A pinned formula is the user's decision to hold a version. brew lists it
    # as outdated and `brew upgrade` on it exits non-zero ("Not upgrading 1
    # pinned package"), so with mysql pinned the plugin failed on every run.
    local pinned_formulae
    pinned_formulae=$(brew list --pinned 2>/dev/null)

    local item
    while IFS= read -r item <&3; do
        [ -n "$item" ] || continue
        if printf '%s\n' "$pinned_formulae" | grep -qxF -- "$item"; then
            echo_note "formula $item is pinned and stays at its version; brew unpin $item to upgrade it"
            continue
        fi
        if formula_requires_linux "$item"; then
            echo_warning "formula $item now requires Linux and stays at its installed version; replace or uninstall it"
            continue
        fi
        echo_info "Homebrew: Upgrading formula $item..."
        if [ "$item" = node ]; then
            if ! run_node_formula_upgrade; then
                failed_items="$failed_items $item"
            else
                echo_change "formula node"
            fi
        elif ! run_brew_step "Upgrade of formula $item" 1 brew upgrade --formula "$item"; then
            failed_items="$failed_items $item"
            if formula_left_unlinked "$item"; then
                echo_error "$item is installed but not linked: other files occupy its paths (often a pip install into Homebrew's Python). Inspect with: brew link --overwrite --dry-run $item"
            fi
        else
            echo_change "formula $item"
        fi
    done 3<<<"$outdated_formulae"

    echo_info 'Homebrew: Enumerating outdated casks...'
    local outdated_casks
    if ! outdated_casks=$(list_brew_outdated cask); then
        echo_error "Homebrew could not enumerate outdated casks"
        return 1
    fi

    while IFS= read -r item <&3; do
        [ -n "$item" ] || continue
        if cask_disabled "$item"; then
            echo_warning "cask $item is disabled upstream and can no longer be upgraded; replace or uninstall it"
            continue
        fi
        if [ "${SUDO_AVAILABLE:-false}" != true ] && cask_app_needs_sudo "$item"; then
            echo_warning "cask $item left for a run holding sudo: its app in /Applications belongs to another user"
            continue
        fi
        echo_info "Homebrew: Upgrading cask $item..."
        if ! run_brew_step "Upgrade of cask $item" 1 \
            brew upgrade --cask --no-ask --no-quit "$item"; then
            failed_items="$failed_items $item"
        else
            echo_change "cask $item"
        fi
    done 3<<<"$outdated_casks"

    if [ -n "$failed_items" ]; then
        echo_error "Homebrew items failed:$failed_items"
        return 1
    fi

    echo_success "Homebrew packages updated"
    return 0
}

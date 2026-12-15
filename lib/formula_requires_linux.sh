#!/bin/bash

# formula_requires_linux NAME succeeds when the formula's current version
# declares a Linux requirement. brew still lists such a formula as outdated on
# macOS, and `brew upgrade` on it exits 1 with "An unsatisfied requirement
# failed this build", so hcxtools 8.1.0 failed every run from 2026-12-14
# while the installed 8.0.0 kept working.
formula_requires_linux() {
    local info

    info=$(brew info --json=v2 --formula "$1" 2>/dev/null) || return 1
    case $info in
    *'"requirements"'*'"name": "linux"'* | *'"requirements"'*'"name":"linux"'*) return 0 ;;
    esac
    return 1
}

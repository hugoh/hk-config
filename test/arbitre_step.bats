#!/usr/bin/env bats
# base.pkl's `arbitre` step must run whichever of arbitre and jactionlint a
# repo has. Runs the real hk with stub linters that log how they were called.

bats_require_minimum_version 1.5.0

setup() {
    REPO="${BATS_TEST_TMPDIR}/repo"
    STUBS="${BATS_TEST_TMPDIR}/bin"
    export CALLS="${BATS_TEST_TMPDIR}/calls"
    mkdir -p "$REPO/.github/workflows" "$STUBS"
    : >"$CALLS"
    cp "${BATS_TEST_DIRNAME}/../base.pkl" "$REPO/"
    ln -s "$(command -v hk)" "$STUBS/hk"
    local hk_version
    hk_version=$(hk --version | awk '{print $2}')
    cat >"$REPO/hk.pkl" <<PKL
amends "package://github.com/jdx/hk/releases/download/v${hk_version}/hk@${hk_version}#/Config.pkl"
import "base.pkl" as Base

min_hk_version = Base.min_hk_version

steps {
    ["arbitre"] = Base.base["arbitre"]
}
PKL
    echo 'on: push' >"$REPO/.github/workflows/ci.yml"
    git -C "$REPO" init -q
    git -C "$REPO" add -A
}

stub() { # stub <name> <exit status>
    cat >"$STUBS/$1" <<SH
#!/bin/sh
echo "$1 \$*" >>"\$CALLS"
echo '{"version":"2.1.0","runs":[]}'
exit $2
SH
    chmod +x "$STUBS/$1"
}

# Only the stubs and the system directories, so an installed arbitre or
# jactionlint can't leak in.
run_hk() {
    cd "$REPO" && PATH="$STUBS:/usr/bin:/bin" hk "$@" --all --step arbitre 2>&1
}

@test "arbitre is preferred when both tools are installed" {
    stub arbitre 0
    stub jactionlint 0
    run run_hk check
    [ "$status" -eq 0 ]
    [ "$(cat "$CALLS")" = "arbitre --format sarif .github/workflows/ci.yml" ]
}

@test "jactionlint runs when arbitre is not installed" {
    stub jactionlint 0
    run run_hk check
    [ "$status" -eq 0 ]
    [ "$(cat "$CALLS")" = "jactionlint --format sarif .github/workflows/ci.yml" ]
}

@test "a finding fails the step with either tool" {
    stub jactionlint 1
    run run_hk check
    [ "$status" -ne 0 ]
    stub arbitre 1
    run run_hk check
    [ "$status" -ne 0 ]
    grep -q '^arbitre ' "$CALLS"
}

@test "the step fails when neither tool is installed" {
    run -127 run_hk check
}

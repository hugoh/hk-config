#!/usr/bin/env bats
# base.pkl's `arbitre_online` step must run in the `ci` profile only, with a
# token. Runs the real hk with a stub arbitre that logs how it was called.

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
    ["arbitre_online"] = Base.base["arbitre_online"]
}
PKL
    echo 'on: push' >"$REPO/.github/workflows/ci.yml"
    git -C "$REPO" init -q
    git -C "$REPO" add -A
}

stub_arbitre() { # stub_arbitre <exit status of an online run>
    cat >"$STUBS/arbitre" <<SH
#!/bin/sh
echo "token=\$GITHUB_TOKEN \$*" >>"\$CALLS"
echo '{"version":"2.1.0","runs":[]}'
case "\$*" in *--online*) exit $1 ;; esac
SH
    chmod +x "$STUBS/arbitre"
}

# Only the stub and the system directories, so an installed arbitre can't leak in.
run_hk() {
    cd "$REPO" && env -u GITHUB_TOKEN -u PINACT_GITHUB_TOKEN PATH="$STUBS:/usr/bin:/bin" "$@" 2>&1
}

@test "the online checks don't run by default" {
    stub_arbitre 1
    run run_hk hk check --all
    [ "$status" -eq 0 ]
    [ "$(cat "$CALLS")" = "token= --format sarif .github/workflows/ci.yml" ]
}

@test "the online checks run in the ci profile, with pinact's token" {
    stub_arbitre 0
    run run_hk PINACT_GITHUB_TOKEN=pinact hk check --all --profile ci
    [ "$status" -eq 0 ]
    grep -qx 'token=pinact --online --format sarif .github/workflows/ci.yml' "$CALLS"
}

@test "GITHUB_TOKEN wins over pinact's token" {
    stub_arbitre 0
    run run_hk GITHUB_TOKEN=github PINACT_GITHUB_TOKEN=pinact hk check --all --profile ci
    [ "$status" -eq 0 ]
    grep -q '^token=github --online ' "$CALLS"
}

@test "an online finding fails the ci profile" {
    stub_arbitre 1
    run run_hk hk check --all --profile ci
    [ "$status" -ne 0 ]
}

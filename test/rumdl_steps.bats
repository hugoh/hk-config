#!/usr/bin/env bats
# base.pkl's rumdl steps must not enforce a line length, whatever the repo's own
# rumdl config says, without losing other findings. Runs the real hk and rumdl.

bats_require_minimum_version 1.5.0

setup() {
    REPO="${BATS_TEST_TMPDIR}/repo"
    mkdir -p "$REPO"
    cp "${BATS_TEST_DIRNAME}/../base.pkl" "$REPO/"
    local hk_version
    hk_version=$(hk --version | awk '{print $2}')
    cat >"$REPO/hk.pkl" <<PKL
amends "package://github.com/jdx/hk/releases/download/v${hk_version}/hk@${hk_version}#/Config.pkl"
import "base.pkl" as Base

min_hk_version = Base.min_hk_version

steps {
    ["rumdl"] = Base.base["rumdl"]
    ["rumdl_format"] = Base.base["rumdl_format"]
}
PKL
    LONG_LINE="$(printf 'word %.0s' {1..40})end"
    printf '# Title\n\n%s\n' "$LONG_LINE" >"$REPO/long.md"
    git -C "$REPO" init -q
}

rumdl_steps() { # rumdl_steps <check|fix>
    git -C "$REPO" add -A
    cd "$REPO" && hk "$1" --all 2>&1
}

@test "a long line passes" {
    run rumdl_steps check
    [ "$status" -eq 0 ]
}

@test "a long line passes and is not wrapped in a repo that configures MD013" {
    printf '[MD013]\ncode-blocks = false\nreflow = true\n' >"$REPO/.rumdl.toml"
    run rumdl_steps check
    [ "$status" -eq 0 ]
    printf '\n\n\nend\n' >>"$REPO/long.md"
    run rumdl_steps fix
    grep -qxF "$LONG_LINE" "$REPO/long.md"
}

@test "other findings are still reported and fixed" {
    printf '# Title\n\n\n\ntext\n' >"$REPO/blank.md"
    run rumdl_steps check
    [ "$status" -ne 0 ]
    run rumdl_steps fix
    [ "$(cat "$REPO/blank.md")" = "$(printf '# Title\n\ntext')" ]
}

@test "rules the repo disables stay disabled" {
    printf '# Title\n\n\n\ntext\n' >"$REPO/blank.md"
    printf '[global]\ndisable = ["MD012"]\n' >"$REPO/.rumdl.toml"
    run rumdl_steps check
    [ "$status" -eq 0 ]
}

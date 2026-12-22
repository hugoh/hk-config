#!/usr/bin/env bats
# base.pkl's `typos` step must accept the tool name arbitre without losing
# real findings or the repo's own typos config. Runs the real hk and typos.

bats_require_minimum_version 1.5.0

setup() {
    REPO="${BATS_TEST_TMPDIR}/repo"
    mkdir -p "$REPO/.github"
    cp "${BATS_TEST_DIRNAME}/../base.pkl" "$REPO/"
    local hk_version
    hk_version=$(hk --version | awk '{print $2}')
    cat >"$REPO/hk.pkl" <<PKL
amends "package://github.com/jdx/hk/releases/download/v${hk_version}/hk@${hk_version}#/Config.pkl"
import "base.pkl" as Base

min_hk_version = Base.min_hk_version

steps {
    ["typos"] = Base.base["typos"]
}
PKL
    printf '[tools]\narbitre = "3.1.0"\n' >"$REPO/mise.toml"
    printf 'profile: default\n' >"$REPO/.github/arbitre.yaml"
    git -C "$REPO" init -q
}

typos_step() { # typos_step <check|fix>
    git -C "$REPO" add -A
    cd "$REPO" && hk "$1" --all --step typos 2>&1
}

@test "arbitre is accepted in contents and file names" {
    run typos_step check
    [ "$status" -eq 0 ]
}

@test "fix corrects a real typo and leaves arbitre alone" {
    printf 'maintainance\n' >"$REPO/notes.txt"
    run typos_step check
    [ "$status" -ne 0 ]
    run typos_step fix
    [ "$(cat "$REPO/notes.txt")" = "maintenance" ]
    grep -q '^arbitre = ' "$REPO/mise.toml"
}

@test "the repo's own typos config still applies" {
    printf 'maintainance\n' >"$REPO/notes.txt"
    printf 'maintainance\n' >"$REPO/excluded.txt"
    printf '[files]\nextend-exclude = ["excluded.txt"]\n\n[default.extend-words]\nmaintainance = "maintainance"\n' >"$REPO/.typos.toml"
    run typos_step check
    [ "$status" -eq 0 ]
}

@test "an invalid repo typos config is still an error" {
    printf '[invalid TOML\n' >"$REPO/.typos.toml"
    run typos_step check
    [ "$status" -ne 0 ]
}

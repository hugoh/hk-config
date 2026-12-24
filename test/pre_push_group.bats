#!/usr/bin/env bats
# base.pkl's `pre_push` group must replace the working-tree gitleaks scan with
# one over the pushed commits, in the pre-push hook only. Runs the real hk and
# gitleaks.

bats_require_minimum_version 1.5.0

ZERO=0000000000000000000000000000000000000000

setup() {
    export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
    export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com
    export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
    REPO="${BATS_TEST_TMPDIR}/repo"
    mkdir "$REPO"
    cp "${BATS_TEST_DIRNAME}/../base.pkl" "$REPO/"
    local hk_version
    hk_version=$(hk --version | awk '{print $2}')
    cat >"$REPO/hk.pkl" <<PKL
amends "package://github.com/jdx/hk/releases/download/v${hk_version}/hk@${hk_version}#/Config.pkl"
import "base.pkl" as Base

min_hk_version = Base.min_hk_version

local linters = new Mapping<String, Step> {
    ["gitleaks"] = Base.base["gitleaks"]
}

steps = linters

hooks {
    ["pre-push"] {
        steps = (linters) { ...Base.pre_push }
    }
}
PKL
    cd "$REPO" || return 1
    git init -q -b main
    git init -q --bare "${BATS_TEST_TMPDIR}/remote.git"
    git remote add origin "${BATS_TEST_TMPDIR}/remote.git"
    commit base
    git push -q origin main
    git remote set-head origin main
    BASE=$(git rev-parse HEAD)
}

commit() {
    git add -A
    git commit -qm "$1"
}

add_secret() {
    # Split so that secret scanners don't flag this file.
    printf 'awsToken = "%s%s"\n' AKIA LALEMEL33243OLIA >secret.txt
    commit "add secret"
}

remove_secret() {
    rm secret.txt
    commit "remove secret"
}

# pre_push <remote oid>...: push HEAD to one ref per remote oid
pre_push() {
    local oid n=0
    for oid in "$@"; do
        n=$((n + 1))
        printf 'refs/heads/b%s %s refs/heads/b%s %s\n' "$n" "$(git rev-parse HEAD)" "$n" "$oid"
    done | hk run pre-push --from-hook origin url 2>&1
}

@test "a clean push passes" {
    echo ok >notes.txt
    commit clean
    run pre_push "$BASE"
    [ "$status" -eq 0 ]
    [[ $output == *"gitleaks git"* ]] || false
    [[ $output != *"gitleaks dir"* ]] || false
}

@test "a secret in the pushed commits is blocked, and redacted" {
    add_secret
    run pre_push "$BASE"
    [ "$status" -ne 0 ]
    [[ $output == *"leaks found: 1"* ]] || false
    [[ $output != *LALEMEL33243OLIA* ]] || false
}

@test "a secret that a later commit removes is blocked" {
    add_secret
    remove_secret
    run pre_push "$BASE"
    [ "$status" -ne 0 ]
    [[ $output == *"leaks found: 1"* ]] || false
}

@test "a secret in a new branch is blocked" {
    add_secret
    remove_secret
    run pre_push "$ZERO"
    [ "$status" -ne 0 ]
    [[ $output == *"leaks found: 1"* ]] || false
}

@test "a push that updates several refs fails instead of going unscanned" {
    echo ok >notes.txt
    commit clean
    run pre_push "$BASE" "$ZERO"
    [ "$status" -ne 0 ]
    [[ $output == *"one at a time"* ]] || false
}

@test "hk check still scans the working tree" {
    run hk check --all
    [ "$status" -eq 0 ]
    [[ $output == *"gitleaks dir"* ]] || false
    add_secret
    run hk check --all
    [ "$status" -ne 0 ]
}

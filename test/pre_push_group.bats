#!/usr/bin/env bats
# base.pkl's `pre_push` group must replace the file scan of betterleaks with
# one over the pushed commits, in the pre-push hook only. Runs the real hk and
# betterleaks.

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
    ["betterleaks"] = Base.base["betterleaks"]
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
    printf 'token = "%s%s"\n' ghp_ qOomCIZBWchHR4v5FPp9UiQRS9CyigrCkXXuIJQPfe63f12a >secret.txt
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
    [[ $output == *"betterleaks stdin"* ]] || false
    [[ $output != *"betterleaks fs"* ]] || false
}

@test "a secret in the pushed commits is blocked, and redacted" {
    add_secret
    run pre_push "$BASE"
    [ "$status" -ne 0 ]
    [[ $output == *"leaks found: 1"* ]] || false
    [[ $output != *qOomCIZBWchHR4v5FPp9* ]] || false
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

@test "a clean push of several refs passes" {
    echo ok >notes.txt
    commit clean
    run pre_push "$BASE" "$ZERO"
    [ "$status" -eq 0 ]
    [[ $output == *"no leaks found"* ]] || false
}

@test "a secret in only the second pushed ref is blocked" {
    git checkout -q -b clean
    echo ok >notes.txt
    commit clean
    git checkout -q main
    add_secret
    remove_secret
    printf 'refs/heads/a %s refs/heads/a %s\nrefs/heads/b %s refs/heads/b %s\n' "$(git rev-parse clean)" "$ZERO" "$(git rev-parse main)" "$ZERO" >"$BATS_TEST_TMPDIR/refs"
    run bash -c "hk run pre-push --from-hook origin url <'$BATS_TEST_TMPDIR/refs' 2>&1"
    [ "$status" -ne 0 ]
    [[ $output == *"leaks found: 1"* ]] || false
}

@test "a hook without pushed refs or a range fails instead of going unscanned" {
    sed -i.bak 's/^steps = linters$/steps = (linters) { ...Base.pre_push }/' hk.pkl
    run hk check --all
    [ "$status" -ne 0 ]
    [[ $output == *"no pushed refs or ref range to scan"* ]] || false
}

@test "an explicit bad range fails" {
    run bash -c "hk run pre-push --from-ref $BASE --to-ref nope </dev/null 2>&1"
    [ "$status" -ne 0 ]
}

@test "an explicit range is scanned" {
    add_secret
    remove_secret
    run bash -c "hk run pre-push --from-ref $BASE --to-ref HEAD </dev/null 2>&1"
    [[ $output == *"leaks found: 1"* ]] || false
}

@test "deleting a ref passes" {
    run bash -c "echo '(delete) $ZERO refs/heads/b $BASE' | hk run pre-push --from-hook origin url 2>&1"
    [ "$status" -eq 0 ]
}

@test "hk check still scans the working tree" {
    run hk check --all
    [ "$status" -eq 0 ]
    [[ $output == *"betterleaks fs"* ]] || false
    add_secret
    run hk check --all
    [ "$status" -ne 0 ]
}

@test "a low-confidence placeholder passes both scans" {
    echo 'password = "s3cret"' >config.toml
    commit placeholder
    run hk check --all
    [ "$status" -eq 0 ]
    run pre_push "$BASE"
    [ "$status" -eq 0 ]
}

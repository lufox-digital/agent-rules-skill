#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: Lufox Digital GmbH
# Regression test: a scoped AGENTS.md names an environment file only if the
# project ships that file (#197). Covers every scope type that has the line.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_DIR="$(dirname "$SCRIPT_DIR")"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fail() { echo "❌ FAIL: $1"; exit 1; }
pass() { echo "✅ PASS: $1"; }

# scope_dir <name>: Go code is scoped by internal/, the other kinds by src/
scope_dir() {
    case "$1" in
        *-go) echo internal ;;
        *) echo src ;;
    esac
}

# project <name> <manifest file> <manifest content> <source extension>
project() {
    local name="$1" manifest="$2" content="$3" extension="$4" dir scope i
    dir="$WORK/$name"
    scope=$(scope_dir "$name")
    mkdir -p "$dir/$scope"
    printf '%s\n' "$content" > "$dir/$manifest"
    for i in 1 2 3 4 5 6; do
        printf '\n' > "$dir/$scope/module$i.$extension"
    done
    git -C "$dir" init -q
}

# line <name>: the environment line of the generated scoped AGENTS.md
line() {
    local name="$1" scoped
    scoped="$WORK/$name/$(scope_dir "$name")/AGENTS.md"
    bash "$SCRIPTS_DIR/generate-agents.sh" "$WORK/$name" --no-symlinks --force >/dev/null 2>&1 \
        || fail "generate-agents.sh failed for '$name'"
    [[ -f "$scoped" ]] || fail "'$name' got no scoped AGENTS.md"
    grep -E '^- Environment[^:]*: See ' "$scoped" || true
}

# expect <name> <wanted line, empty for none>
expect() {
    local name="$1" wanted="$2" got
    got=$(line "$name")
    [[ "$got" == "$wanted" ]] || fail "'$name': expected '$wanted', got '$got'"
}

PYPROJECT='[project]
name = "sample-ledger"
version = "0.1.0"
requires-python = ">=3.12"'
UV_PYPROJECT="$PYPROJECT

[tool.uv]
package = true"
PACKAGE='{"name": "sample", "version": "1.0.0", "devDependencies": {"typescript": "^5.0.0"}}'
REACT='{"name": "sample", "version": "1.0.0", "dependencies": {"react": "^19.0.0"}, "devDependencies": {"typescript": "^5.0.0"}}'
COMPOSER='{"name": "acme/sample", "require": {"php": "^8.3"}}'
GOMOD='module example.org/sample

go 1.24'

fixtures() {
    local prefix="$1"
    project "$prefix-python" pyproject.toml "$PYPROJECT" py
    project "$prefix-uv" pyproject.toml "$UV_PYPROJECT" py
    project "$prefix-node" package.json "$PACKAGE" ts
    project "$prefix-react" package.json "$REACT" tsx
    project "$prefix-php" composer.json "$COMPOSER" php
    project "$prefix-go" go.mod "$GOMOD" go
}
KINDS="python uv node react php go"

fixtures without
for kind in $KINDS; do
    expect "without-$kind" ""
done
pass "no environment line without an environment file"

fixtures example
for kind in $KINDS; do
    printf 'EXAMPLE_MODE=fixture\n' > "$WORK/example-$kind/.env.example"
    got=$(line "example-$kind")
    case "$got" in
        "- Environment"*": "*".env.example"*) ;;
        *) fail "'example-$kind': expected a pointer to .env.example, got '$got'" ;;
    esac
    case "$got" in
        *" or "*) fail "'example-$kind': names a second file that does not exist: '$got'" ;;
    esac
done
pass "the root .env.example is named when it exists"

project nested pyproject.toml "$PYPROJECT" py
printf 'A=1\n' > "$WORK/nested/.env.example"
printf 'A=1\n' > "$WORK/nested/src/.env.sample"
expect nested "- Environment variables: See src/.env.sample"
pass "the file of the scope comes before the file of the project root"

project two-go go.mod "$GOMOD" go
mkdir "$WORK/two-go/pkg"
cp "$WORK/two-go/internal"/*.go "$WORK/two-go/pkg/"
printf 'A=1\n' > "$WORK/two-go/internal/.env.sample"
expect two-go "- Environment variables: See internal/.env.sample"
[[ -f "$WORK/two-go/pkg/AGENTS.md" ]] || fail "'two-go' got no pkg/AGENTS.md"
if grep -q 'Environment variables' "$WORK/two-go/pkg/AGENTS.md"; then
    fail "pkg/AGENTS.md names the environment file of internal/"
fi
pass "a scope does not inherit the file of the scope before it"

project private pyproject.toml "$PYPROJECT" py
printf 'TOKEN=x\n' > "$WORK/private/.env"
expect private ""
pass "an untracked .env is not named"

git -C "$WORK/private" add -f .env
expect private "- Environment variables: See .env"
pass "a tracked .env is named"

mkdir "$WORK/sample-only"
printf 'A=1\n' > "$WORK/sample-only/.env.sample"
got=$(cd "$WORK/sample-only" && bash "$SCRIPTS_DIR/detect-heuristics.sh" .)
case "$got" in
    *.env.example*) fail "detect-heuristics.sh names .env.example, only .env.sample exists" ;;
    *.env.sample*) pass "detect-heuristics.sh names the sample file that exists" ;;
    *) fail "detect-heuristics.sh prints no row for .env.sample: '$got'" ;;
esac

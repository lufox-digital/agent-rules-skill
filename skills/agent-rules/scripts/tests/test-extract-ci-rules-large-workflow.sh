#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: Lufox Digital GmbH
# extract-ci-rules.sh finds the quality gates of a CI file that is larger than
# a pipe buffer (64 KiB). With a pipe into grep -q under pipefail, the writer
# dies of SIGPIPE after an early match, and the gate is left out.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EXTRACT="$(dirname "$SCRIPT_DIR")/extract-ci-rules.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fail() { echo "❌ FAIL: $1"; exit 1; }
pass() { echo "✅ PASS: $1"; }

FILLER=$(for ((i = 0; i < 20000; i++)); do echo "# filler line behind the entries"; done)

mkdir -p "$WORK/github/.github/workflows" "$WORK/gitlab"
printf 'name: CI\non: push\njobs:\n  a:\n    steps:\n      - run: phpunit\n      - run: go vet ./...\n%s\n' "$FILLER" \
    > "$WORK/github/.github/workflows/ci.yml"
printf 'stages:\n  - test\nunit:\n  script:\n    - phpunit\n    - go test ./...\n%s\n' "$FILLER" > "$WORK/gitlab/.gitlab-ci.yml"

for case in "github phpunit go-vet" "gitlab phpunit go-test"; do
    read -r platform gates <<<"$case"
    git -C "$WORK/$platform" init -q
    out=$(bash "$EXTRACT" "$WORK/$platform" 2>&1) || fail "$platform: exit status $?, output: $out"
    for gate in $gates; do
        [[ "$out" == *"\"$gate\""* ]] || fail "$platform: $gate is missing in: $out"
    done
    pass "$platform: the gates of a large CI file are reported"
done

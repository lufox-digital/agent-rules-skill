#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: Lufox Digital GmbH
#
# The "Key Decisions" section of a generated AGENTS.md says when to read the
# decision records, and only in a repository that has some.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
GENERATE="$ROOT/skills/agent-rules/scripts/generate-agents.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
while read -r var; do unset "$var"; done < <(git rev-parse --local-env-vars)
fail=0
check() { # check <description> <expected count> <fixed string> <file>
    local description="$1" expected="$2" text="$3" file="$4" count
    count=$(grep -cF -- "$text" "$file" || true)
    if [[ "$count" == "$expected" ]]; then
        echo "ok: $description"
    else
        echo "FAIL: $description: expected $expected, found $count"
        fail=1
    fi
}
repository() { # repository <name>
    local name="$1"
    mkdir -p "$work/$name"
    git -C "$work/$name" init -q
    printf '{"name": "vendor/%s", "require": {"php": "^8.3"}}\n' "$name" >"$work/$name/composer.json"
}
RULE='Before you propose a change of behaviour or report that something is missing, search these records'
LATER='It names each older record whose consequence it changes, and a test checks that consequence.'
ROW='A new record adds its row to the index of its directory (README.md, or Index.rst in a TYPO3 manual) in the same commit.'

repository with-records
mkdir -p "$work/with-records/docs/adr"
printf '# ADR-001: Keep the trailing slash\n\n**Status:** Accepted\n\n## Context\n\nIndexed URLs end with a slash.\n\n## Decision\n\nKeep it.\n' \
    >"$work/with-records/docs/adr/ADR-001-keep-the-trailing-slash.md"
bash "$GENERATE" "$work/with-records" >/dev/null
check "the record is listed" 1 '(docs/adr/ADR-001-keep-the-trailing-slash.md)' "$work/with-records/AGENTS.md"
check "the section says when to search the records" 1 "$RULE" "$work/with-records/AGENTS.md"
check "the section says what a new record names" 1 "$LATER" "$work/with-records/AGENTS.md"
check "the section asks for a row in the index" 1 "$ROW" "$work/with-records/AGENTS.md"

repository without-records
bash "$GENERATE" "$work/without-records" >/dev/null
check "no rule without records" 0 "$RULE" "$work/without-records/AGENTS.md"

exit "$fail"

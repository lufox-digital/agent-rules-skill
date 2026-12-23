#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: Lufox Digital GmbH
# verify-commands.sh reads the commands of a table from the column that the
# header names "Command", wherever it stands. The text of another column is no
# command.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_DIR="$(dirname "$SCRIPT_DIR")"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fail() { local why="$1"; echo "❌ FAIL: $why"; exit 1; }
pass() { local what="$1"; echo "✅ PASS: $what"; }

commands_of() { # commands_of <table as a printf format>: the commands found, one JSON list
    local table="$1"
    # shellcheck disable=SC2059  # the table is the format
    printf "# Fixture\n\n## Commands\n\n$table" > "$WORK/AGENTS.md"
    (cd "$WORK" && bash "$SCRIPTS_DIR/verify-commands.sh" . >/dev/null 2>&1)
    jq -c '.commands | keys' "$WORK/.agents/command-verification.json"
}

expect() { # expect <name> <JSON list> <table>
    local name="$1" want="$2" table="$3" got
    got="$(commands_of "$table")"
    [[ "$got" == "$want" ]] || fail "$name: expected $want, got $got"
    pass "$name"
}

# shellcheck disable=SC2016  # the backticks are Markdown
expect "the command column comes first" '["ls -la"]' \
    '| Command | Purpose |\n|---|---|\n| `ls -la` | test the listing |\n'
expect "the command column comes first, without backticks" '["ls -la"]' \
    '| Command | Purpose |\n|---|---|\n| ls -la | test the listing |\n'
expect "the command column comes second" '["ls -la"]' \
    '| Task | Command | ~Time |\n|---|---|---|\n| test the listing | ls -la | ~1s |\n'
expect "a table that names no command column uses the second" '["ls -la"]' \
    '| Task | Call |\n|---|---|\n| test the listing | ls -la |\n'
expect "each table has its own header" '["ls -a","ls -b"]' \
    '| Command | Purpose |\n|---|---|\n| ls -a | test one |\n\nText.\n\n| Task | Command |\n|---|---|\n| test two | ls -b |\n'

echo ""
echo "All command column tests passed."

#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: Lufox Digital GmbH
# With SMOKE_TEST=true, verify-commands.sh runs a harmless form of some
# commands: `make -n lint` for `make lint`, `--help` for phpunit. The result
# belongs to the documented command, which is what AGENTS.md names.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_DIR="$(dirname "$SCRIPT_DIR")"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fail() { local why="$1"; echo "❌ FAIL: $why"; exit 1; }
pass() { local what="$1"; echo "✅ PASS: $what"; }

mkdir -p "$WORK/vendor/bin"
printf 'lint:\n\t@echo linted > ran\nbroken: missing-file\n\t@true\n' > "$WORK/Makefile"
printf '#!/usr/bin/env bash\n[[ "$*" == --help ]]\n' > "$WORK/vendor/bin/phpunit"
chmod +x "$WORK/vendor/bin/phpunit"
cat > "$WORK/AGENTS.md" <<'AGENTS'
# Fixture

## Commands

| Command | Purpose |
|---------|---------|
| `make lint` | a target whose dry run succeeds |
| `make broken` | a target whose dry run fails |
| `vendor/bin/phpunit -c phpunit.xml` | a binary that is run with --help |
AGENTS

OUT="$(cd "$WORK" && SMOKE_TEST=true bash "$SCRIPTS_DIR/verify-commands.sh" . 2>&1)"
rc=$?
[[ $rc -eq 0 ]] || fail "verify-commands.sh exited $rc (output was: $OUT)"
pass "a make target and a vendor binary do not end the run"

[[ ! -e "$WORK/ran" ]] || fail "the make target was run instead of dry-run"
got="$(jq -c '.commands | map_values(.runs)' "$WORK/.agents/command-verification.json")"
want='{"make broken":false,"make lint":true,"vendor/bin/phpunit -c phpunit.xml":true}'
[[ "$(jq -cS . <<<"$got")" == "$want" ]] || fail "results are not stored under the documented commands: $got"
pass "each result is stored under the documented command, and nothing else is"

echo ""
echo "All smoke-test result tests passed."

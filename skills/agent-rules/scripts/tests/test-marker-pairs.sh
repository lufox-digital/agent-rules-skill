#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: Lufox Digital GmbH
# generate-agents.sh writes AGENTS-GENERATED markers in pairs, also when a
# section between them is empty and dropped, so that --update accepts its own
# output and replaces nothing but the text inside a pair.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_DIR="$(dirname "$SCRIPT_DIR")"
GENERATE="$SCRIPTS_DIR/generate-agents.sh"
TEMPLATE_DIR="$(dirname "$SCRIPTS_DIR")/assets"
# shellcheck source=/dev/null
source "$SCRIPTS_DIR/lib/template.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fail() { echo "❌ FAIL: $1"; exit 1; }
pass() { echo "✅ PASS: $1"; }

# --- Test 1: every template without a single value keeps its markers paired
# shellcheck disable=SC2034  # read through a nameref
declare -A none=([TIMESTAMP]=2026-01-01)
count=0
for template in "$TEMPLATE_DIR"/root-*.md "$TEMPLATE_DIR"/scoped/*.md; do
    render_template "$template" "$WORK/out.md" none
    has_generated_markers "$WORK/out.md" || fail "${template#"$TEMPLATE_DIR"/}: markers without a partner"
    count=$((count + 1))
done
[[ "$count" -gt 20 ]] || fail "only $count templates were found"
pass "$count templates render with paired markers"

# A pair goes with its heading; one that holds only a value stays, so that a
# later --update can fill it.
render_template "$TEMPLATE_DIR/scoped/github-actions.md" "$WORK/out.md" none
grep -q 'golden-samples' "$WORK/out.md" && fail "a dropped section left its pair behind"
render_template "$TEMPLATE_DIR/root-thin.md" "$WORK/out.md" none
grep -q 'repo-settings' "$WORK/out.md" && fail "a dropped section left the pair inside it behind"
for style in thin verbose; do
    render_template "$TEMPLATE_DIR/root-$style.md" "$WORK/out.md" none
    grep -q 'START module-boundaries' "$WORK/out.md" || fail "root-$style.md lost a pair that had no heading of its own"
done
# shellcheck disable=SC2034  # read through a nameref
declare -A boundaries=([TIMESTAMP]=2026-01-01 [MODULE_BOUNDARIES]=$'## Module Boundaries\n- new rule')
update_generated_sections "$TEMPLATE_DIR/root-verbose.md" "$WORK/out.md" "$WORK/out.md" boundaries
grep -qx -- '- new rule' "$WORK/out.md" || fail "--update did not fill the empty pair"
pass "only the pairs of dropped sections are removed"

# A Go module with a workflow, whose scoped file has empty sections.
make_fixture() {
    local fx="$1"
    mkdir -p "$fx/.github/workflows"
    printf 'module example.com/fixture\n\ngo 1.22\n' > "$fx/go.mod"
    printf 'package main\n' > "$fx/main.go"
    printf 'name: ci\non: push\njobs:\n  a:\n    runs-on: ubuntu-latest\n    steps: []\n' > "$fx/.github/workflows/ci.yml"
    git -C "$fx" init -q
    git -C "$fx" -c user.email=t@t.t -c user.name=t add -A
    git -C "$fx" -c user.email=t@t.t -c user.name=t commit -qm init
}
SCOPED=.github/workflows/AGENTS.md

# --- Test 2: --update accepts what the generator wrote, and changes nothing
for style in thin verbose; do
    FX="$WORK/fresh-$style"
    make_fixture "$FX"
    bash "$GENERATE" "$FX" --style="$style" >/dev/null 2>&1 || fail "generate-agents.sh errored"
    [[ -f "$FX/$SCOPED" ]] || fail "the fixture has no workflow scope"
    cp "$FX/AGENTS.md" "$WORK/root.md"
    cp "$FX/$SCOPED" "$WORK/scoped.md"
    bash "$GENERATE" "$FX" --style="$style" --update >/dev/null 2>&1 || fail "--update refused a freshly generated project ($style)"
    cmp -s "$WORK/root.md" "$FX/AGENTS.md" || fail "--update changed a fresh AGENTS.md ($style)"
    cmp -s "$WORK/scoped.md" "$FX/$SCOPED" || fail "--update changed a fresh $SCOPED ($style)"
done
pass "--update accepts a freshly generated project and changes nothing"

# --- Test 3: a section the template leaves empty does not touch the text after it
FX="$WORK/own-text"
make_fixture "$FX"
cat > "$FX/$SCOPED" <<'EOF'
# Workflows

<!-- AGENTS-GENERATED:START golden-samples -->
## Golden Samples (follow these patterns)
old
<!-- AGENTS-GENERATED:END golden-samples -->

## My own rules
keep me

<!-- AGENTS-GENERATED:START help -->
## When stuck
old
<!-- AGENTS-GENERATED:END help -->
EOF
bash "$GENERATE" "$FX" --update >/dev/null 2>&1 || fail "--update errored"
grep -qx 'keep me' "$FX/$SCOPED" || fail "--update deleted text between two pairs"
[[ "$(grep -c 'START help' "$FX/$SCOPED")" -eq 1 ]] || fail "--update copied a foreign section into a pair"
pass "text between two pairs stays when the template has an empty section"

# --- Test 4: backslashes in a section survive the update
printf '%s\n' '<!-- AGENTS-GENERATED:START one -->' '## One' '{{VALUE}}' '<!-- AGENTS-GENERATED:END one -->' > "$WORK/template.md"
printf '%s\n' '<!-- AGENTS-GENERATED:START one -->' 'old' '<!-- AGENTS-GENERATED:END one -->' > "$WORK/file.md"
# shellcheck disable=SC2034  # read through a nameref
declare -A values=([VALUE]='Vendor\ExtKey\name \d \t|')
update_generated_sections "$WORK/template.md" "$WORK/file.md" "$WORK/file.md" values
grep -qxF 'Vendor\ExtKey\name \d \t|' "$WORK/file.md" || fail "the update changed backslashes: $(cat "$WORK/file.md")"
pass "backslashes in a section are kept"

echo ""
echo "All marker pair tests passed."

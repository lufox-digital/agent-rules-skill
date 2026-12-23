#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: Lufox Digital GmbH
# generate-agents.sh --update replaces only the text between
# AGENTS-GENERATED markers. In an existing AGENTS.md without them, or with a
# START that its END does not close, that would delete what its author wrote.
# The run is refused before the first write, for the root file and every scoped
# one that the generator would write.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GENERATE="$(dirname "$SCRIPT_DIR")/generate-agents.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fail() { echo "❌ FAIL: $1"; exit 1; }
pass() { echo "✅ PASS: $1"; }

# A Go module with the two scopes internal/ and cmd/.
make_fixture() {
    local fx="$1" dir i
    mkdir -p "$fx/internal/foo" "$fx/cmd/app"
    printf 'module example.com/fixture\n\ngo 1.22\n' > "$fx/go.mod"
    for dir in internal/foo cmd/app; do
        for i in $(seq 1 13); do
            printf 'package p\n\nfunc F%d() {}\n' "$i" > "$fx/$dir/f$i.go"
        done
    done
    git -C "$fx" init -q
    git -C "$fx" -c user.email=t@t.t -c user.name=t add -A
    git -C "$fx" -c user.email=t@t.t -c user.name=t commit -qm init
    bash "$GENERATE" "$fx" >/dev/null 2>&1 || fail "generate-agents.sh errored"
    [[ -f "$fx/internal/AGENTS.md" && -f "$fx/cmd/AGENTS.md" ]] || fail "the fixture has no two scopes"
}
# Content or link target of every file outside .git.
snapshot() {
    (cd "$1" && find . -path ./.git -prune -o \( -type f -o -type l \) -print | sort | while IFS= read -r file; do
        if [[ -L "$file" ]]; then echo "$file -> $(readlink "$file")"; else echo "$file $(cksum < "$file")"; fi
    done)
}
# refused FIXTURE [OPTION...]: exit code not 0, nothing changed; stderr in ERR.
refused() {
    local fx="$1" before
    shift
    before="$(snapshot "$fx")"
    [[ -n "$before" ]] || fail "the snapshot is empty"
    ERR="$(bash "$GENERATE" "$fx" --update "$@" 2>&1 >/dev/null)" && fail "--update $* exited 0"
    [[ "$(snapshot "$fx")" = "$before" ]] || fail "a refused --update $* changed the project"
}

# --- Test 1: an unmarked root file
FX="$WORK/root"
make_fixture "$FX"
printf '# My rules\n\nkeep me\n' > "$FX/AGENTS.md"
echo stale >> "$FX/internal/AGENTS.md"
rm "$FX/GEMINI.md"
refused "$FX"
grep -qE '^ +AGENTS\.md$' <<<"$ERR" || fail "the message does not name AGENTS.md: $ERR"
grep -q 'internal/AGENTS.md' <<<"$ERR" && fail "the message names a file that has markers: $ERR"
grep -qF '<!-- AGENTS-GENERATED:START <section> -->' <<<"$ERR" || fail "the message does not show the marker: $ERR"
grep -q -- '--update --force' <<<"$ERR" || fail "the message does not name the way to render anew: $ERR"
pass "an unmarked root file stops --update before any write"

# --- Test 2: unmarked scoped files are found before the root file is written
FX="$WORK/scoped"
make_fixture "$FX"
printf 'mine\n' > "$FX/cmd/AGENTS.md"
printf 'mine too\n' > "$FX/internal/AGENTS.md"
refused "$FX"
grep -qE '^ +cmd/AGENTS\.md$' <<<"$ERR" || fail "the message does not name cmd/AGENTS.md: $ERR"
grep -qE '^ +internal/AGENTS\.md$' <<<"$ERR" || fail "the message does not name internal/AGENTS.md: $ERR"
pass "every unmarked scoped file is named, and nothing is written"

# --- Test 3: --dry-run and --json refuse as the real run does
refused "$FX" --dry-run
refused "$FX" --json
[[ -z "$(bash "$GENERATE" "$FX" --update --json 2>/dev/null)" ]] || fail "a refused run printed a manifest"
pass "--dry-run and --json are refused too"

# --- Test 4: GENERATED markers count as none, and the message says so
FX="$WORK/wrong-marker"
make_fixture "$FX"
sed -i.bak 's/AGENTS-GENERATED:/GENERATED:/' "$FX/AGENTS.md" && rm "$FX/AGENTS.md.bak"
refused "$FX"
grep -qE '^ +AGENTS\.md \(has GENERATED: markers; the name is AGENTS-GENERATED:\)$' <<<"$ERR" \
    || fail "the message does not explain the marker name: $ERR"
pass "a file with GENERATED markers is refused with a hint"

# --- Test 5: a symlink to an unmarked file counts, a dangling one does not
FX="$WORK/links"
make_fixture "$FX"
printf 'shared rules\n' > "$WORK/shared.md"
rm "$FX/AGENTS.md" && ln -s ../shared.md "$FX/AGENTS.md"
refused "$FX"
rm "$FX/AGENTS.md" && ln -s ../nowhere.md "$FX/AGENTS.md"
bash "$GENERATE" "$FX" --update >/dev/null 2>&1 || fail "a dangling link stopped --update"
pass "a link is judged by the content it shows"

# --- Test 6: an empty file has nothing to lose
FX="$WORK/empty"
make_fixture "$FX"
: > "$FX/AGENTS.md"
bash "$GENERATE" "$FX" --update >/dev/null 2>&1 || fail "an empty AGENTS.md stopped --update"
grep -q 'AGENTS-GENERATED:START' "$FX/AGENTS.md" || fail "an empty AGENTS.md was not rendered"
pass "an empty AGENTS.md is rendered"

# --- Test 7: --update --force renders the unmarked file anew and still keeps
# the text outside the markers of the others
FX="$WORK/force"
make_fixture "$FX"
printf 'mine\n' > "$FX/cmd/AGENTS.md"
printf '\n## Own section\n\nkeep me\n' >> "$FX/AGENTS.md"
bash "$GENERATE" "$FX" --update --force >/dev/null 2>&1 || fail "--update --force errored"
grep -q 'AGENTS-GENERATED:START' "$FX/cmd/AGENTS.md" || fail "--update --force did not render the unmarked file"
grep -qx 'keep me' "$FX/AGENTS.md" || fail "--update --force lost text outside the markers"
pass "--update --force renders only the unmarked files anew"

# --- Test 8: marked files are updated, text outside the markers stays
FX="$WORK/marked"
make_fixture "$FX"
printf '\n## Own section\n\nkeep me\n' >> "$FX/AGENTS.md"
bash "$GENERATE" "$FX" --update >/dev/null 2>&1 || fail "--update errored on marked files"
grep -qx 'keep me' "$FX/AGENTS.md" || fail "--update lost text outside the markers"
pass "marked files are updated"

# --- Test 9: a START without its END, which would swallow the text after it
FX="$WORK/pairs"
make_fixture "$FX"
cp "$FX/AGENTS.md" "$WORK/good.md"
for broken in '/AGENTS-GENERATED:END commands/d' 's/AGENTS-GENERATED:END commands/AGENTS-GENERATED:END setup/' '/AGENTS-GENERATED:START commands/d' '/AGENTS-GENERATED:END scope-index/d'; do
    sed "$broken" "$WORK/good.md" > "$FX/AGENTS.md"
    printf '\nkeep me\n' >> "$FX/AGENTS.md"
    refused "$FX"
    grep -qE '^ +AGENTS\.md \(a START marker and its END marker do not match\)$' <<<"$ERR" \
        || fail "the message does not explain the pair ($broken): $ERR"
done
bash "$GENERATE" "$FX" --update --force >/dev/null 2>&1 || fail "--update --force errored"
grep -q '<!-- AGENTS-GENERATED:END commands -->' "$FX/AGENTS.md" || fail "--update --force did not render the file anew"
pass "a file whose markers do not pair is refused"

# --- Test 10: markers quoted in a sentence are text, not markers
FX="$WORK/prose"
make_fixture "$FX"
cat >> "$FX/AGENTS.md" <<'EOF'

Wrap commands in `<!-- AGENTS-GENERATED:START commands -->` and close them.

keep me
EOF
bash "$GENERATE" "$FX" --update >/dev/null 2>&1 || fail "a quoted marker stopped --update"
grep -qx 'keep me' "$FX/AGENTS.md" || fail "--update deleted the text after a quoted marker"
pass "a quoted marker does not start a section"

# --- Test 11: a file the generator never writes does not stop the run
FX="$WORK/existing"
make_fixture "$FX"
mkdir -p "$FX/legacy dir"
printf 'own rules\n' > "$FX/legacy dir/AGENTS.md"
bash "$GENERATE" "$FX" --update >/dev/null 2>&1 || fail "a file in a directory without a template stopped --update"
[[ "$(cat "$FX/legacy dir/AGENTS.md")" = "own rules" ]] || fail "--update changed a file it has no template for"
pass "a file without a template is neither checked nor written"

# --- Test 12: an unreadable file is reported as such
if [[ "$(id -u)" -ne 0 ]]; then
    FX="$WORK/unreadable"
    make_fixture "$FX"
    chmod 000 "$FX/internal/AGENTS.md"
    ERR="$(bash "$GENERATE" "$FX" --update 2>&1 >/dev/null)" && fail "an unreadable file did not stop --update"
    chmod 644 "$FX/internal/AGENTS.md"
    grep -qE '^ +internal/AGENTS\.md \(cannot be read\)$' <<<"$ERR" || fail "the message does not say that the file cannot be read: $ERR"
    pass "an unreadable file is reported as unreadable"
fi

echo ""
echo "All --update refusal tests passed."

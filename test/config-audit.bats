#!/usr/bin/env bats
#
# config-audit: the read-only audit's detection logic.
#
# These tests are about what the audit SEES, not what it changes — the script
# writes nothing, so every case here is safe to assert against a live fixture.
# The cases that earn their keep are the ones where the obvious implementation
# is wrong: grep-based key detection, `[ -L ]` symlink detection, and yq's `//`
# collapsing false into absent.

load helpers/setup

setup() {
    require_tools yq
}

teardown() {
    bdt_teardown
}

# audit [args...] — run the audit in the fixture, no network probe.
audit() {
    run bash -c "cd '$PROJECT' && '$CONFIG_AUDIT' --no-network $*"
}

# ver_lt_bd <v> — true when the bd on PATH is older than <v>.
ver_lt_bd() {
    eval "$(sed -n '/^ver_lt() {/,/^}/p' "$CONFIG_AUDIT")"
    ver_lt "$(bd version | awk '{print $3; exit}')" "$1"
}

# finding <id> — the reported line for one check id (empty if not reported).
finding() { printf '%s\n' "$output" | grep -E "^\[[A-Z ]+\] +$1 " || true; }

# status_of <id> — just the status word for one check id.
status_of() {
    printf '%s\n' "$output" \
        | sed -n "s/^\[\([A-Z]*\) *\] *$1 .*/\1/p" | head -1
}

# --- key presence: the case the old grep recipe got wrong --------------------

@test "config-audit: sees a live flat key, not bd's commented-out example" {
    make_project
    # bd's stock config.yaml carries `#   git-push: false` as commented
    # documentation. The skill's old recipe, grep -nE '(^|[[:space:]])git-push:',
    # matches THAT line and misses a live `backup.git-push:` (whose leaf is
    # preceded by '.'), so it inspected comments and scored them as the setting.
    grep -qE '^#.*git-push:' "$PROJECT/.beads/config.yaml"   # the decoy is present

    append_config_line 'backup.git-push: false'
    audit
    [ "$(status_of 'config.backup.git-push')" = "OK" ]

    # And with only the decoy, the key must read as ABSENT rather than as set.
    grep -v '^backup\.git-push:' "$PROJECT/.beads/config.yaml" > "$PROJECT/.beads/c.tmp"
    mv -f "$PROJECT/.beads/c.tmp" "$PROJECT/.beads/config.yaml"
    audit
    [ "$(status_of 'config.backup.git-push')" = "FAIL" ]
    [[ "$(finding 'config.backup.git-push')" == *"not set"* ]]
}

@test "config-audit: distinguishes absent from false (yq // would not)" {
    make_project
    # `."export.auto" // "default"` returns "default" for a key that is present
    # and set to false, because // treats false as empty. The whole "an unset key
    # is an inherited answer, not a stated one" rule depends on telling these
    # apart, so presence must come from has().
    audit
    [ "$(status_of 'config.export.auto')" = "FAIL" ]
    [[ "$(finding 'config.export.auto')" == *"not set"* ]]

    append_config_line 'export.auto: false'
    audit
    [ "$(status_of 'config.export.auto')" = "OK" ]
    [[ "$(finding 'config.export.auto')" == *"false"* ]]
}

@test "config-audit: flags a wrong value distinctly from an absent one" {
    make_project
    append_config_line 'export.auto: true'
    audit
    [ "$(status_of 'config.export.auto')" = "FAIL" ]
    [[ "$(finding 'config.export.auto')" == *"want false"* ]]
    [[ "$(finding 'config.export.auto')" != *"not set"* ]]
}

# --- the flat/nested ambiguity ----------------------------------------------

@test "config-audit: detects a key present as BOTH flat and nested" {
    make_project
    # bd writes a setting either as a flat dotted key or as a child of a nested
    # block depending on what is already in the file, and can leave both at
    # conflicting values. `bd config get` returns only the flat one and looks
    # fine. To YAML these are different keys, so has() on each is exact.
    append_config_line 'dolt.auto-push: false'
    append_config_line 'dolt:'
    printf '    auto-push: true\n' >> "$PROJECT/.beads/config.yaml"

    audit
    [ "$(status_of 'config.dolt.auto-push')" = "FAIL" ]
    [[ "$(finding 'config.dolt.auto-push')" == *"AMBIGUOUS"* ]]
}

@test "config-audit: a nested-only key is read, not reported missing" {
    make_project
    # A project lands in the nested-only form by following the audit's own
    # SSH->HTTPS remote repair: `bd dolt remote remove` comments the flat line
    # out, so bd's next write has no flat line to reuse.
    append_config_line 'dolt:'
    printf '    auto-push: false\n' >> "$PROJECT/.beads/config.yaml"

    audit
    [ "$(status_of 'config.dolt.auto-push')" = "OK" ]
    [[ "$(finding 'config.dolt.auto-push')" == *"nested"* ]]
}

# --- AGENTS.md symlink detection --------------------------------------------

@test "config-audit: detects a symlinked AGENTS.md the way Windows requires" {
    make_project
    printf '# Project\n' > "$PROJECT/CLAUDE.md"
    rm -f "$PROJECT/AGENTS.md"          # bd init writes its own
    ln -s CLAUDE.md "$PROJECT/AGENTS.md"
    git -C "$PROJECT" add CLAUDE.md AGENTS.md
    [ "$(git -C "$PROJECT" ls-files -s AGENTS.md | awk '{print $1}')" = 120000 ]

    audit
    [[ "$(finding 'agents.kind')" == *"symlink"* ]]
    # Nothing to opt out of when there is only one file.
    [ "$(status_of 'agents.optout')" = "OK" ]
}

@test "config-audit: symlink check survives a checkout without core.symlinks" {
    make_project
    printf '# Project\n' > "$PROJECT/CLAUDE.md"
    rm -f "$PROJECT/AGENTS.md"          # bd init writes its own
    ln -s CLAUDE.md "$PROJECT/AGENTS.md"
    git -C "$PROJECT" add CLAUDE.md AGENTS.md

    # Reproduce what Windows produces without core.symlinks=true: the index still
    # records mode 120000, but the working tree holds a REGULAR FILE whose
    # contents are the target path. `[ -L ]` is false here; `git ls-files -s` is
    # not. Without this, the audit takes the "two independent files" branch and
    # calls for an opt-out comment whose own text is a lie.
    rm "$PROJECT/AGENTS.md"
    printf 'CLAUDE.md' > "$PROJECT/AGENTS.md"
    [ ! -L "$PROJECT/AGENTS.md" ]
    [ "$(git -C "$PROJECT" ls-files -s AGENTS.md | awk '{print $1}')" = 120000 ]

    audit
    [[ "$(finding 'agents.kind')" == *"symlink"* ]]
}

@test "config-audit: flags the false opt-out comment on a symlinked pair" {
    make_project
    # The mistake the skill records making twice before it added the check: the
    # comment says "this file is bd's generated primer, CLAUDE.md is hand-
    # written", which is false when they are one file.
    printf '# Project\n\n<!-- bd-doctor-divergence: ok -->\n' > "$PROJECT/CLAUDE.md"
    rm -f "$PROJECT/AGENTS.md"          # bd init writes its own
    ln -s CLAUDE.md "$PROJECT/AGENTS.md"
    git -C "$PROJECT" add CLAUDE.md AGENTS.md

    audit
    [ "$(status_of 'agents.optout')" = "FAIL" ]
    [[ "$(finding 'agents.optout')" == *"only one file"* ]]
}

@test "config-audit: wants the opt-out on a genuine pair of files" {
    make_project
    printf '# Project\n' > "$PROJECT/CLAUDE.md"
    printf '# Agents\n' > "$PROJECT/AGENTS.md"
    git -C "$PROJECT" add CLAUDE.md AGENTS.md

    audit
    [[ "$(finding 'agents.kind')" == *"independent"* ]]
    [ "$(status_of 'agents.optout')" = "FAIL" ]
    # The preferred fix is one file, linked in the safe direction.
    [ "$(status_of 'agents.symlink')" = "INFO" ]
    [[ "$(finding 'agents.symlink')" == *"ln -s CLAUDE.md AGENTS.md"* ]]
}

# --- pre-marker residue ------------------------------------------------------

@test "config-audit: reports retracted guidance above the BEGIN marker" {
    make_project
    printf '# Project\n' > "$PROJECT/CLAUDE.md"
    # Regeneration rebuilds content[:begin] + fresh section + content[end:], so
    # everything above BEGIN survives verbatim and a refresh never reaches it.
    cat > "$PROJECT/AGENTS.md" <<'EOF'
# Agents

**MANDATORY WORKFLOW:**
   git pull --rebase

<!-- BEGIN BEADS INTEGRATION v:3 profile:full hash:abc -->
managed
<!-- END BEADS INTEGRATION -->
<!-- bd-doctor-divergence: ok -->
EOF
    git -C "$PROJECT" add CLAUDE.md AGENTS.md

    audit
    [ "$(status_of 'agents.residue')" = "WARN" ]
    [[ "$(finding 'agents.residue')" == *"rebase"* ]]
    [[ "$(finding 'agents.residue')" == *"3:"* ]]   # reported with line numbers
}

@test "config-audit: a bare BEGIN marker is flagged as the pre-versioned format" {
    make_project
    printf '# Project\n' > "$PROJECT/CLAUDE.md"
    cat > "$PROJECT/AGENTS.md" <<'EOF'
<!-- BEGIN BEADS INTEGRATION -->
managed
<!-- END BEADS INTEGRATION -->
<!-- bd-doctor-divergence: ok -->
EOF
    git -C "$PROJECT" add CLAUDE.md AGENTS.md

    audit
    [ "$(status_of 'agents.block')" = "FAIL" ]
    [[ "$(finding 'agents.block')" == *"pre-versioned"* ]]
}

# --- the memory note ---------------------------------------------------------

@test "config-audit: wants the memory note outside bd's managed block" {
    make_project
    cat > "$PROJECT/CLAUDE.md" <<'EOF'
# Project
<!-- BEGIN BEADS INTEGRATION v:3 profile:full hash:abc -->
## Memory: beads vs. Claude Code auto-memory
inside the block, so it is regenerated away
<!-- END BEADS INTEGRATION -->
EOF
    git -C "$PROJECT" add CLAUDE.md
    audit
    [ "$(status_of 'claudemd.memory-note')" = "WARN" ]   # not FAIL: --apply must never act on it (ec1c542)
    [[ "$(finding 'claudemd.memory-note')" == *"INSIDE"* ]]

    cat > "$PROJECT/CLAUDE.md" <<'EOF'
# Project
<!-- BEGIN BEADS INTEGRATION v:3 profile:full hash:abc -->
managed
<!-- END BEADS INTEGRATION -->

## Memory: beads vs. Claude Code auto-memory
outside, where it survives
EOF
    audit
    [ "$(status_of 'claudemd.memory-note')" = "OK" ]
}

# --- line endings ------------------------------------------------------------

@test "config-audit: reports CRLF in config.yaml" {
    make_project
    audit
    [ "$(status_of 'config.line-endings')" = "OK" ]

    # yq parses a CRLF file correctly and does not leave \r inside values, but it
    # rewrites the lines it touches as LF while passing comments through with
    # their CRs — leaving a mixed-ending file. Normalize before editing.
    sed 's/$/\r/' "$PROJECT/.beads/config.yaml" > "$PROJECT/.beads/c.tmp"
    mv -f "$PROJECT/.beads/c.tmp" "$PROJECT/.beads/config.yaml"
    audit
    [ "$(status_of 'config.line-endings')" = "FAIL" ]
}

# --- guards ------------------------------------------------------------------

@test "config-audit: refuses a yq that is not mikefarah/yq" {
    make_project
    # `apt install yq` gives kislyuk/yq, a Python jq wrapper with an entirely
    # different CLI. It must fail loudly rather than silently misparse.
    local fake; fake="$(mktemp -d "$BD_TESTS_BASE/bdt-fakebin.XXXXXX")"
    printf '#!/bin/sh\necho "yq 3.4.3"\n' > "$fake/yq"
    chmod +x "$fake/yq"

    run bash -c "cd '$PROJECT' && PATH='$fake:$PATH' '$CONFIG_AUDIT' --no-network"
    safe_rm "$fake"
    [ "$status" -eq 3 ]
    [[ "$output" == *"mikefarah"* ]]
}

@test "config-audit: refuses to run outside a beads project" {
    local bare; bare="$(mktemp -d "$BD_TESTS_BASE/bdt-nobeads.XXXXXX")"
    git init -q "$bare"
    run bash -c "cd '$bare' && '$CONFIG_AUDIT' --no-network"
    safe_rm "$bare"
    [ "$status" -eq 3 ]
}

@test "config-audit: rejects an unknown argument rather than ignoring it" {
    make_project
    run bash -c "cd '$PROJECT' && '$CONFIG_AUDIT' --appply"
    [ "$status" -eq 3 ]
    [[ "$output" == *"unknown argument"* ]]
}

# --- contract ----------------------------------------------------------------

@test "config-audit: changes nothing (read-only contract)" {
    make_project --ready
    local before_cfg before_meta before_git
    before_cfg="$(cksum < "$PROJECT/.beads/config.yaml")"
    before_meta="$(cksum < "$PROJECT/.beads/metadata.json")"
    before_git="$(git -C "$PROJECT" status --short)"

    audit
    [ "$status" -le 2 ]                       # a report, not a crash
    [ "$(cksum < "$PROJECT/.beads/config.yaml")" = "$before_cfg" ]
    [ "$(cksum < "$PROJECT/.beads/metadata.json")" = "$before_meta" ]
    [ "$(git -C "$PROJECT" status --short)" = "$before_git" ]
    [[ "$output" == *"Read-only: nothing was changed."* ]]
    # Embedded mode has no `bd sql`: freshness is reported as uncheckable,
    # never silently absent and never read as current.
    [ "$(status_of remote.fresh)" = INFO ]
    [[ "$(finding remote.fresh)" == *"do NOT prove the remote is current"* ]]
}

@test "config-audit: --json emits parseable findings with a summary" {
    make_project
    run bash -c "cd '$PROJECT' && '$CONFIG_AUDIT' --no-network --json"
    [ "$status" -le 2 ]
    printf '%s' "$output" | jq -e '.findings | length > 0' >/dev/null
    printf '%s' "$output" | jq -e '.summary | type == "object"' >/dev/null
    printf '%s' "$output" | jq -e '.project | length > 0' >/dev/null
    # every finding carries the three fields the report renders
    printf '%s' "$output" | jq -e 'all(.findings[]; has("status") and has("id") and has("message"))' >/dev/null
}

@test "config-audit: exit code reflects the worst finding" {
    make_project
    # A bare fixture has drift (export.auto and backup.git-push unset), no STOP.
    audit
    [ "$status" -eq 1 ]
    [[ "$output" != *"STOP conditions present"* ]]
}

# =============================================================================
# --apply
# =============================================================================

# apply [args...] — run the repair pass in the fixture.
apply() { run bash -c "cd '$PROJECT' && '$CONFIG_AUDIT' --no-network --apply $*"; }

@test "config-audit: --apply without --yes prints a plan and changes nothing" {
    make_project
    local cfg git_state
    cfg="$(cksum < "$PROJECT/.beads/config.yaml")"
    git_state="$(git -C "$PROJECT" status --short)"

    apply
    [ "$status" -eq 0 ]
    [[ "$output" == *"Would apply"* ]]
    [[ "$output" == *"Re-run with --yes"* ]]
    [ "$(cksum < "$PROJECT/.beads/config.yaml")" = "$cfg" ]
    [ "$(git -C "$PROJECT" status --short)" = "$git_state" ]
}

@test "config-audit: --apply --yes sets the config keys and re-audits clean" {
    make_project
    apply --yes
    [[ "$output" == *"set export.auto=false"* ]]
    [[ "$output" == *"set dolt.auto-push=false"* ]]
    [[ "$output" == *"set backup.git-push=false"* ]]

    # The trailing report is a fresh audit, so these must now read OK.
    run bash -c "cd '$PROJECT' && '$CONFIG_AUDIT' --no-network"
    [ "$(status_of 'config.export.auto')" = "OK" ]
    [ "$(status_of 'config.dolt.auto-push')" = "OK" ]
    [ "$(status_of 'config.backup.git-push')" = "OK" ]
}

@test "config-audit: --apply --yes collapses the flat/nested ambiguity" {
    make_project
    append_config_line 'dolt.auto-push: false'
    append_config_line 'dolt:'
    printf '    auto-push: true\n' >> "$PROJECT/.beads/config.yaml"

    apply --yes
    [ "$(grep -c 'auto-push' "$PROJECT/.beads/config.yaml")" -eq 1 ]
    [ "$(grep -cE '^dolt\.auto-push: false$' "$PROJECT/.beads/config.yaml")" -eq 1 ]
}

@test "config-audit: blocked.recompute is INFO read-only and always planned by --apply" {
    make_project
    run bash -c "cd '$PROJECT' && '$CONFIG_AUDIT' --no-network"
    [ "$(status_of 'blocked.recompute')" = "INFO" ]
    apply
    [[ "$output" == *"blocked.recompute"*"idempotent"* ]]
}

@test "config-audit: --apply --yes on consistent flags reports nothing corrected" {
    make_project
    apply --yes
    [[ "$output" == *"is_blocked flags already consistent"* ]]
}

# The shape migration 0059 left behind (beads #7037): a bead flagged blocked
# with only a relates-to edge, so it vanishes from BOTH `bd ready` and
# `bd blocked`. bd sql is unsupported in embedded mode, so plant the stale
# flag with the dolt CLI directly in the embedded data directory.
@test "config-audit: --apply --yes repairs a stale is_blocked flag" {
    command -v dolt >/dev/null || skip "dolt CLI not installed"
    make_project
    local a b
    a=$(cd "$PROJECT" && bd create --title a --json 2>/dev/null | jq -r .id)
    b=$(cd "$PROJECT" && bd create --title b --json 2>/dev/null | jq -r .id)
    ( cd "$PROJECT" && bd dep add "$b" "$a" --type relates-to >/dev/null 2>&1 )
    ( cd "$PROJECT/.beads/embeddeddolt/$BDT_DB" \
        && dolt sql -q "UPDATE issues SET is_blocked = 1 WHERE id = '$b'" >/dev/null \
        && dolt add -A && dolt commit -m "plant stale is_blocked" >/dev/null )
    # The bug: hidden from ready. bd 1.4 stopped trusting a stale flag in
    # `bd ready`, so there the bead shows anyway; the stored flag is still
    # wrong, and the recompute below must still correct it.
    if ver_lt_bd 1.4.0; then
        run bash -c "cd '$PROJECT' && bd ready --json | jq -r '.[].id'"
        [[ "$output" != *"$b"* ]]
    fi

    apply --yes
    [[ "$output" == *"corrected 1 stale is_blocked flag"* ]]
    run bash -c "cd '$PROJECT' && bd ready --json | jq -r '.[].id'"
    [[ "$output" == *"$b"* ]]
}

@test "config-audit: --apply skips the recompute, with the reason, on uncommitted issue changes" {
    command -v dolt >/dev/null || skip "dolt CLI not installed"
    make_project
    local a
    a=$(cd "$PROJECT" && bd create --title a --json 2>/dev/null | jq -r .id)
    ( cd "$PROJECT/.beads/embeddeddolt/$BDT_DB" \
        && dolt sql -q "UPDATE issues SET is_blocked = 1 WHERE id = '$a'" >/dev/null )
    apply --yes
    [[ "$output" == *"uncommitted Dolt changes to issues"* ]]
}

@test "config-audit: --apply refuses outright when a STOP is present" {
    make_project
    local cfg; cfg="$(cksum < "$PROJECT/.beads/config.yaml")"
    # A tracked machine credential is a STOP. (Corrupting metadata.json would
    # not do: it breaks `bd context`, so the script dies at exit 3 long before
    # the STOP logic — a worse failure, but not the one under test.)
    printf 'secret\n' > "$PROJECT/.beads-credential-key"
    git -C "$PROJECT" add -f .beads-credential-key

    apply --yes
    [ "$status" -eq 2 ]
    [[ "$output" == *"REFUSING to apply"* ]]
    [ "$(cksum < "$PROJECT/.beads/config.yaml")" = "$cfg" ]   # nothing touched
}

@test "config-audit: --apply will not delete issues.jsonl without an off-machine copy" {
    make_project
    # No `bd dolt push` has happened here, so origin has no refs/dolt/data. The
    # file is not a backup, but it can be the only off-machine copy that exists,
    # so the deletion step re-checks durability itself rather than trusting that
    # an earlier repair in the same run succeeded.
    printf '{"id":"x-1"}\n' > "$PROJECT/.beads/issues.jsonl"
    git -C "$PROJECT" add -f .beads/issues.jsonl
    git -C "$PROJECT" -c user.name=t -c user.email=t@e.invalid commit -qm "seed"

    # --no-network so no push repair runs. The guard does its OWN ls-remote
    # regardless of that flag: declining to delete on the strength of a check
    # that was skipped would be the worst possible reading of it.
    apply --yes
    [[ "$output" == *"NOT removing it"* ]]
    [ -f "$PROJECT/.beads/issues.jsonl" ]
    git -C "$PROJECT" ls-files --error-unmatch .beads/issues.jsonl >/dev/null
}

@test "config-audit: --apply removes issues.jsonl once refs/dolt/data exists" {
    make_project --ready                      # --ready pushes refs/dolt/data
    printf '{"id":"x-1"}\n' > "$PROJECT/.beads/issues.jsonl"
    git -C "$PROJECT" add -f .beads/issues.jsonl
    git -C "$PROJECT" -c user.name=t -c user.email=t@e.invalid commit -qm "seed"

    run bash -c "cd '$PROJECT' && '$CONFIG_AUDIT' --apply --yes"
    [ ! -f "$PROJECT/.beads/issues.jsonl" ]
    run git -C "$PROJECT" ls-files --error-unmatch .beads/issues.jsonl
    [ "$status" -ne 0 ]
    grep -qxF '.beads/issues.jsonl' "$PROJECT/.gitignore"
}

@test "config-audit: --apply untracks interactions.jsonl but KEEPS the file" {
    make_project --ready
    # An append-only audit trail that survives Dolt GC/flatten — a real recovery
    # path, not a redundant snapshot. Untrack it; never delete it.
    printf '{"event":"x"}\n' > "$PROJECT/.beads/interactions.jsonl"
    git -C "$PROJECT" add -f .beads/interactions.jsonl
    git -C "$PROJECT" -c user.name=t -c user.email=t@e.invalid commit -qm "seed"

    run bash -c "cd '$PROJECT' && '$CONFIG_AUDIT' --apply --yes"
    [ -f "$PROJECT/.beads/interactions.jsonl" ]               # kept
    run git -C "$PROJECT" ls-files --error-unmatch .beads/interactions.jsonl
    [ "$status" -ne 0 ]                                       # but untracked
}

@test "config-audit: --apply removes the false opt-out on a symlinked pair" {
    make_project
    printf '# Project\n\n<!-- bd-doctor-divergence: ok -->\n' > "$PROJECT/CLAUDE.md"
    rm -f "$PROJECT/AGENTS.md"
    ln -s CLAUDE.md "$PROJECT/AGENTS.md"
    git -C "$PROJECT" add CLAUDE.md AGENTS.md

    apply --yes
    ! grep -q 'bd-doctor-divergence' "$PROJECT/CLAUDE.md"
    [ -L "$PROJECT/AGENTS.md" ]                               # link itself untouched
}

@test "config-audit: --apply never makes a git commit" {
    make_project --ready
    local head; head="$(git -C "$PROJECT" rev-parse HEAD)"
    apply --yes
    [ "$(git -C "$PROJECT" rev-parse HEAD)" = "$head" ]
    [[ "$output" == *"Nothing was committed to git"* ]]
}

@test "config-audit: --apply appends to a gitignore with no trailing newline" {
    make_project --ready
    # bd writes these files with no trailing byte, so a naive >> lands on the end
    # of the last line and silently corrupts it.
    printf 'existing-pattern' > "$PROJECT/.gitignore"        # deliberately unterminated
    apply --yes
    grep -qxF 'existing-pattern' "$PROJECT/.gitignore"
    grep -qxF '.beads/interactions.jsonl' "$PROJECT/.gitignore"
}

@test "config-audit: --json cannot be combined with --apply" {
    make_project
    run bash -c "cd '$PROJECT' && '$CONFIG_AUDIT' --json --apply"
    [ "$status" -eq 3 ]
    [[ "$output" == *"reporting mode"* ]]
}

# =============================================================================
# regressions found by review
# =============================================================================

@test "config-audit: to_https handles every remote shape without corrupting it" {
    # A code review caught the port case; the first fix for it then ate a path
    # segment from the scp-style case. Both directions are covered here because
    # the two shapes are only distinguishable by what follows the ':'.
    # eval, not `. <(...)`: macOS /bin/bash 3.2 defines nothing when it
    # sources a process substitution.
    eval "$(sed -n '/^to_https() {/,/^}/p' "$CONFIG_AUDIT")"

    [ "$(to_https 'git@github.com:me/repo.git')"        = 'https://github.com/me/repo.git' ]
    [ "$(to_https 'ssh://git@host:2222/me/repo.git')"   = 'https://host/me/repo.git' ]
    [ "$(to_https 'ssh://git@github.com/me/repo.git')"  = 'https://github.com/me/repo.git' ]
    [ "$(to_https 'https://github.com/me/repo.git')"    = 'https://github.com/me/repo.git' ]
    # the git+ prefix is carried through, never invented and never dropped
    [ "$(to_https 'git+ssh://git@github.com/me/repo.git')"   = 'git+https://github.com/me/repo.git' ]
    [ "$(to_https 'git+https://github.com/me/repo.git')"     = 'git+https://github.com/me/repo.git' ]
}

@test "config-audit: the SSH->HTTPS swap never leaves the project remote-less" {
    make_project
    # bd 1.3.0 REFUSES a Dolt remote whose URL matches the git origin unless
    # --allow-git-origin is passed — and a Dolt remote that IS the git origin is
    # exactly the target state here. Without the flag, remove-then-add left the
    # project with no remote at all: the only off-machine copy of the beads data,
    # severed by the script that exists to protect it.
    bd -C "$PROJECT" dolt remote remove origin >/dev/null 2>&1 || true
    bd -C "$PROJECT" dolt remote add origin 'git+ssh://git@example.com/me/repo.git' >/dev/null 2>&1

    apply --yes
    run bash -c "cd '$PROJECT' && bd dolt remote list"
    [[ "$output" != *"No remotes"* ]]
    [[ "$output" != *"ssh"* ]]
    [[ "$output" == *"https://example.com/me/repo.git"* ]]
}

@test "config-audit: gitignores issues.jsonl even with no off-machine copy" {
    make_project
    # "absent but not gitignored" is the commonest form of this finding: there is
    # nothing to delete, only a pattern to add. Gating that on refs/dolt/data —
    # which guards the DELETION — made it permanently unfixable.
    rm -f "$PROJECT/.beads/issues.jsonl"
    run bash -c "cd '$PROJECT' && git -C '$PROJECT' ls-remote origin refs/dolt/data"
    [ -z "$output" ]                                   # no off-machine copy

    apply --yes
    run bash -c "cd '$PROJECT' && '$CONFIG_AUDIT' --no-network"
    [ "$(status_of 'files.issues-jsonl')" = "OK" ]
}

@test "config-audit: never appends a second copy of the memory note" {
    make_project
    printf '# Project\n\n## Memory: beads vs. Claude Code auto-memory\nfirst\n' > "$PROJECT/CLAUDE.md"
    printf '\n## Memory: beads vs. Claude Code auto-memory\nsecond\n' >> "$PROJECT/CLAUDE.md"
    git -C "$PROJECT" add CLAUDE.md

    # The check fires for "present N times" as well as for "absent"; appending
    # unconditionally turned two copies into three, and three into four.
    apply --yes
    [ "$(grep -cF '## Memory: beads vs. Claude Code auto-memory' "$PROJECT/CLAUDE.md")" -eq 2 ]
}

@test "config-audit: commits the Dolt working set its own config writes dirty" {
    make_project --ready
    # This cannot be a plan entry: a plan entry is keyed on the PRE-repair audit,
    # so on an otherwise-clean project the suppress-key writes were left
    # uncommitted — the dirty state that blocks migrations.
    apply --yes
    [[ "$output" == *"set doctor.suppress.cursor-integration=true"* ]]
    [[ "$output" == *"committed the Dolt working set"* ]]
}

# =============================================================================
# bd version gate (a minimum, not a range)
# =============================================================================

@test "config-audit: ver_lt orders versions correctly" {
    # eval, not `. <(...)`: macOS /bin/bash 3.2 defines nothing when it
    # sources a process substitution.
    eval "$(sed -n '/^ver_lt() {/,/^}/p' "$CONFIG_AUDIT")"

    ver_lt 1.2.9 1.3.0                       # older major.minor
    ver_lt 1.2   1.3.0                       # short form
    ver_lt 0.9.9 1.3.0
    ! ver_lt 1.3.0 1.3.0                     # equal is not less
    ! ver_lt 1.3.1 1.3.0
    ! ver_lt 1.4.0 1.3.0
    ! ver_lt 1.10.0 1.3.0                    # numeric, not lexical: 10 > 3
    ! ver_lt 2.0.0 1.3.0
    ! ver_lt 1.3 1.3.0                       # missing field reads as 0
}

@test "config-audit: --check-version needs no project and reports the gate" {
    local bare; bare="$(mktemp -d "$BD_TESTS_BASE/bdt-nowhere.XXXXXX")"
    run bash -c "cd '$bare' && '$CONFIG_AUDIT' --check-version"
    safe_rm "$bare"
    [ "$status" -eq 0 ]
    [[ "$output" == *"minimum"* ]]
}

@test "config-audit: BD_MIN is 1.3.0 and the script says so in one place" {
    # CI asserts the requirement by running --check-version, so this constant is
    # the single source of truth; a second copy anywhere is drift waiting to
    # happen (six red commits on 2026-09-17 came from exactly that).
    [ "$(grep -c '^BD_MIN=' "$CONFIG_AUDIT")" -eq 1 ]
    grep -qx 'BD_MIN=1.3.0' "$CONFIG_AUDIT"
    # and no 1.1/1.2 carve-outs survive
    ! grep -qE '1\.1\.\*|1\.2\.\*' "$CONFIG_AUDIT"
}

# =============================================================================
# remote.fresh — a remote frozen behind local (Succubus, 2026-12-19)
# =============================================================================

@test "config-audit: fresh_classify offers a push only when the remote is an ancestor" {
    eval "$(sed -n '/^fresh_classify() {/,/^}/p' "$CONFIG_AUDIT")"
    st() { fresh_classify "$@" "" 2 | cut -f1; }

    [ "$(st 0 0 2026-12-19 0 '')"        = OK ]
    # the Succubus shape: ancestor remote, ignored table tracked at its head —
    # FAIL however recent, because bd sync can never push past it
    [ "$(st 106 0 2026-07-21 0 events)"  = FAIL ]
    [ "$(st 3 0 2026-12-19 5 '')"        = FAIL ]   # stale, no stomp
    [ "$(st 3 0 2026-12-19 1 '')"        = INFO ]   # normal between syncs
    # divergence is never FAIL, so --apply can never be asked to resolve it
    [ "$(st 3 1 2026-12-19 9 events)"    = STOP ]
    [ "$(st 3 1 2026-12-19 9 '')"        = WARN ]
    [ "$(st 0 2 2026-12-19 0 '')"        = WARN ]

    [[ "$(fresh_classify 106 0 2026-07-21 0 events '' 2)" == *"stomped by merge"* ]]
}

# The query is checked against real Dolt rather than a server-mode bd fixture,
# which would add minutes to the suite: the dolt CLI runs the same SQL engine
# bd sql reaches. The fixture reproduces the migration: the remote head tracks
# `events`, local main has dropped it and lists it in dolt_ignore, and its rows
# live on in the working set — the state in which `dolt pull` refuses.
@test "config-audit: fresh_sql sees the stuck-pull state in a real Dolt repo" {
    command -v dolt >/dev/null 2>&1 || skip "required tool not found: dolt"
    eval "$(sed -n '/^fresh_sql() {/,/^}/p' "$CONFIG_AUDIT")"
    local d; d="$(mktemp -d "$BD_TESTS_BASE/bdt-dolt.XXXXXX")"
    PROJECT="$d"                                  # so bdt_teardown removes it
    # The dolt home lives in bats' own temp dir, not the fixture: something in
    # the dolt CLI rewrites $DOLT_ROOT_PATH/.dolt/config_global.json after
    # teardown, which left an orphan fixture dir under $HOME on every run.
    export DOLT_ROOT_PATH="$BATS_TEST_TMPDIR/dolthome"; mkdir -p "$DOLT_ROOT_PATH" "$d/remote" "$d/local"
    dolt config --global --add user.name t >/dev/null
    dolt config --global --add user.email t@example.invalid >/dev/null
    dolt config --global --add metrics.disabled true >/dev/null
    cd "$d/local"
    q() { dolt sql -r csv -q "$1"; }
    c() { dolt add -A && dolt commit -m "$1" >/dev/null; }
    dolt init >/dev/null 2>&1
    q "create table issues(id int primary key); create table events(id int primary key); insert into events values (1)"
    c "events tracked"
    dolt remote add origin "file://$d/remote"
    dolt push -u origin main >/dev/null 2>&1
    q "drop table events"; c "migration: untrack events"
    q "insert into dolt_ignore values ('events', true); create table events(id int primary key); insert into events values (1),(2)"
    c "ignore events"
    q "insert into issues values (7)"; c work

    run dolt pull origin main                     # the failure being detected
    [[ "$output" == *"would be stomped by merge"* ]]

    row() { q "$(fresh_sql remotes/origin/main main)" | sed -n 2p | tr -d '"'; }
    run row
    [[ "$output" == "3,0,"*",0,events" ]]

    # a plain push fast-forwards an ancestor remote, after which it is current
    dolt push origin main >/dev/null 2>&1
    run row
    [[ "$output" == "0,0,"*",0," ]]

    # a remote with commits of its own reads as behind > 0 (never pushable)
    dolt clone "file://$d/remote" "$d/other" >/dev/null 2>&1
    ( cd "$d/other" && dolt sql -q "insert into issues values (99)" && dolt add -A \
        && dolt commit -m other >/dev/null && dolt push origin main >/dev/null 2>&1 )
    q "insert into issues values (8)"; c more
    dolt fetch origin >/dev/null 2>&1
    run row
    [[ "$output" == "1,1,"* ]]
    run dolt push origin main                     # and a plain push is refused
    [ "$status" -ne 0 ]
}

# =============================================================================
# The bd 1.4 consent gate
# =============================================================================

# bd 1.4.0 refuses a 1.3.x store until an operator consents to a one-way
# migration, and every bd-derived check then misreads the refusal (no remote,
# keys not set, a harmless "version stamp"). A stub `bd` that answers
# `list --json` with 1.4.0's real refusal stands in for a 1.3.x store, since
# CI has only one bd.
@test "config-audit: a store bd refuses until migrated is one STOP, and --apply never migrates" {
    make_project
    local real bin; real=$(command -v bd); bin="$PROJECT.bin"
    mkdir -p "$bin"
    cat > "$bin/refusal.txt" <<'JSON'
This database is at schema v66; this bd release uses schema v74.
{
  "error": "database schema is at v66; this bd requires v74 (8 pending migration(s)), and bd no longer migrates a database without explicit consent",
  "migrate_consent": {"current_version": 66, "required_version": 74, "pending": 8, "severity": "blocking", "options": []}
}
JSON
    {
        echo '#!/usr/bin/env bash'
        echo "if [ \"\$1\" = list ] && [ \"\${2:-}\" = --json ]; then cat '$bin/refusal.txt' >&2; exit 1; fi"
        echo "if [ \"\$1\" = migrate ]; then case \"\${2:-}\" in --inspect|--dry-run) ;; *) echo ran >> '$bin/log' ;; esac; fi"
        echo "exec '$real' \"\$@\""
    } > "$bin/bd"
    chmod +x "$bin/bd"

    run bash -c "cd '$PROJECT' && PATH='$bin':\$PATH '$CONFIG_AUDIT' --no-network"
    [ "$status" -eq 2 ]
    [ "$(status_of schema.consent)" = STOP ]
    [[ "$(finding schema.consent)" == *"v66 -> v74, ONE-WAY"* ]]
    [ -z "$(finding remote.present)" ]        # skipped, not misreported
    [ -z "$(finding schema.state)" ]

    run bash -c "cd '$PROJECT' && PATH='$bin':\$PATH '$CONFIG_AUDIT' --no-network --apply --yes"
    [ "$status" -eq 2 ]
    [[ "$output" == *"--apply never migrates"* ]]
    [ ! -e "$bin/log" ]
    rm -rf "$bin"
}

# stub_bd <refused-subcommand> <refusal-file> — put a `bd` first on PATH (in
# $PROJECT.bin) that prints the refusal for one subcommand, lets `list` read
# normally unless it is the one refused, and logs any `bd migrate` that could write
# (`bd migrate schema` included).
stub_bd() {
    local real bin; real=$(command -v bd); bin="$PROJECT.bin"
    {
        echo '#!/usr/bin/env bash'
        echo "if [ \"\$1\" = '$1' ]; then cat '$2' >&2; exit 1; fi"
        echo "if [ \"\$1\" = list ]; then echo '[]'; exit 0; fi"
        echo "if [ \"\$1\" = migrate ]; then case \"\${2:-}\" in --inspect|--dry-run) ;; *) echo ran >> '$bin/log' ;; esac; fi"
        echo "exec '$real' \"\$@\""
    } > "$bin/bd"
    chmod +x "$bin/bd"
}

# Server mode lets reads through on an unmigrated store and refuses `bd sql`, so
# probing only `bd list` called a pending one-way migration a harmless stamp.
@test "config-audit: server mode finds the migration gate behind a readable store" {
    make_project
    jq '.dolt_mode="server"' "$PROJECT/.beads/metadata.json" > "$PROJECT/.beads/m.tmp"
    mv "$PROJECT/.beads/m.tmp" "$PROJECT/.beads/metadata.json"
    mkdir -p "$PROJECT.bin"

    # bd's two refusal shapes: 1.5.1's consent gate, 1.4.2's remote gate
    cat > "$PROJECT.bin/consent.txt" <<'JSON'
Smart gate (BD_SMART_GATE): auto-applying 1 pending deterministic schema migration
{
  "error": "database schema is at v74; this bd requires v75",
  "migrate_consent": {"current_version": 74, "required_version": 75, "options": []}
}
JSON
    cat > "$PROJECT.bin/remote.txt" <<'JSON'
{
  "error": "refusing to auto-apply 8 pending schema migrations to a remote-backed database",
  "remote_migrate_gate": {"current_version": 66, "latest_version": 74, "options": []}
}
JSON

    stub_bd sql "$PROJECT.bin/consent.txt"
    run bash -c "cd '$PROJECT' && PATH='$PROJECT.bin':\$PATH '$CONFIG_AUDIT' --no-network"
    [ "$status" -eq 2 ]
    [ "$(status_of schema.consent)" = STOP ]
    [[ "$(finding schema.consent)" == *"v74 -> v75"* ]]
    [ -z "$(finding schema.state)" ]          # not called a harmless stamp

    run bash -c "cd '$PROJECT' && PATH='$PROJECT.bin':\$PATH '$CONFIG_AUDIT' --no-network --apply --yes"
    [ "$status" -eq 2 ]
    [[ "$output" == *"--apply never migrates"* ]]
    [ ! -e "$PROJECT.bin/log" ]

    stub_bd sql "$PROJECT.bin/remote.txt"
    run bash -c "cd '$PROJECT' && PATH='$PROJECT.bin':\$PATH '$CONFIG_AUDIT' --no-network"
    [ "$status" -eq 2 ]
    [[ "$(finding schema.consent)" == *"v66 -> v74"* ]]
    rm -rf "$PROJECT.bin"
}

@test "config-audit: a store too new for this bd to parse is a skew STOP" {
    make_project
    mkdir -p "$PROJECT.bin"
    echo 'Error: failed to open database: embeddeddolt: init schema: schema skew check: probing schema_migrations existence: Error 1105: table has unknown fields' > "$PROJECT.bin/old.txt"
    stub_bd list "$PROJECT.bin/old.txt"
    run bash -c "cd '$PROJECT' && PATH='$PROJECT.bin':\$PATH '$CONFIG_AUDIT' --no-network"
    [ "$status" -eq 2 ]
    [ "$(status_of schema.skew)" = STOP ]
    [ -z "$(finding remote.present)" ]
    rm -rf "$PROJECT.bin"
}

# A successful `bd list --json` is issue data, not a refusal.
@test "config-audit: issue text that quotes a refusal is not mistaken for one" {
    make_project
    ( cd "$PROJECT" && bd create "Error 1105: table has unknown fields" -l schema_skew >/dev/null 2>&1 )
    ( cd "$PROJECT" && bd list --json ) | grep -q 'table has unknown fields'
    run bash -c "cd '$PROJECT' && '$CONFIG_AUDIT' --no-network"
    [ -z "$(finding schema.skew)" ]
    [ -z "$(finding schema.consent)" ]
    [ "$(status_of schema.state)" = OK ]
}

@test "config-audit: a server-mode probe that fails for another reason is a WARN, not silence" {
    make_project
    jq '.dolt_mode="server"' "$PROJECT/.beads/metadata.json" > "$PROJECT/.beads/m.tmp"
    mv "$PROJECT/.beads/m.tmp" "$PROJECT/.beads/metadata.json"
    mkdir -p "$PROJECT.bin"
    echo 'Error: no Dolt server port resolved' > "$PROJECT.bin/down.txt"
    stub_bd sql "$PROJECT.bin/down.txt"
    run bash -c "cd '$PROJECT' && PATH='$PROJECT.bin':\$PATH '$CONFIG_AUDIT' --no-network"
    [ "$(status_of schema.consent)" = WARN ]
    [ "$(status_of schema.state)" != FAIL ]
}

# With a Dolt remote, an embedded `bd list --json` refuses in plain text only
# (1.4.2 and 1.5.1 on a 1.3.4 store, verbatim).
@test "config-audit: the text-only refusal of a remote-backed embedded store is a consent STOP" {
    make_project
    mkdir -p "$PROJECT.bin"
    echo 'Error: failed to open database: embeddeddolt: init schema: schema version mismatch: database is at v66, binary expects v75; bd does not migrate a database without explicit consent — run `bd migrate schema` in that workspace to migrate, keep using a bd release that matches schema v66, or set BD_IGNORE_SCHEMA_SKEW=1 to open it anyway (queries that need what the pending migrations add still fail)' > "$PROJECT.bin/text.txt"
    stub_bd list "$PROJECT.bin/text.txt"
    run bash -c "cd '$PROJECT' && PATH='$PROJECT.bin':\$PATH '$CONFIG_AUDIT' --no-network"
    [ "$status" -eq 2 ]
    [ "$(status_of schema.consent)" = STOP ]
    [[ "$(finding schema.consent)" == *"v66 -> v75"* ]]
    [ -z "$(finding schema.state)" ]
}

# 1.5.1 on an embedded 1.4.2 store whose remote was never pushed to: `bd list`
# succeeds with a stderr warning, and only `bd sql` is refused.
@test "config-audit: an embedded store whose reads get through is still a consent STOP" {
    make_project
    mkdir -p "$PROJECT.bin"
    cat > "$PROJECT.bin/remote.txt" <<'JSON'
{
  "error": "refusing to auto-apply 1 pending schema migration to a remote-backed database (v74 -> v75)",
  "remote_migrate_gate": { "current_version": 74, "latest_version": 75, "pending": 1 }
}
JSON
    stub_bd sql "$PROJECT.bin/remote.txt"
    run bash -c "cd '$PROJECT' && PATH='$PROJECT.bin':\$PATH '$CONFIG_AUDIT' --no-network"
    [ "$status" -eq 2 ]
    [ "$(status_of schema.consent)" = STOP ]
    [[ "$(finding schema.consent)" == *"v74 -> v75"* ]]
    [ -z "$(finding schema.state)" ]
}

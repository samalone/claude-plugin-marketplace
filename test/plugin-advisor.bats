#!/usr/bin/env bats
#
# plugin-advisor: advisor.py against a fake CLAUDE_CONFIG_DIR built by
# helpers/plugin-advisor-fixture.py (see that file for what each plugin is
# meant to exercise). Pure Python, no bd: runs in a few seconds.

ADVISOR="$BATS_TEST_DIRNAME/../plugins/plugin-advisor/scripts/advisor.py"
FIXTURE="$BATS_TEST_DIRNAME/helpers/plugin-advisor-fixture.py"

setup() {
    # Resolve symlinks first (macOS /var -> /private/var), so the paths the
    # fixture records and the ones the tests compare against are the same.
    ROOT="$(cd "$BATS_TEST_TMPDIR" && pwd -P)/fx"
    python3 -I "$FIXTURE" "$ROOT"
    export CLAUDE_CONFIG_DIR="$ROOT/claude"
}

advise() { python3 -I "$ADVISOR" advise "$@"; }
scan() { python3 -I "$ADVISOR" scan "$@"; }
# rec <target> -> that target's recommendations, one JSON object per line
rec() { advise | jq -c --arg t "$1" '.recommendations[] | select(.target == $t)'; }

@test "every transcript record type the advisor relies on is seen" {
    run scan
    [ "$status" -eq 0 ]
    for k in cwd skill_listing skill_tool_use hook_success; do
        [ "$(jq --arg k "$k" '.format_check[$k] // 0' <<<"$output")" -gt 0 ]
    done
}

@test "a worktree session rolls up to its main checkout" {
    run scan
    [ "$(jq '.projects | length' <<<"$output")" -eq 6 ]
    [ "$(jq --arg p "$ROOT/p1" '.projects[$p]' <<<"$output")" -eq 4 ]
}

@test "installed but enabled nowhere: uninstall, user and project scope" {
    run rec orphan@m
    [ "$(jq -r .action <<<"$output")" = uninstall ]
    [ "$(jq -c '.steps[0].argv' <<<"$output")" = '["claude","plugin","uninstall","orphan@m","--scope","user"]' ]

    run rec stale@m
    [ "$(jq -r .action <<<"$output")" = uninstall ]
    [ "$(jq -r '.steps[0].cwd' <<<"$output")" = "$ROOT/p6" ]
    [ "$(jq -r '.steps[0].argv[-1]' <<<"$output")" = project ]
}

@test "user-scope plugin used in one project is narrowed, project before user" {
    run rec narrow@m
    [ "$(jq -r .action <<<"$output")" = narrow ]
    [ "$(jq -c .projects <<<"$output")" = "[\"$ROOT/p1\"]" ]
    [ "$(jq -r .checked_in <<<"$output")" = true ]
    [ "$(jq -r '.steps[0].file' <<<"$output")" = "$ROOT/p1/.claude/settings.json" ]
    [ "$(jq -r '.steps[0].value' <<<"$output")" = true ]
    [ "$(jq -r '.steps[1].file' <<<"$output")" = "$CLAUDE_CONFIG_DIR/settings.json" ]
    [ "$(jq -r '.steps[1].value' <<<"$output")" = false ]
}

@test "a plugin used across most projects is left alone" {
    run rec used@m
    [ -z "$output" ]
}

@test "unused plugins are disabled where they are enabled" {
    run rec unused@m
    [ "$(jq -r .action <<<"$output")" = disable ]
    [ "$(jq -r .scope <<<"$output")" = user ]

    run rec proj@m
    [ "$(jq -r .action <<<"$output")" = disable ]
    [ "$(jq -r .project <<<"$output")" = "$ROOT/p5" ]
    [ "$(jq -r .checked_in <<<"$output")" = true ]
    [ "$(jq -r '.steps[0].file' <<<"$output")" = "$ROOT/p5/.claude/settings.json" ]
}

@test "hook-only plugin: kept when its hook speaks, asked about when silent" {
    run rec hooky@m
    [ -z "$output" ]
    run rec silent@m
    [ "$(jq -r .action <<<"$output")" = disable ]
    [ "$(jq -r .ask <<<"$output")" = true ]
}

@test "a statusMessage shared with a renamed plugin is credited to the enabled one" {
    run scan
    [ "$(jq '.plugins["renamed@m"].loaded_sessions' <<<"$output")" -eq 0 ]
    [ "$(jq '.plugins["hooky@m"].loaded_sessions' <<<"$output")" -eq 4 ]
}

@test "'command hook N' output is attributed by its prefix" {
    run scan
    [ "$(jq '.unattributed_hooks | length' <<<"$output")" -eq 0 ]
    # Two runs of 300 chars per p2 session: startup plus post-compaction.
    [ "$(jq '.plugins["hooky@m"].hook_tokens' <<<"$output")" -eq 150 ]
}

@test "an LSP-only plugin with a lifetime counter is kept" {
    run rec lsp@m
    [ -z "$output" ]
}

@test "unused plugin skills whose hook delivers context get an advisory, not a disable" {
    run rec heavy@m
    [ "$(jq -r .action <<<"$output")" = advisory ]
    [ "$(jq '.steps | length' <<<"$output")" -eq 0 ]
}

@test "unused user skills go name-only; used ones and symlinks are handled" {
    run rec idle
    [ "$(jq -r .action <<<"$output")" = name-only ]
    [ "$(jq -r '.steps[0].value' <<<"$output")" = name-only ]
    run rec busy
    [ -z "$output" ]
    run rec linked
    [[ "$(jq -r .reason <<<"$output")" == *"never delete"* ]]
}

@test "an existing skillOverrides entry suppresses the name-only advice" {
    python3 -I "$ADVISOR" set --file "$CLAUDE_CONFIG_DIR/settings.json" --skill idle --value off
    run rec idle
    [ -z "$output" ]
}

@test "allow-listed items are never recommended" {
    echo '{"keep": ["unused@m", "idle"]}' >"$CLAUDE_CONFIG_DIR/plugin-advisor.json"
    run advise
    [ "$(jq '[.recommendations[] | select(.target == "unused@m" or .target == "idle")] | length' <<<"$output")" -eq 0 ]
    [ "$(jq -c .kept_by_allow_list <<<"$output")" = '["idle","unused@m"]' ]
}

@test "thin data withholds usage verdicts but still advises uninstalls" {
    run advise --min-sessions 100
    [ "$(jq '[.recommendations[].action] | unique' -c <<<"$output")" = '["uninstall"]' ]
    [[ "$(jq -r '.notes[0]' <<<"$output")" == *withheld* ]]
}

@test "set writes one entry, keeps the rest, and reports the old value" {
    f="$CLAUDE_CONFIG_DIR/settings.json"
    run python3 -I "$ADVISOR" set --file "$f" --plugin unused@m --value false
    [ "$status" -eq 0 ]
    [ "$(jq -c '{old, new}' <<<"$output")" = '{"old":true,"new":false}' ]
    [ "$(jq '.enabledPlugins["unused@m"]' "$f")" = false ]
    [ "$(jq '.enabledPlugins["used@m"]' "$f")" = true ]
}

@test "set creates a missing project settings file" {
    f="$ROOT/p3/.claude/settings.json"
    [ ! -e "$f" ]
    python3 -I "$ADVISOR" set --file "$f" --plugin narrow@m --value true
    [ "$(jq -c . "$f")" = '{"enabledPlugins":{"narrow@m":true}}' ]
}

@test "set refuses suspicious names, bad values and unparsable files" {
    f="$CLAUDE_CONFIG_DIR/settings.json"
    before=$(cat "$f")
    run python3 -I "$ADVISOR" set --file "$f" --plugin 'x"; rm -rf /' --value false
    [ "$status" -ne 0 ]
    run python3 -I "$ADVISOR" set --file "$f" --skill idle --value maybe
    [ "$status" -ne 0 ]
    [ "$(cat "$f")" = "$before" ]

    printf '{"enabledPlugins": {' >"$ROOT/broken.json"
    run python3 -I "$ADVISOR" set --file "$ROOT/broken.json" --plugin a@m --value true
    [ "$status" -ne 0 ]
    [[ "$output" == *"does not parse"* ]]
    [ "$(cat "$ROOT/broken.json")" = '{"enabledPlugins": {' ]
}

@test "a transcript format change shows up as a note, not as silence" {
    # Strip the skill_listing records, as a format change would.
    for f in "$CLAUDE_CONFIG_DIR"/projects/*/*.jsonl; do
        grep -v skill_listing "$f" >"$f.tmp" && mv "$f.tmp" "$f"
    done
    run advise
    [[ "$(jq -r '.notes | join(" ")' <<<"$output")" == *"format may have changed"* ]]
}

@test "a plugin enabled only in a project with no recent session is not uninstalled" {
    mkdir -p "$ROOT/p7/.git" "$ROOT/p7/.claude"
    echo '{"enabledPlugins": {"orphan@m": true}}' >"$ROOT/p7/.claude/settings.json"
    jq --arg p "$ROOT/p7" '.projects = {($p): {}}' "$CLAUDE_CONFIG_DIR/.claude.json" >"$ROOT/cj" \
        && mv "$ROOT/cj" "$CLAUDE_CONFIG_DIR/.claude.json"
    run rec orphan@m
    [ -z "$output" ]
}

@test "set writes through a symlinked settings file" {
    echo '{"a": 1}' >"$ROOT/real.json"
    ln -s "$ROOT/real.json" "$ROOT/link.json"
    python3 -I "$ADVISOR" set --file "$ROOT/link.json" --plugin x@m --value true
    [ -L "$ROOT/link.json" ]
    [ "$(jq -c . "$ROOT/real.json")" = '{"a":1,"enabledPlugins":{"x@m":true}}' ]
}

@test "use in a deleted checkout neither counts as a project nor blocks narrowing" {
    d="$CLAUDE_CONFIG_DIR/projects/-gone"
    mkdir -p "$d"
    jq -cn --arg cwd "$ROOT/gone-worktree" '{type:"user", cwd:$cwd, message:{content:"hi"}}' >"$d/s.jsonl"
    jq -cn '{type:"assistant", message:{content:[{type:"tool_use", name:"Skill", input:{skill:"narrow:big"}}]}}' >>"$d/s.jsonl"
    run advise
    [ "$(jq .active_projects <<<"$output")" -eq 6 ]
    [ "$(jq -r '.recommendations[] | select(.target == "narrow@m") | .action' <<<"$output")" = narrow ]
}

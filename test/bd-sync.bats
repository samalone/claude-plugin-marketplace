#!/usr/bin/env bats
#
# bd-sync / with-sync-lock: the push lock, and the guidance that points agents at it.
#
# `bd` here is a stub that logs its arguments and exits with $BDS_RC, so these
# tests need no Dolt fixture and run in seconds. What they pin down is the lock:
# that it serializes, that worktrees share it, and that a dead holder cannot
# wedge every later sync.

load helpers/setup

BD_SYNC="$REPO_ROOT/plugins/bd/scripts/bd-sync.sh"
WITH_LOCK="$REPO_ROOT/plugins/bd/scripts/with-sync-lock.sh"
INJECT="$REPO_ROOT/plugins/bd/scripts/inject-beads-workflow.sh"

setup() {
    command -v git >/dev/null 2>&1 || skip "required tool not found: git"
    FIXTURE="$(mktemp -d "$BD_TESTS_BASE/bdt-sync.XXXXXX")"
    REPO="$FIXTURE/repo"
    git init -q "$REPO"
    fixture_identity "$REPO"
    git -C "$REPO" commit -q --allow-empty -m "init test fixture"
    LOCK="$REPO/.git/bd-sync.lock"

    mkdir "$FIXTURE/bin"
    cat > "$FIXTURE/bin/bd" <<'EOF'
#!/usr/bin/env bash
if [ "$1 ${2:-}" = "dolt push" ]; then
    echo "push $$" >> "$BDS_LOG"
    exit "${BDS_PUSH_RC:-0}"
fi
[ "$1" = sync ] || exit 99
shift
echo "start $$ $*" >> "$BDS_LOG"
sleep "${BDS_SLEEP:-0}"
echo "end $$" >> "$BDS_LOG"
# BDS_STOMP: fail the way bd sync's pull does when the remote head still
# tracks a table local now ignores (verbatim shape of the Succubus error).
if [ -n "${BDS_CONSENT:-}" ]; then
    printf 'This database is at schema v66; this bd release uses schema v74.\nbd no longer upgrades a database automatically (see the release notes).\n  Scripted/CI consent: BD_ALLOW_MIGRATE=1 bd <command>\n' >&2
    exit 1
fi
if [ -n "${BDS_REMOTE_GATE:-}" ]; then
    printf 'refusing to auto-apply 8 pending schema migrations to a remote-backed database (v66 -> v74): migrating clones independently forks the schema (#4259)\n        bd migrate --force\n        (or BD_ALLOW_REMOTE_MIGRATE=1 bd migrate in scripted/CI use)\n' >&2
    exit 1
fi
if [ -n "${BDS_TEXT_CONSENT:-}" ]; then
    printf 'Error: failed to open database: embeddeddolt: init schema: schema version mismatch: database is at v66, binary expects v75; bd does not migrate a database without explicit consent — run `bd migrate schema` in that workspace to migrate, or set BD_IGNORE_SCHEMA_SKEW=1 to open it anyway\n' >&2
    exit 1
fi
if [ -n "${BDS_OLD_FORMAT:-}" ]; then
    printf 'Error: failed to open database: embeddeddolt: init schema: schema skew check: probing schema_migrations existence: Error 1105: table has unknown fields\n' >&2
    exit 1
fi
if [ -n "${BDS_SKEW:-}" ]; then
    printf 'Error: schema version mismatch: database is at v74, binary knows up to v66 (8 migrations ahead)\n' >&2
    exit 1
fi
if [ -n "${BDS_STOMP:-}" ]; then
    printf 'Error: sync failed: pull: dolt pull failed: Error 1105 (HY000): error: local changes would be stomped by merge:\n\tevents\n Please commit your changes before you merge.: exit status 1\n' >&2
    exit 1
fi
exit "${BDS_RC:-0}"
EOF
    chmod +x "$FIXTURE/bin/bd"
    export PATH="$FIXTURE/bin:$PATH"
    export BDS_LOG="$FIXTURE/bd.log"
}

teardown() {
    cd "$BD_TESTS_BASE" 2>/dev/null || cd / || true
    safe_rm "${FIXTURE:-}"
}

sync_in() { run bash -c "cd '$1' && '$BD_SYNC' ${*:2}"; }

# dead_pid — a PID that just exited, so `kill -0` on it fails.
dead_pid() { sh -c 'exit 0' & local p=$!; wait "$p"; echo "$p"; }

@test "bd-sync: passes flags through to bd sync and releases the lock" {
    sync_in "$REPO" --attempts 5
    [ "$status" -eq 0 ]
    grep -q -- "^start [0-9]* --attempts 5$" "$BDS_LOG"
    [ ! -e "$LOCK" ]
}

@test "bd-sync: returns bd sync's exit status, with what to do about it" {
    local rc
    for rc in 1 2 3 4; do
        BDS_RC=$rc sync_in "$REPO"
        [ "$status" -eq "$rc" ]
        [ ! -e "$LOCK" ]
        case $rc in
            2) [[ "$output" == *"merge conflict"* ]] ;;
            3) [[ "$output" == *"transient"* ]] ;;
            4) [[ "$output" == *"stuck"* ]] ;;
            1) [[ "$output" == *"failed (exit 1)"* ]] ;;
        esac
    done
}

@test "bd-sync: on a stuck pull, fast-forwards with a plain push and reports synced" {
    BDS_STOMP=1 sync_in "$REPO"
    [ "$status" -eq 0 ]
    [ "$(cut -d' ' -f1 "$BDS_LOG" | tr '\n' ' ')" = "start end push " ]
    [[ "$output" == *"ignored table(s) events"* ]]
    [[ "$output" == *"Synced."* ]]
    [ ! -e "$LOCK" ]
}

@test "bd-sync: on a stuck pull with a diverged remote, pushes nothing more and says why" {
    BDS_STOMP=1 BDS_PUSH_RC=1 sync_in "$REPO"
    [ "$status" -eq 1 ]
    [[ "$output" == *"DIVERGED"* ]]
    [[ "$output" == *"never force-push"* ]]
    [ "$(grep -c '^push ' "$BDS_LOG")" -eq 1 ]   # one plain push, no retry
    [ ! -e "$LOCK" ]
}

@test "bd-sync: bd 1.4's migration refusal is named, and never acted on" {
    BDS_CONSENT=1 sync_in "$REPO"
    [ "$status" -eq 1 ]
    [[ "$output" == *"ONE-WAY schema migration"* ]]
    [[ "$output" == *"do NOT run"* ]]
    ! grep -q '^push ' "$BDS_LOG"
}

@test "bd-sync: the remote migration gate is named, and never acted on" {
    BDS_REMOTE_GATE=1 sync_in "$REPO"
    [ "$status" -eq 1 ]
    [[ "$output" == *"ONE-WAY schema migration"* ]]
    [[ "$output" == *"BD_ALLOW_REMOTE_MIGRATE, whatever"* ]]
    ! grep -q '^push ' "$BDS_LOG"
}

@test "bd-sync: the text-only migration refusal is named, and its skew override forbidden" {
    BDS_TEXT_CONSENT=1 sync_in "$REPO"
    [ "$status" -eq 1 ]
    [[ "$output" == *"ONE-WAY schema migration"* ]]
    [[ "$output" == *"or set BD_IGNORE_SCHEMA_SKEW, "* ]]
    ! grep -q '^push ' "$BDS_LOG"
}

@test "bd-sync: a store too new for this bd to parse is named as a newer bd's" {
    BDS_OLD_FORMAT=1 sync_in "$REPO"
    [ "$status" -eq 1 ]
    [[ "$output" == *"NEWER bd"* ]]
}

@test "bd-sync: a store a newer bd migrated is named, and the skew override forbidden" {
    BDS_SKEW=1 sync_in "$REPO"
    [ "$status" -eq 1 ]
    [[ "$output" == *"NEWER bd"* ]]
    [[ "$output" == *"Do NOT set BD_IGNORE_SCHEMA_SKEW"* ]]
}

@test "bd-sync: an ordinary exit 1 does not trigger the push fallback" {
    BDS_RC=1 sync_in "$REPO"
    [ "$status" -eq 1 ]
    ! grep -q '^push ' "$BDS_LOG"
}

@test "bd-sync: concurrent runs never overlap" {
    export BDS_SLEEP=1
    ( cd "$REPO" && "$BD_SYNC" ) 2>/dev/null &
    local a=$!
    ( cd "$REPO" && "$BD_SYNC" ) 2>/dev/null &
    local b=$!
    wait "$a"; wait "$b"
    # strictly alternating start/end: no second start before the first end
    [ "$(cut -d' ' -f1 "$BDS_LOG" | tr '\n' ' ')" = "start end start end " ]
}

@test "bd-sync: a worktree waits on the main checkout's lock, then gives up with 3" {
    git -C "$REPO" worktree add -q "$FIXTURE/wt"
    mkdir "$LOCK"; echo $$ > "$LOCK/pid"           # held by a live process (bats)
    BD_SYNC_LOCK_WAIT=1 sync_in "$FIXTURE/wt"
    [ "$status" -eq 3 ]
    [[ "$output" == *"still holds"* ]]
    [ ! -e "$BDS_LOG" ]                             # bd sync never ran
    [ "$(cat "$LOCK/pid")" = "$$" ]                 # and the holder's lock is untouched
}

@test "bd-sync: reclaims a lock whose holder is dead" {
    mkdir "$LOCK"; dead_pid > "$LOCK/pid"
    sync_in "$REPO"
    [ "$status" -eq 0 ]
    [[ "$output" == *"reclaimed a stale lock"* ]]
    [ -e "$BDS_LOG" ]
    [ ! -e "$LOCK" ]
}

@test "bd-sync: a PID-less lock is respected while fresh, reclaimed once old" {
    mkdir "$LOCK"                                   # a holder between mkdir and pid write
    BD_SYNC_LOCK_WAIT=1 sync_in "$REPO"
    [ "$status" -eq 3 ]
    touch -t 202001010000 "$LOCK"
    sync_in "$REPO"
    [ "$status" -eq 0 ]
    [ ! -e "$LOCK" ]
}

@test "bd-sync: refuses to run outside a git repository" {
    mkdir "$FIXTURE/nogit"
    GIT_CEILING_DIRECTORIES="$FIXTURE" sync_in "$FIXTURE/nogit"
    [ "$status" -eq 1 ]
    [[ "$output" == *"not inside a git repository"* ]]
    [ ! -e "$BDS_LOG" ]
}

@test "inject-beads-workflow: names bd-sync.sh by the plugin's absolute path" {
    mkdir -p "$FIXTURE/proj/.beads"
    run bash -c "echo '{}' | CLAUDE_PLUGIN_ROOT='$REPO_ROOT/plugins/bd' CLAUDE_PROJECT_DIR='$FIXTURE/proj' '$INJECT'"
    [ "$status" -eq 0 ]
    [[ "$output" == *"\"$BD_SYNC\""* ]]
    [[ "$output" != *"@BD_PLUGIN_ROOT@"* ]]
}

@test "inject-beads-workflow: ignores bd's global ~/.beads directory" {
    mkdir -p "$FIXTURE/home/.beads" "$FIXTURE/home/proj"
    run bash -c "echo '{}' | HOME='$FIXTURE/home' CLAUDE_PLUGIN_ROOT='$REPO_ROOT/plugins/bd' CLAUDE_PROJECT_DIR='$FIXTURE/home/proj' '$INJECT'"
    [ "$status" -eq 0 ]
    [ -z "$output" ]
}

@test "inject-beads-workflow: still finds a project's .beads under the home directory" {
    mkdir -p "$FIXTURE/home/.beads" "$FIXTURE/home/proj/.beads" "$FIXTURE/home/proj/sub"
    run bash -c "echo '{}' | HOME='$FIXTURE/home/' CLAUDE_PLUGIN_ROOT='$REPO_ROOT/plugins/bd' CLAUDE_PROJECT_DIR='$FIXTURE/home/proj/sub' '$INJECT'"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Beads"* ]]
}

@test "bd-sync: a lock is live while its bd child is, even if the wrapper died" {
    sleep 30 & local child=$!
    mkdir "$LOCK"; { dead_pid; echo "$child"; } > "$LOCK/pid"
    BD_SYNC_LOCK_WAIT=1 sync_in "$REPO"
    kill "$child" 2>/dev/null || true
    [ "$status" -eq 3 ]
    [ ! -e "$BDS_LOG" ]
}

@test "bd-sync: records bd's PID in the lock beside its own" {
    cat > "$FIXTURE/bin/bd" <<'STUB'
#!/usr/bin/env bash
wc -l < "$(git rev-parse --path-format=absolute --git-common-dir)/bd-sync.lock/pid" > "$BDS_LOG"
STUB
    sync_in "$REPO"
    [ "$status" -eq 0 ]
    [ "$(tr -d ' ' < "$BDS_LOG")" = 2 ]
}

@test "bd-sync: a lock it cannot create is an error, not contention" {
    [ "$(id -u)" -ne 0 ] || skip "root ignores directory permissions"
    chmod a-w "$REPO/.git"
    BD_SYNC_LOCK_WAIT=30 sync_in "$REPO"
    chmod u+w "$REPO/.git"
    [ "$status" -eq 1 ]
    [[ "$output" == *"cannot create"* ]]
    [ ! -e "$BDS_LOG" ]
}

@test "bd-sync: rejects a non-numeric BD_SYNC_LOCK_WAIT" {
    BD_SYNC_LOCK_WAIT=5s sync_in "$REPO"
    [ "$status" -eq 1 ]
    [[ "$output" == *"whole number"* ]]
    [ ! -e "$BDS_LOG" ]
}

# --- the lock as a general wrapper -------------------------------------------

@test "with-sync-lock: runs any command under the lock and returns its status" {
    run bash -c "cd '$REPO' && '$WITH_LOCK' sh -c 'test -d \"\$1\" && exit 7' x '$LOCK'"
    [ "$status" -eq 7 ]                             # ran while the lock existed
    [ ! -e "$LOCK" ]
    run bash -c "cd '$REPO' && '$WITH_LOCK'"
    [ "$status" -eq 1 ]
    [[ "$output" == *"usage"* ]]
}

# The regression this guards: a plugin script that pushes to the Dolt remote
# without the lock races every agent's bd-sync.sh. Matches `bd dolt push` and
# `bd sync` only in command position, so prose and messages that name them
# (`\`bd dolt push\` failed`) don't trip it.
@test "with-sync-lock: no plugin script pushes to the Dolt remote outside the lock" {
    local re='(^|[;&|]|then|do|if|\$\()[[:space:]]*bd (dolt push|sync)([^[:alnum:]_-]|$)'
    run bash -c "grep -nE '$re' '$REPO_ROOT'/plugins/*/scripts/*.sh | grep -v '^[^:]*:[0-9]*:[[:space:]]*#'"
    [ -z "$output" ] || { echo "unlocked push: $output"; false; }
}

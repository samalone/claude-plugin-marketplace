#!/usr/bin/env bash
#
# bd-sync.sh — run `bd sync` under this clone's push lock.
#
#   bd-sync.sh [bd sync flags...]
#
# The beads guidance has agents run this after every `git push`, so issue data
# leaves the machine as often as code does. A bare `bd sync` is not safe from
# parallel sessions; with-sync-lock.sh explains why and holds the lock. This
# wrapper adds only what an agent should DO about each outcome, plus one repair
# bd sync cannot make for itself (below).
#
# Exit status is bd sync's own, so callers can branch on it:
#   0 synced    1 error    2 merge conflict (nothing pushed)
#   3 transient — lost a push race, a writer was busy, or the lock wait timed out
#   4 stuck dirty working set (nothing pushed; an operator must clear it)
#
# The stuck pull. When a migration moves a table into dolt_ignore (as bd did with
# `events`) and the remote's head predates it, the remote still tracks that table
# while local main does not, and `dolt pull` refuses to merge over the ignored
# table's local rows: "local changes would be stomped by merge". It refuses even
# when the remote is a strict ancestor and the merge would be a no-op. bd sync
# pulls before it pushes, so it then fails on EVERY run and the remote freezes at
# the pre-migration commit (Succubus sat five months like that). On that error
# this script tries one plain `bd dolt push` under the lock. Plain is the safety
# property: Dolt rejects a non-fast-forward push without --force, so it lands
# only if the remote is an ancestor, and overwrites nothing if the remote has
# commits of its own. Once the remote holds post-migration history the pull no
# longer sees a tracked table to stomp, and later syncs work normally.
#
set -uo pipefail

say() { printf 'bd-sync: %s\n' "$*" >&2; }

here=$(dirname "$0")
tmp=$(mktemp -d) || { say "mktemp failed"; exit 1; }
trap 'rm -rf "$tmp"' EXIT

# Captured rather than streamed, so the stuck-pull error can be recognised; bash
# 3.2 cannot wait on a tee in a process substitution, so a tee would race the grep.
"$here/with-sync-lock.sh" bd sync "$@" >"$tmp/out" 2>"$tmp/err"
rc=$?
cat "$tmp/out"
cat "$tmp/err" >&2

# Since 1.4 a bd refuses an older bd's store until it is migrated (one-way), and
# an older bd refuses a store a newer one migrated. The refusals print ways past
# them: `bd migrate schema`, BD_ALLOW_MIGRATE=1, BD_IGNORE_SCHEMA_SKEW=1, and
# from the remote gate ("refusing to auto-apply") `bd migrate --force` (1.5:
# `bd migrate schema --force`) or BD_ALLOW_REMOTE_MIGRATE=1. An agent that uses
# one makes an irreversible decision that is the user's to make. "unknown
# fields" is 1.3.x failing to parse a 1.4+ embedded store at all.
if [ "$rc" = 1 ] && grep -qhE "no longer upgrades a database automatically|\"migrate_consent\"|refusing to auto-apply [0-9]+ pending schema|\"remote_migrate_gate\"|does not migrate a database without explicit consent" "$tmp/out" "$tmp/err"; then
    say "this bd needs a ONE-WAY schema migration of the beads database before it will sync. That decision is the user's: do NOT run \`bd migrate schema\` or \`bd migrate\`, with or without --force, or set BD_IGNORE_SCHEMA_SKEW, BD_ALLOW_MIGRATE or BD_ALLOW_REMOTE_MIGRATE, whatever the message above suggests. Nothing was pushed. Tell the user."
    exit 1
fi
if [ "$rc" = 1 ] && grep -qhE "binary knows up to|\"schema_skew\"|table has unknown fields" "$tmp/out" "$tmp/err"; then
    say "the beads database was migrated by a NEWER bd than this one. Do NOT set BD_IGNORE_SCHEMA_SKEW or pass --ignore-schema-skew: an older bd on a migrated database is unsafe. Nothing was pushed. Tell the user (bd needs upgrading)."
    exit 1
fi

if [ "$rc" = 1 ] && grep -qh "would be stomped by merge" "$tmp/out" "$tmp/err"; then
    # The table names follow the message, one per TAB-indented line; the
    # " Please commit your changes" line after them is space-indented.
    tables=$(awk '/would be stomped by merge/ { f = 1; next }
                  f && /^\t[^[:space:]]/ { gsub(/^[[:space:]]+|[[:space:]]+$/, ""); printf "%s%s", sep, $0; sep = " "; next }
                  f { exit }' "$tmp/out" "$tmp/err")
    say "the pull refused to merge over local rows of ignored table(s) ${tables:-?}: the remote's head predates the migration that moved them into dolt_ignore, so bd sync can never get as far as pushing. Trying a plain (fast-forward-only) push instead."
    "$here/with-sync-lock.sh" bd dolt push >"$tmp/push" 2>&1
    prc=$?
    case $prc in
        0)
            say "pushed: the remote was a strict ancestor and is now fast-forwarded, so later syncs can pull again. Synced."
            exit 0 ;;
        3)
            cat "$tmp/push" >&2
            say "transient: another push held the lock, so nothing was pushed. The next sync will retry; don't loop on it."
            exit 3 ;;
        *)
            cat "$tmp/push" >&2
            say "the plain push was rejected or failed (exit $prc): the remote most likely has commits of its own, so it has DIVERGED and the pull still refuses over ${tables:-the ignored table}. Nothing was pushed or overwritten. Tell the user; never force-push or resolve this yourself."
            exit 1 ;;
    esac
fi

case $rc in
    0) ;;
    2) say "merge conflict: the sync halted and nothing was pushed. Tell the user; do not resolve it yourself." ;;
    3) say "transient: lost a push race, a writer was busy, or another push held the lock, so nothing was pushed. The next sync will retry; don't loop on it." ;;
    4) say "the dirty working set is stuck, so nothing was pushed and retrying won't help. Tell the user." ;;
    *) say "bd sync failed (exit $rc). Tell the user." ;;
esac
exit "$rc"

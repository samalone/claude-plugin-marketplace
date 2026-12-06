#!/usr/bin/env sh
#
# PreToolUse hook (Edit|Write): make sure the /pqc:migration skill is loaded
# before the first edit in a session that touches public-key cryptography.
#
# Why deny instead of additionalContext: the hooks reference places a
# PreToolUse hook's additionalContext "next to the tool result", so the model
# reads it only after the edit has gone through. The skill must be read BEFORE
# the edit, so the first matching edit is denied with a reason telling the
# model to load the skill and retry. A per-session marker is written at the same
# moment, so the retry, and every later crypto edit in that session, passes
# silently. The block costs one round trip per session.
#
# Run with --skill-loaded as a PostToolUse hook on Skill, it writes the marker
# without output when the skill loaded was pqc:migration, so an agent that
# loaded the skill on its own (from the skill description) is never blocked.
#
# Silent (exit 0, no output, normal permission flow) when:
#   - the edit matches nothing in patterns.ere and its path is not a key or
#     crypto config file;
#   - this session has already been gated once;
#   - PQC_GATE=off is set in the environment.
#
# The hook greps the raw hook JSON rather than parsing it, so there is no jq
# dependency. The \n and \t escapes are turned into spaces first: otherwise
# "\nRSA" reads as the word "nRSA" and the \b boundaries miss it.

set -u

input=$(cat 2>/dev/null || true)

[ "${PQC_GATE:-}" = off ] && exit 0

dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
patterns="$dir/patterns.ere"
[ -f "$patterns" ] || exit 0

session=$(printf '%s' "$input" |
	sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' |
	head -n 1 | tr -cd 'A-Za-z0-9_-')
[ -n "$session" ] || session=unknown

marker_dir="${TMPDIR:-/tmp}/claude-pqc-gate"
marker="$marker_dir/$session"

if [ "${1:-}" = --skill-loaded ]; then
	case "$input" in
	*'"pqc:migration"'*) mkdir -p "$marker_dir" 2>/dev/null && : >"$marker" 2>/dev/null ;;
	esac
	exit 0
fi

[ -e "$marker" ] && exit 0

# Only the tool input matters; drop transcript_path/cwd so a project path that
# happens to contain "openssl" does not trip the gate.
tool_input=$(printf '%s' "$input" |
	sed -e 's/"transcript_path"[[:space:]]*:[[:space:]]*"[^"]*"//' \
		-e 's/"cwd"[[:space:]]*:[[:space:]]*"[^"]*"//' \
		-e 's/\\[nt]/ /g')

hit=$(printf '%s\n' "$tool_input" | grep -oEf "$patterns" 2>/dev/null | head -n 1)

if [ -z "$hit" ]; then
	path=$(printf '%s' "$input" |
		sed -n 's/.*"file_path"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' |
		head -n 1 |
		sed 's|\\\\|/|g; s|\\|/|g')
	# On Windows, file_path arrives with backslash separators (JSON-escaped as
	# \\), even under Git Bash. Normalize to / so the patterns below match.
	case "$path" in
	*.pem | *.crt | *.cer | *.key | *.pub | *.p12 | *.pfx | *.csr | *.snk | \
		*/sshd_config | */ssh_config | */sshd_config.d/* | */ssh_config.d/* | \
		*/authorized_keys | */known_hosts)
		hit="file ${path##*/}"
		;;
	esac
fi

[ -n "$hit" ] || exit 0

mkdir -p "$marker_dir" 2>/dev/null && : >"$marker" 2>/dev/null
# If the marker cannot be written, fall through to silence rather than block
# every crypto edit for the rest of the session.
[ -e "$marker" ] || exit 0

# Keep the matched text JSON-safe.
hit=$(printf '%s' "$hit" | tr -d '"\134' | cut -c1-60)

cat <<EOF
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"This edit touches public-key cryptography (matched: ${hit}). The pqc plugin requires the /pqc:migration skill to be loaded before the first such edit in a session, because its guidance on the December 2026 cryptography disclosures postdates model training. Load it with the Skill tool (pqc:migration), apply its guidance, then retry the edit. Retries and later edits in this session are not blocked."}}
EOF
exit 0

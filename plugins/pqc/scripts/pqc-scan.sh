#!/usr/bin/env sh
#
# Inventory candidate public-key cryptography in a source tree, for the
# /pqc:migration audit. Prints file:line:text for every line matching the
# plugin's pattern list (the same list the PreToolUse gate uses), then lists
# key and crypto-config files by name.
#
# Usage: pqc-scan.sh [dir]   (default: the current directory)
#
# It over-matches on purpose: read the hits, don't count them. Dependency
# directories and build output are skipped.

set -eu

root=${1:-.}
dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
patterns="$dir/patterns.ere"

prune='-name .git -o -name node_modules -o -name .build -o -name build -o -name DerivedData -o -name vendor -o -name Pods -o -name Carthage -o -name .venv -o -name venv -o -name dist -o -name target -o -name .beads -o -name __pycache__ -o -name bin -o -name obj -o -name packages -o -name .vs -o -name artifacts -o -name TestResults'

# Connection strings match the TLS patterns (Encrypt=...), and test code often
# carries credentials in them. Mask the values so they never reach the
# agent's context or a pasted report.
redact() {
	sed -E 's/((Password|PASSWORD|password|Pwd|PWD|pwd|User ID|User Id|UID|Uid|AccountKey|SharedAccessKey)[[:space:]]*=[[:space:]]*)[^;"'"'"'<]*/\1<redacted>/g'
}

echo "## Lines matching public-key crypto patterns"
# shellcheck disable=SC2086
# One grep per batch of files, not one per file: process creation is slow
# under Git Bash on Windows, where the per-file loop took minutes.
find "$root" \( $prune \) -prune -o -type f -size -2M -print0 2>/dev/null |
	xargs -0 grep -IHnEf "$patterns" 2>/dev/null |
	redact || true

echo
echo "## Key, certificate and SSH config files"
# shellcheck disable=SC2086
find "$root" \( $prune \) -prune -o -type f \( \
	-name '*.pem' -o -name '*.crt' -o -name '*.cer' -o -name '*.key' -o \
	-name '*.pub' -o -name '*.p12' -o -name '*.pfx' -o -name '*.csr' -o -name '*.snk' -o \
	-name 'sshd_config' -o -name 'ssh_config' -o -name 'authorized_keys' -o \
	-name 'known_hosts' \) -print 2>/dev/null

#!/usr/bin/env bats
#
# pqc-gate.sh: the PreToolUse hook that makes an agent load /pqc:migration
# before its first public-key-crypto edit of a session. Pure shell, no bd, so
# this runs in well under a second.

GATE="$BATS_TEST_DIRNAME/../plugins/pqc/scripts/pqc-gate.sh"
SCAN="$BATS_TEST_DIRNAME/../plugins/pqc/scripts/pqc-scan.sh"

setup() {
    export TMPDIR="$BATS_TEST_TMPDIR"
    unset PQC_GATE
}

# edit_json <session> <file_path> <new_string>
edit_json() {
    jq -cn --arg s "$1" --arg p "$2" --arg n "$3" \
        '{session_id:$s, cwd:"/work/openssl-notes", transcript_path:"/t/RSA.jsonl",
          tool_name:"Edit", tool_input:{file_path:$p, old_string:"x", new_string:$n}}'
}

@test "first crypto edit in a session is denied with a reason naming the skill" {
    run "$GATE" <<<"$(edit_json s1 /p/Keys.swift $'let a = 1\nlet k = P256.Signing.PrivateKey()')"
    [ "$status" -eq 0 ]
    [ "$(jq -r .hookSpecificOutput.permissionDecision <<<"$output")" = deny ]
    [[ "$(jq -r .hookSpecificOutput.permissionDecisionReason <<<"$output")" == *pqc:migration* ]]
}

@test "the retry and later crypto edits in the same session pass silently" {
    "$GATE" <<<"$(edit_json s2 /p/a.go 'import "crypto/ecdsa"')" >/dev/null
    run "$GATE" <<<"$(edit_json s2 /p/a.go 'import "crypto/ecdsa"')"
    [ "$status" -eq 0 ]
    [ -z "$output" ]
}

@test "a different session is gated again" {
    "$GATE" <<<"$(edit_json s3 /p/a.py 'RSA')" >/dev/null
    run "$GATE" <<<"$(edit_json s4 /p/a.py 'RSA')"
    [ "$(jq -r .hookSpecificOutput.permissionDecision <<<"$output")" = deny ]
}

@test "non-crypto edits are silent, even when cwd or transcript path match" {
    run "$GATE" <<<"$(edit_json s5 /p/README.md 'a conversation about personas and versatile parsers')"
    [ "$status" -eq 0 ]
    [ -z "$output" ]
    [ ! -e "$TMPDIR/claude-pqc-gate/s5" ]
}

@test "a token after an escaped newline still matches" {
    run "$GATE" <<<"$(edit_json s6 /p/a.txt $'line\nssh-ed25519 AAAA')"
    [ "$(jq -r .hookSpecificOutput.permissionDecision <<<"$output")" = deny ]
}

@test "key and SSH config files are gated by path alone" {
    run "$GATE" <<<"$(edit_json s7 /etc/ssh/sshd_config 'Port 22')"
    [ "$(jq -r .hookSpecificOutput.permissionDecision <<<"$output")" = deny ]
}

@test "PQC_GATE=off disables the gate" {
    PQC_GATE=off run "$GATE" <<<"$(edit_json s8 /p/a.swift 'Curve25519.KeyAgreement')"
    [ -z "$output" ]
}

@test "scanner reports matching lines and key files, skipping node_modules" {
    mkdir -p "$BATS_TEST_TMPDIR/proj/node_modules/x" "$BATS_TEST_TMPDIR/proj/src"
    echo 'key := ed25519.GenerateKey; import "crypto/ed25519"' > "$BATS_TEST_TMPDIR/proj/src/k.go"
    echo 'crypto/rsa' > "$BATS_TEST_TMPDIR/proj/node_modules/x/i.js"
    touch "$BATS_TEST_TMPDIR/proj/server.pem"
    run "$SCAN" "$BATS_TEST_TMPDIR/proj"
    [ "$status" -eq 0 ]
    [[ "$output" == *src/k.go:1:* ]]
    [[ "$output" == *server.pem* ]]
    [[ "$output" != *node_modules* ]]
}

@test "loading pqc:migration via the Skill tool pre-clears the gate" {
    jq -cn '{session_id:"s9", tool_name:"Skill", tool_input:{skill:"pqc:migration"}}' | "$GATE" --skill-loaded
    run "$GATE" <<<"$(edit_json s9 /p/a.swift 'Curve25519.KeyAgreement')"
    [ -z "$output" ]
}

@test "loading some other skill does not clear the gate" {
    jq -cn '{session_id:"s10", tool_name:"Skill", tool_input:{skill:"simplify"}}' | "$GATE" --skill-loaded
    run "$GATE" <<<"$(edit_json s10 /p/a.swift 'Curve25519.KeyAgreement')"
    [ "$(jq -r .hookSpecificOutput.permissionDecision <<<"$output")" = deny ]
}

@test "Windows backslash paths to SSH config are gated by path" {
    run "$GATE" <<<"$(edit_json s11 'C:\Users\me\.ssh\ssh_config' 'Host *')"
    [ "$(jq -r .hookSpecificOutput.permissionDecision <<<"$output")" = deny ]
}

@test "Windows backslash paths to key files are gated by path" {
    run "$GATE" <<<"$(edit_json s12 'C:\certs\server.pem' 'x')"
    [ "$(jq -r .hookSpecificOutput.permissionDecision <<<"$output")" = deny ]
}

@test "scanner masks connection-string credentials in its hits" {
    mkdir -p "$BATS_TEST_TMPDIR/proj"
    echo 'cs = "Server=db;User ID=sa;Password=hunter2;Encrypt=False"' > "$BATS_TEST_TMPDIR/proj/t.vb"
    run "$SCAN" "$BATS_TEST_TMPDIR/proj"
    [[ "$output" == *t.vb:1:* ]]
    [[ "$output" == *"Password=<redacted>"* ]]
    [[ "$output" != *hunter2* ]]
    [[ "$output" != *"=sa;"* ]]
}

@test "scanner finds the algorithms the agencies said to remove first" {
    mkdir -p "$BATS_TEST_TMPDIR/proj"
    echo 'ike = aes256-sha256-modp2048s256!' > "$BATS_TEST_TMPDIR/proj/swan.conf"
    echo 'openssl dhparam -dsaparam 2048' > "$BATS_TEST_TMPDIR/proj/dh.sh"
    echo '<enclosure sparkle:dsaSignature="AAAA"/>' > "$BATS_TEST_TMPDIR/proj/appcast.xml"
    echo 'use bls12_381::pairing;' > "$BATS_TEST_TMPDIR/proj/p.rs"
    echo 'the tables blur and blast past the kiosk' > "$BATS_TEST_TMPDIR/proj/plain.txt"
    run "$SCAN" "$BATS_TEST_TMPDIR/proj"
    [[ "$output" == *swan.conf:1:* ]]
    [[ "$output" == *dh.sh:1:* ]]
    [[ "$output" == *appcast.xml:1:* ]]
    [[ "$output" == *p.rs:1:* ]]
    [[ "$output" != *plain.txt* ]]
}

@test "scanner skips .NET build output and finds XML-escaped keys" {
    mkdir -p "$BATS_TEST_TMPDIR/proj/bin" "$BATS_TEST_TMPDIR/proj/obj"
    echo '<value>&lt;RSAKeyValue&gt;&lt;Modulus&gt;AQAB</value>' > "$BATS_TEST_TMPDIR/proj/app.config"
    echo 'Dim b As New SqlConnectionStringBuilder(cs)' > "$BATS_TEST_TMPDIR/proj/db.vb"
    echo 'RSACryptoServiceProvider' > "$BATS_TEST_TMPDIR/proj/bin/x.vb"
    echo 'RSACryptoServiceProvider' > "$BATS_TEST_TMPDIR/proj/obj/x.vb"
    run "$SCAN" "$BATS_TEST_TMPDIR/proj"
    [[ "$output" == *app.config:1:* ]]
    [[ "$output" != *db.vb* ]]
    [[ "$output" != */bin/* ]]
    [[ "$output" != */obj/* ]]
}

#!/usr/bin/env bats
#
# Every tracked file under plugins/ must be pinned to LF by .gitattributes.
# A file with no rule checks out as CRLF on Windows (core.autocrlf=true),
# which is invisible on macOS and Linux, so assert the attribute, not the bytes.

@test "every tracked plugin file has eol=lf in .gitattributes" {
    cd "$BATS_TEST_DIRNAME/.."
    missing=$(git ls-files plugins | git check-attr --stdin eol | grep -v ': eol: lf$' || true)
    if [ -n "$missing" ]; then
        echo "No eol=lf rule for:"
        echo "$missing"
        return 1
    fi
}

#!/bin/sh
# Runs Scripts/check-dsn.sh against made-up archives: one that should pass, and the ways a DSN
# has gone missing in IAMJARL apps before.

set -u

here=$(cd "$(dirname "$0")" && pwd)
check="$here/../Scripts/check-dsn.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failures=0

# make_archive <name> [<DSN value>]: an archive whose app has that DSN, or no key at all.
make_archive() {
    app="$work/$1.xcarchive/Products/Applications/Sample.app"
    mkdir -p "$app"
    plutil -create xml1 "$app/Info.plist"
    plutil -insert CFBundleIdentifier -string com.example.sample "$app/Info.plist"
    if [ $# -eq 2 ]; then
        plutil -insert SENTRY_DSN -string "$2" "$app/Info.plist"
    fi
    echo "$work/$1.xcarchive"
}

# expect <pass|fail> <description> <archive>
expect() {
    if sh "$check" "$3" >"$work/out" 2>&1; then result=pass; else result=fail; fi
    if [ "$result" = "$1" ]; then
        echo "ok: $2"
    else
        echo "FAILED: $2 (expected $1, got $result)"
        cat "$work/out"
        failures=$((failures + 1))
    fi
    if grep -q "abc123" "$work/out"; then
        echo "FAILED: $2 printed the DSN"
        failures=$((failures + 1))
    fi
}

expect pass "a Sentry DSN passes" "$(make_archive good 'https://abc123@o123.ingest.de.sentry.io/456')"
expect fail "an archive without the key fails" "$(make_archive missing)"
expect fail "an empty DSN fails" "$(make_archive empty '')"
expect fail "a DSN an xcconfig cut at // fails" "$(make_archive cut 'https:')"
expect fail "an unresolved build setting fails" "$(make_archive unresolved '$(SENTRY_DSN)')"
expect fail "the example placeholder fails" "$(make_archive placeholder 'YOUR_SENTRY_DSN_HERE')"
expect fail "plain http fails" "$(make_archive http 'http://abc123@o123.ingest.de.sentry.io/456')"
expect fail "a DSN without a key fails" "$(make_archive nokey 'https://o123.ingest.de.sentry.io/456')"
expect fail "a DSN with a space fails" "$(make_archive space 'https://abc123@o123.ingest.de.sentry.io/456 ')"
expect fail "an archive without an app fails" "$(mkdir -p "$work/noapp.xcarchive/Products/Applications" && echo "$work/noapp.xcarchive")"

good_app="$work/good.xcarchive/Products/Applications/Sample.app"
expect pass "an .app path works as well as an archive" "$good_app"

if [ "$failures" -gt 0 ]; then
    echo "$failures check(s) failed."
    exit 1
fi
echo "All checks passed."

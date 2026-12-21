#!/bin/sh
# Fails when an archived app has no Sentry DSN, so a release can't ship without diagnostics
# and nobody notices. Reads the built app's Info.plist, not the build setting: a custom
# INFOPLIST_KEY_ setting never reaches the app, and an xcconfig cuts a URL at //, and both
# looked fine at build time.
#
# Usage: check-dsn.sh <path to an .xcarchive or an .app>
#
# Apps call it from ci_scripts/ci_post_xcodebuild.sh on archive actions (see README). It never
# prints the DSN.

set -eu

KEY="SENTRY_DSN"

fail() {
    echo "error: $1" >&2
    exit 1
}

[ $# -eq 1 ] || fail "usage: check-dsn.sh <path to an .xcarchive or an .app>"
target=$1

case "$target" in
    *.app | *.app/) app=$target ;;
    *)
        # An archive holds one app under Products/Applications.
        app=$(find "$target/Products/Applications" -maxdepth 1 -name "*.app" -print 2>/dev/null | head -n 1)
        [ -n "$app" ] || fail "no app found in $target/Products/Applications."
        ;;
esac

plist="$app/Info.plist"
[ -f "$plist" ] || fail "no Info.plist in $app."

if ! dsn=$(plutil -extract "$KEY" raw -o - "$plist" 2>/dev/null); then
    fail "$KEY is missing from $(basename "$app")'s Info.plist. Diagnostics would be off in this build."
fi

# https://<key>@<host>/<project>, with no spaces. An xcconfig that read // as a comment leaves
# "https:", and an unresolved build setting leaves "\$(SENTRY_DSN)".
case "$dsn" in
    *[[:space:]]*) ok=no ;;
    https://?*@?*/?*) ok=yes ;;
    *) ok=no ;;
esac
[ "$ok" = yes ] || fail "$KEY in $(basename "$app")'s Info.plist isn't a Sentry URL (https://<key>@<host>/<project>). Diagnostics would be off in this build."

echo "$KEY in $(basename "$app") is a Sentry URL."

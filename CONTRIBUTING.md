# Contributing to IAMJARL Diagnostics

This package is the diagnostics setup IAMJARL's apps share. Issues and pull requests are welcome,
with one rule above the rest: nothing may leave the device that the apps' privacy texts don't
already promise.

## Reporting issues

[Open an issue](https://github.com/JarlLyng/iamjarl-diagnostics/issues/new/choose) with the
package version and the steps that show the problem. Don't paste a DSN, an auth token or a full
envelope. Security issues go through [SECURITY.md](SECURITY.md).

## Proposing changes

1. Fork the repo and make the change.
2. Run the tests:
   ```bash
   swift test
   sh Tests/check-dsn-test.sh
   ```
3. A change to what is sent, or a sentry-cocoa upgrade, needs the envelope test in the README
   ("Upgrading sentry-cocoa"). Say in the pull request what it showed.
4. Add the change to `CHANGELOG.md` under "Unreleased".
5. Open a pull request.

Tests use Swift Testing (`@Test`, `@Suite`, `#expect`), not XCTest.

## Versions

[Semantic Versioning](https://semver.org/). Apps pin an exact version, so a release reaches an
app only when that app moves to it.

- **Patch:** a fix that sends the same thing.
- **Minor:** a new option, off by default, so an app that moves sends the same thing.
- **Major:** a change to what is sent or to the API. Each app's privacy text is checked before it
  moves.

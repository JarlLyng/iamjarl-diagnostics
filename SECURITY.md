# Security Policy

## Reporting a vulnerability

If you find a security issue in IAMJARL Diagnostics, please don't open a public issue. Report it
privately, either through GitHub's
[private vulnerability reporting](https://github.com/JarlLyng/iamjarl-diagnostics/security/advisories/new)
or by email to **support@iamjarl.com**.

Please include:

- What the issue is, and what it would let someone do
- Steps to reproduce
- The affected version (a tag or a commit SHA)
- How you would like to be credited, if at all

You'll get a reply within 7 days.

## Scope

In scope:

- The Swift package in `Sources/`
- The archive check in `Scripts/`
- Anything that makes an app send more than the README says: an ID that identifies a user or a
  device, or the user's own data

Out of scope:

- Vulnerabilities in sentry-cocoa or in Sentry itself: please report those to Sentry
- Vulnerabilities in Apple's platforms: please report those to Apple Product Security
- Forks of this repository

## What the package handles

The package configures sentry-cocoa inside an app. It holds no secrets: an app's DSN comes from
the app's own Info.plist at run time, and the archive check reads it without printing it. Never
put a DSN, a Sentry auth token or a captured envelope in an issue or a pull request.

# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html). Dates are tag dates.

## [Unreleased]

## [1.0.0] - unreleased

The diagnostics setup from Anvil Workout 1.11.0, made into a package the IAMJARL apps share
(Anvil-Workout#140). An app that moves to it sends what Anvil 1.11.0 sends.

### Added
- **`Diagnostics<Count>`:** one switch on a UserDefaults key the app passes in, `startIfAllowed()`
  at launch, `apply(enabled:)` from Settings, and `count(_:)` for the app's own count type.
- **The anonymous recipe:** the shared user `anonymous` on the scope and again in `beforeSend` and
  `beforeSendMetric`; no `contexts.device.id` or `contexts.app.device_app_hash`; the per-install
  container UUID replaced in stack frames, debug images and exception values; the `INSTALLATION`
  file pinned to `anonymous` before the SDK starts, so sessions carry no installation ID.
- **Release builds send no tracing, replay, profiling, screenshots or view hierarchy.**
  `isDebugBuild` is passed in by the app, and Release is the default.
- **Counts:** only the keys the app's `DiagnosticsCount` type declares, plus the SDK's version, OS
  and device model.
- **Options the app sets:** sessions, MetricKit, ignored system errors, and an environment
  override for Mac apps.
- **The DSN:** read from the Info.plist key `SENTRY_DSN`, used only when it is a Sentry URL, with
  one log line in Debug builds when it isn't.
- **`Scripts/check-dsn.sh`:** fails an Xcode Cloud archive whose app has no Sentry URL in its
  Info.plist, without printing the DSN.
- **sentry-cocoa pinned to exactly 9.34.0.**

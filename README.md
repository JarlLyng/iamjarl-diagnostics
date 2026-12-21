# IAMJARL Diagnostics

Anonymous crash reports and feature counts for IAMJARL's apps, set up once.

IAMJARL's apps send a few diagnostics to Sentry so crashes can be found and fixed: crash, hang and error reports, Apple's MetricKit diagnostics, crash-free sessions per version, and a handful of counts of features being used. This package is that setup, shared, so every app sends the same thing and no app's copy drifts. Nothing in it identifies the person or their device: every install of every app reports as the same user, `anonymous`, and nothing from the user's own data is sent. The user can turn it all off with one switch.

## For developers

<p>
  <a href="https://madebyhuman.iamjarl.com"><picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://madebyhuman.iamjarl.com/badges/co-created-white.svg">
    <img src="https://madebyhuman.iamjarl.com/badges/co-created-black.svg" alt="Co-created with AI" width="120" height="40"></picture></a>
  <a href="https://github.com/JarlLyng/iamjarl-diagnostics/actions/workflows/ci.yml"><img src="https://github.com/JarlLyng/iamjarl-diagnostics/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/JarlLyng/iamjarl-diagnostics" alt="MIT License"></a>
</p>

A Swift package on top of [sentry-cocoa](https://github.com/getsentry/sentry-cocoa), pinned to one exact version (9.34.0). iOS 15 and macOS 12 or later, the SDK's own floors.

### What it sends, and what it never sends

Anonymous is a recipe, not Sentry's default. Out of the box sentry-cocoa sends a random installation ID as the user, as every session's `did` and on every metric, plus a hash of the vendor ID on every event. The package changes that:

- **One shared user.** `anonymous` is on the scope before anything starts, and `beforeSend` and `beforeSendMetric` set it again.
- **No device IDs.** `beforeSend` drops `contexts.device.id` and `contexts.app.device_app_hash`, and replaces the per-install container UUID in stack frames, debug images and exception values with a fixed one.
- **Sessions without an installation ID.** sentry-cocoa takes every session's `did` from an `INSTALLATION` file in its cache, so the package writes `anonymous` into that file before the SDK starts.
- **Counts carry only fixed values.** A count's attributes are limited to the keys its app declares, plus the SDK's version, OS and device model. Everything else, `user.id` included, is dropped on the device.
- **Nothing extra in Release builds.** No performance tracing, replay, profiling, screenshots or view hierarchy. `sendDefaultPii` is off.
- **`production` only from the App Store.** Debug, simulator and TestFlight builds report as `development` or `testflight`.

Random IDs remain: every session has a random `sid`, and reports and counts carry the launch's random `trace_id`. Both are new on every launch. So an app's privacy text says nothing identifies the user or the device, never that there is no ID at all.

What an app sends is still the app's promise. Its privacy policy, `PrivacyInfo.xcprivacy` and App Store label describe what this package sends, so a change here is a change to every app that uses it.

### Adopting it in an app

**1. Add the package**, at an exact version: in Xcode, File → Add Package Dependencies, `https://github.com/JarlLyng/iamjarl-diagnostics`, Dependency Rule "Exact Version". Link the `IAMJARLDiagnostics` product to the app target.

**2. Put the DSN in the app's Info.plist** under the key `SENTRY_DSN`, as `$(SENTRY_DSN)`, in an Info.plist file. Xcode's generated Info.plist takes only the `INFOPLIST_KEY_` settings Apple lists, so a custom `INFOPLIST_KEY_SENTRY_DSN` setting never reaches the app. The build setting comes from a gitignored xcconfig. An xcconfig reads `//` as a comment, so write the DSN there with `/$()/`:

```
SENTRY_DSN = https:/$()/<key>@<host>/<project>
```

**3. Give Xcode Cloud the DSN.** Add `SENTRY_DSN` to the workflow's environment variables as a secret, and have `ci_scripts/ci_post_clone.sh` write it into the xcconfig with the same escape. [Anvil Workout's `ci_post_clone.sh`](https://github.com/JarlLyng/Anvil-Workout/blob/main/ci_scripts/ci_post_clone.sh) does exactly this.

**4. Stop an archive without a DSN.** Add `ci_scripts/ci_post_xcodebuild.sh` and make it executable. It runs the package's `check-dsn.sh` on every archive, and the build fails when the archived app's Info.plist has no Sentry URL:

```sh
#!/bin/sh
# Stop an archive that would ship without diagnostics (iamjarl-diagnostics).
set -eu
[ "${CI_XCODEBUILD_ACTION:-}" = "archive" ] || exit 0

check="$CI_DERIVED_DATA_PATH/SourcePackages/checkouts/iamjarl-diagnostics/Scripts/check-dsn.sh"
if [ ! -f "$check" ]; then
    check=$(find "$CI_DERIVED_DATA_PATH" -path "*/checkouts/iamjarl-diagnostics/Scripts/check-dsn.sh" -print 2>/dev/null | head -n 1)
fi
if [ -z "$check" ] || [ ! -f "$check" ]; then
    echo "error: iamjarl-diagnostics' check-dsn.sh wasn't found under CI_DERIVED_DATA_PATH."
    exit 1
fi
sh "$check" "$CI_ARCHIVE_PATH"
```

It never prints the DSN. Locally, run it on any archive or app: `sh Scripts/check-dsn.sh MyApp.xcarchive`.

**5. Declare the app's counts** as a type of its own. The attribute values are fixed values, never the user's data:

```swift
import IAMJARLDiagnostics

enum AppCount: DiagnosticsCount {
    case workoutFinished
    case setCompleted(from: String)   // "phone" or "watch"

    static let attributeKeys: Set<String> = ["source"]

    var name: String {
        switch self {
        case .workoutFinished: "workout.finished"
        case .setCompleted: "set.completed"
        }
    }

    var attributes: [String: String] {
        switch self {
        case .workoutFinished: [:]
        case .setCompleted(let source): ["source": source]
        }
    }
}
```

**6. Start it at launch, and wire the switch.** Keep an existing app's UserDefaults key, or installs that turned diagnostics off would start sending again.

```swift
let diagnostics = Diagnostics<AppCount>(DiagnosticsOptions(
    preferenceKey: "diagnosticsEnabled",
    isDebugBuild: isDebugBuild,          // true under #if DEBUG
    ignoredErrors: [.codes([11], in: "com.apple.healthkit")]
))

diagnostics.startIfAllowed()             // in the app's init, before anything can fail
diagnostics.apply(enabled: isOn)         // from the Settings switch
diagnostics.count(.workoutFinished)
```

`isDebugBuild` is passed in because the package isn't always compiled with the app's build configuration. Left out, it means Release behaviour. Sessions and MetricKit are on unless the app turns them off in `DiagnosticsOptions`, and `ignoredErrors` drops system errors the app can't act on before they leave the device.

The DSN check at launch is the same as the archive check, and it also accepts plain `http` to `127.0.0.1` or `localhost` for the envelope test. In Debug builds the package logs once why Sentry didn't start.

### Mac apps

The package builds and its tests run on macOS, but the recipe was written for iOS. A Mac app passes its own `environment`: a Mac TestFlight build has an ordinary receipt, so the receipt can't tell TestFlight from the App Store there. The home folder in a Mac app's paths carries the account name, and the package doesn't redact it yet.

### Upgrading sentry-cocoa

Two parts of the recipe lean on SDK internals: the `INSTALLATION` file and the user the SDK fills in. So an upgrade is a deliberate change, never a resolver's choice, and it needs an envelope test in one app before a release:

1. Run a small HTTP server on `127.0.0.1` that saves each POST body, gunzipped.
2. Build the app Release for a simulator with `SENTRY_DSN=http://test@127.0.0.1:<port>/1`, over an install whose `Library/Caches/INSTALLATION` holds a random ID.
3. Make it crash once, then launch it again, capture a message and a count, and send it to the background so the session ends and the counts flush.
4. Search every saved envelope for the old installation ID and for `device_app_hash`, and check that `user`, each count's attributes and the session's `did` say `anonymous`.

Last run: sentry-cocoa 9.34.0, in Anvil Workout.

### Development

```bash
swift test                    # the recipe's tests, on macOS
sh Tests/check-dsn-test.sh    # the archive check against made-up archives
```

CI also runs the tests on an iOS simulator, where the screenshot, view hierarchy and replay settings exist.

### License

[MIT](LICENSE). It covers the code, not the IAMJARL name or brand.

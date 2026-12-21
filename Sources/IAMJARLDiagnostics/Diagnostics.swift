//
//  Diagnostics.swift
//  IAMJARLDiagnostics
//
//  Everything an IAMJARL app sends to Sentry, and the user's switch to turn it off.
//
//  Anonymous diagnostics only: crash, hang and error reports, MetricKit's diagnostics,
//  crash-free sessions, and a few counts of features being used. Anonymous is a recipe, not
//  Sentry's default. Out of the box sentry-cocoa sends a random installation ID as the user,
//  as every session's `did` and on every metric, plus a hash of the vendor ID on every event.
//  Everything here exists so that no ID leaves the device: one shared user, `anonymous`, on
//  every install of every app.
//
//  No performance tracing, replay or profiling on real users, no screenshots or view
//  hierarchy in release builds, and nothing from the user's own data in breadcrumbs, events
//  or counts. Each app's privacy policy and PrivacyInfo.xcprivacy promise what this package
//  sends, so a change here is a change to every app's promise.
//

import Foundation
@preconcurrency import Sentry

/// One app's diagnostics: its switch, its counts and its options.
///
/// An app keeps one value, usually a static constant, and calls ``startIfAllowed(defaults:bundle:)``
/// once at launch and ``apply(enabled:)`` from its Settings switch.
public struct Diagnostics<Count: DiagnosticsCount>: Sendable {

    public let options: DiagnosticsOptions

    public init(_ options: DiagnosticsOptions) {
        self.options = options
    }

    // MARK: - The switch

    /// Whether the user allows diagnostics. Unset means on: the switch is an opt-out, so
    /// existing installs keep reporting until someone turns it off. One switch covers
    /// reports, sessions and counts.
    public func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: options.preferenceKey) as? Bool ?? true
    }

    /// Called once at launch. Starts Sentry only if the app has a valid DSN and the user has
    /// not turned diagnostics off.
    @MainActor
    public func startIfAllowed(defaults: UserDefaults = .standard, bundle: Bundle = .main) {
        guard isEnabled(in: defaults) else { return }
        start(bundle: bundle)
    }

    /// Applies the Settings switch straight away rather than at the next launch, so turning it
    /// off stops everything in the session where the user made the choice. The last thing sent
    /// is the SDK's note that the running session has ended.
    @MainActor
    public func apply(enabled: Bool, bundle: Bundle = .main) {
        if enabled {
            start(bundle: bundle)
        } else if SentrySDK.isEnabled {
            SentrySDK.close()
        }
    }

    // MARK: - Counts

    /// Counts one use of a feature. Only the count's name and the attributes its type allows
    /// are sent. Does nothing when the switch is off or there is no DSN, because the SDK isn't
    /// running then.
    public func count(_ count: Count) {
        guard SentrySDK.isEnabled else { return }
        var attributes: [String: any SentryAttributeValue] = [:]
        for (key, value) in count.attributes where Count.attributeKeys.contains(key) {
            attributes[key] = value
        }
        SentrySDK.metrics.count(count.name, value: 1, options: SentryMetricOptions(attributes: attributes))
    }

    // MARK: - Starting

    @MainActor
    private func start(bundle: Bundle) {
        guard !SentrySDK.isEnabled, !DiagnosticsRecipe.isRunningTests else { return }
        guard let dsn = DiagnosticsRecipe.dsn(in: bundle) else {
            if options.isDebugBuild { DSNWarning.logOnce(bundle: bundle) }
            return
        }
        let sentryOptions = makeSentryOptions(dsn: dsn)
        DiagnosticsRecipe.pinInstallationID(cacheDirectoryPath: sentryOptions.cacheDirectoryPath)
        SentrySDK.start(options: sentryOptions)
    }

    /// The options ``startIfAllowed(defaults:bundle:)`` starts Sentry with. Public so an app's
    /// tests can check what its builds would send without starting the SDK.
    ///
    /// `nonisolated` in effect: Sentry calls the callbacks set here, such as `beforeSend`, from
    /// its own queues.
    public func makeSentryOptions(dsn: String) -> Options {
        let sentryOptions = Options()
        sentryOptions.dsn = dsn
        sentryOptions.environment = options.environment
            ?? DiagnosticsRecipe.environment(isDebugBuild: options.isDebugBuild)

        // The shared user is on the scope before any integration starts, so no event, crash
        // report or metric falls back to the installation ID. beforeSend and beforeSendMetric
        // below make sure of it.
        sentryOptions.initialScope = { scope in
            scope.setUser(User(userId: DiagnosticsRecipe.anonymousUser))
            return scope
        }
        sentryOptions.sendDefaultPii = false

        // Crash-free sessions per version. A session carries a release, an environment, a
        // status and the pinned `did`, no installation ID (see pinInstallationID).
        sentryOptions.enableAutoSessionTracking = options.sessions

        // Apple's own hang, CPU and disk-write diagnostics.
        sentryOptions.enableMetricKit = options.metricKit

        // Client reports tell Sentry how many events the SDK discarded. Not needed.
        sentryOptions.sendClientReports = false

        if options.isDebugBuild {
            sentryOptions.debug = true
            sentryOptions.tracesSampleRate = 1.0
            #if canImport(UIKit)
            sentryOptions.attachScreenshot = true
            sentryOptions.attachViewHierarchy = true
            #endif
            // A paused debugger is indistinguishable from a hung main thread, so a Debug build
            // reports every breakpoint as an app hang. Release builds keep hang detection.
            sentryOptions.enableAppHangTracking = false
        } else {
            // No performance tracing, replay or profiling on real users, and no screenshot or
            // view hierarchy, which can capture on-screen data. Replay and profiling are off by
            // default in sentry-cocoa 9; they are set here so a new default can't turn them on.
            sentryOptions.debug = false
            sentryOptions.tracesSampleRate = 0
            sentryOptions.configureProfiling = nil
            #if canImport(UIKit)
            sentryOptions.attachScreenshot = false
            sentryOptions.attachViewHierarchy = false
            #endif
            #if os(iOS)
            sentryOptions.sessionReplay.sessionSampleRate = 0
            sentryOptions.sessionReplay.onErrorSampleRate = 0
            #endif
        }

        let allowedMetricAttributes = DiagnosticsRecipe.sdkMetricAttributes.union(Count.attributeKeys)
        sentryOptions.beforeSendMetric = { metric in
            DiagnosticsRecipe.anonymize(metric, keeping: allowedMetricAttributes)
        }

        // In sentry-cocoa 9 transactions pass through beforeSend too (beforeSendTransaction
        // arrives in 10), so this one callback covers errors, crashes, MetricKit and traces.
        let ignoredErrors = options.ignoredErrors
        sentryOptions.beforeSend = { event in
            DiagnosticsRecipe.anonymize(event)
            if let exception = event.exceptions?.first, let type = exception.type,
               ignoredErrors.contains(where: { $0.matches(type: type, value: exception.value) }) {
                return nil
            }
            return event
        }
        return sentryOptions
    }
}

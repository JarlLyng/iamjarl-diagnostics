//
//  DiagnosticsRecipe.swift
//  IAMJARLDiagnostics
//
//  The parts of the recipe that are the same in every app. Each is a plain function, so it
//  can be tested without starting the SDK.
//

import Foundation
import os
import Sentry

public enum DiagnosticsRecipe {

    // MARK: - The DSN

    /// The Info.plist key every app keeps its DSN in. A custom key goes in an Info.plist file:
    /// Xcode's generated Info.plist takes only the `INFOPLIST_KEY_` settings Apple lists, so a
    /// custom `INFOPLIST_KEY_` setting never reaches the app.
    public static let dsnInfoPlistKey = "SENTRY_DSN"

    /// The bundle's DSN, or `nil` when it is missing or isn't a Sentry URL.
    public static func dsn(in bundle: Bundle) -> String? {
        guard let value = bundle.object(forInfoDictionaryKey: dsnInfoPlistKey) as? String,
              isSentryDSN(value) else { return nil }
        return value
    }

    /// Whether the value looks like a Sentry DSN: `https://<key>@<host>/<project>`. An xcconfig
    /// reads `//` as a comment, so a DSN passed through one unescaped arrives as `https:` and
    /// fails here. Plain `http` is accepted for the Mac itself only, where the envelope test
    /// runs its server.
    public static func isSentryDSN(_ value: String) -> Bool {
        guard let url = URL(string: value),
              let scheme = url.scheme?.lowercased(),
              let host = url.host, !host.isEmpty,
              let key = url.user, !key.isEmpty,
              url.path.count > 1 else { return false }
        if scheme == "https" { return true }
        return scheme == "http" && ["127.0.0.1", "localhost", "::1"].contains(host)
    }

    // MARK: - The shared user

    /// The one user every install of every app reports as.
    public static let anonymousUser = "anonymous"

    /// For errors, crashes, MetricKit diagnostics and transactions: the shared user, no device
    /// ID or vendor-ID hash, and no per-install container path. The SDK fills in the
    /// installation ID as the user before this runs when no user is set, so the user is
    /// overwritten rather than checked.
    @discardableResult
    public static func anonymize(_ event: Event) -> Event {
        event.user = User(userId: anonymousUser)
        if var context = event.context {
            context["app"]?.removeValue(forKey: "device_app_hash")
            context["device"]?.removeValue(forKey: "id")
            event.context = context
        }

        let stacktraces = (event.threads ?? []).map(\.stacktrace)
            + (event.exceptions ?? []).map(\.stacktrace)
            + [event.stacktrace]
        for frame in stacktraces.compactMap({ $0 }).flatMap(\.frames) {
            if let package = frame.package { frame.package = redactContainerPaths(package) }
        }
        for image in event.debugMeta ?? [] {
            if let codeFile = image.codeFile { image.codeFile = redactContainerPaths(codeFile) }
        }
        for exception in event.exceptions ?? [] {
            if let value = exception.value { exception.value = redactContainerPaths(value) }
        }
        return event
    }

    /// The UUID that replaces the container's own in every path.
    public static let fixedContainerID = "00000000-0000-0000-0000-000000000000"

    /// An iOS app's containers sit at `/var/containers/Bundle/Application/<UUID>/` and
    /// `/Data/Application/<UUID>/`, a UUID that differs on every install and changes with each
    /// update. Stack frames and debug images carry the bundle path, so the UUID is replaced with
    /// a fixed one. The rest of the path stays, so Sentry still recognises the app's own frames.
    public static func redactContainerPaths(_ text: String) -> String {
        text.replacingOccurrences(
            of: "/Application/[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}/",
            with: "/Application/\(fixedContainerID)/",
            options: .regularExpression
        )
    }

    // MARK: - Counts

    /// The SDK's own metric attributes that may stay: version, OS and device model. Anything
    /// else the SDK adds, `user.id` included, is dropped before sending.
    public static let sdkMetricAttributes: Set<String> = [
        "sentry.sdk.name", "sentry.sdk.version", "sentry.environment", "sentry.release",
        "os.name", "os.version", "device.brand", "device.model", "device.family",
    ]

    public static func anonymize(_ metric: SentryMetric, keeping allowed: Set<String>) -> SentryMetric {
        var metric = metric
        metric.attributes = allowedAttributes(metric.attributes, keeping: allowed)
        return metric
    }

    /// The metric attributes that may leave the device. Separate from `anonymize` so it can be
    /// tested: only the SDK creates `SentryMetric` values.
    public static func allowedAttributes<Value>(_ attributes: [String: Value], keeping allowed: Set<String>) -> [String: Value] {
        attributes.filter { allowed.contains($0.key) }
    }

    // MARK: - Sessions

    /// Sessions can't be given a user: sentry-cocoa sets every session's `did` from the
    /// INSTALLATION file in its cache directory, and writes a random UUID there when the file
    /// is missing. Writing the shared user into the file before the SDK starts makes every
    /// install report the same `did`. Checked against an outgoing session envelope with
    /// sentry-cocoa 9.34.0; check again after every SDK upgrade (README, "Upgrading sentry-cocoa").
    public static func pinInstallationID(cacheDirectoryPath: String) {
        let directory = URL(fileURLWithPath: cacheDirectoryPath)
        let url = directory.appendingPathComponent("INSTALLATION")
        let pinned = Data(anonymousUser.utf8)
        guard (try? Data(contentsOf: url)) != pinned else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? pinned.write(to: url, options: .atomic)
    }

    // MARK: - The environment

    /// `production` only for App Store builds, so Debug, simulator and TestFlight runs are never
    /// read as real crashes. On iOS a TestFlight install carries a sandbox receipt.
    public static func environment(isDebugBuild: Bool) -> String {
        #if targetEnvironment(simulator)
        let isSimulator = true
        #else
        let isSimulator = false
        #endif
        return environment(isDebugBuild: isDebugBuild, isSimulator: isSimulator, receiptURL: Bundle.main.appStoreReceiptURL)
    }

    static func environment(isDebugBuild: Bool, isSimulator: Bool, receiptURL: URL?) -> String {
        if isDebugBuild || isSimulator { return "development" }
        return receiptURL?.lastPathComponent == "sandboxReceipt" ? "testflight" : "production"
    }

    // MARK: - Breadcrumbs

    /// A breadcrumb that carries a message and nothing else: no names, no numbers. Breadcrumbs
    /// ride on every report, so a report says what the app was doing, not what the user did.
    public static func breadcrumb(_ message: String, category: String) -> Breadcrumb {
        let crumb = Breadcrumb(level: .info, category: category)
        crumb.message = message
        return crumb
    }

    // MARK: - Tests

    /// An app's unit tests run inside the app, which would otherwise start Sentry with the
    /// developer's DSN on every test run and send sessions and counts from the test harness.
    public static var isRunningTests: Bool {
        let environment = ProcessInfo.processInfo.environment
        return environment["XCTestConfigurationFilePath"] != nil
            || environment["XCTestSessionIdentifier"] != nil
    }
}

/// Says once per launch, in Debug builds only, why Sentry didn't start.
enum DSNWarning {
    private static let logged = OnceFlag()

    static func logOnce(bundle: Bundle) {
        guard logged.setOnce() else { return }
        let found = bundle.object(forInfoDictionaryKey: DiagnosticsRecipe.dsnInfoPlistKey) == nil
            ? "is missing" : "isn't a Sentry URL (https://<key>@<host>/<project>)"
        Logger(subsystem: "IAMJARLDiagnostics", category: "dsn").warning(
            "Diagnostics are off: the Info.plist key \(DiagnosticsRecipe.dsnInfoPlistKey, privacy: .public) \(found, privacy: .public)."
        )
    }
}

/// A flag that flips once, from any thread.
final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var isSet = false

    /// `true` the first time only.
    func setOnce() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if isSet { return false }
        isSet = true
        return true
    }
}

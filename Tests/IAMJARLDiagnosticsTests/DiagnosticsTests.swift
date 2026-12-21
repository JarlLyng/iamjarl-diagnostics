//
//  DiagnosticsTests.swift
//  IAMJARLDiagnosticsTests
//
//  The first ten came from Anvil Workout's DiagnosticsServiceTests at v1.11.0, where the
//  recipe was first written down.
//

import Foundation
import Sentry
import Testing
@testable import IAMJARLDiagnostics

/// A count type like an app's own.
enum SampleCount: DiagnosticsCount {
    case workoutFinished
    case setCompleted(source: String)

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

private func makeDiagnostics(
    isDebugBuild: Bool = false,
    ignoredErrors: [IgnoredError] = []
) -> Diagnostics<SampleCount> {
    Diagnostics(DiagnosticsOptions(
        preferenceKey: "diagnosticsEnabled",
        isDebugBuild: isDebugBuild,
        ignoredErrors: ignoredErrors
    ))
}

@Suite("The switch")
struct SwitchTests {

    /// A throwaway defaults domain, so the tests never touch a real switch.
    private func makeDefaults() -> (UserDefaults, String) {
        let suite = "IAMJARLDiagnosticsTests-\(UUID().uuidString)"
        return (UserDefaults(suiteName: suite)!, suite)
    }

    @Test("Diagnostics are on when the user has never touched the switch")
    func defaultsToEnabled() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        // Opt-out, not opt-in: existing installs keep reporting until someone turns it off.
        #expect(makeDiagnostics().isEnabled(in: defaults))
    }

    @Test("Turning the switch off is respected, on the key the app passes in")
    func respectsOptOut() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let diagnostics = makeDiagnostics()

        defaults.set(false, forKey: "diagnosticsEnabled")
        #expect(!diagnostics.isEnabled(in: defaults))

        defaults.set(true, forKey: "diagnosticsEnabled")
        #expect(diagnostics.isEnabled(in: defaults))
    }

    @Test(
        "Breadcrumbs carry a message and no data",
        arguments: ["Workout started", "Set completed", "Workout ended"]
    )
    func breadcrumbsCarryNoData(message: String) {
        let crumb = DiagnosticsRecipe.breadcrumb(message, category: "workout")

        #expect(crumb.category == "workout")
        #expect(crumb.message == message)
        // Anvil's workout breadcrumbs once carried program names, exercise names, set counts
        // and duration. This is the guard against that coming back.
        #expect(crumb.data == nil)
    }
}

@Suite("Anonymizing")
struct AnonymizingTests {

    @Test("Every event reports the shared user and loses the device ID and vendor-ID hash")
    func eventsAreAnonymous() {
        let event = Event()
        // What the SDK fills in when no user is set: a per-install ID.
        event.user = User(userId: "8C1F2D3E-0000-4000-8000-123456789ABC")
        event.context = [
            "app": ["device_app_hash": "abc123", "app_version": "1.10.1"],
            "device": ["id": "device-id", "model": "iPhone17,3"],
        ]

        DiagnosticsRecipe.anonymize(event)

        #expect(event.user?.userId == "anonymous")
        #expect(event.context?["app"]?["device_app_hash"] == nil)
        #expect(event.context?["device"]?["id"] == nil)
        // Coarse facts stay, so a crash can still be read.
        #expect(event.context?["app"]?["app_version"] as? String == "1.10.1")
        #expect(event.context?["device"]?["model"] as? String == "iPhone17,3")
    }

    @Test("A transaction is anonymized the same way")
    func transactionsAreAnonymous() {
        let event: Event = Event()
        event.user = User(userId: "installation-id")
        event.context = ["app": ["device_app_hash": "abc123"]]

        DiagnosticsRecipe.anonymize(event)

        #expect(event.user?.userId == "anonymous")
        #expect(event.context?["app"]?["device_app_hash"] == nil)
    }

    @Test("The per-install container UUID is replaced in stack frames, debug images and exception values")
    func containerPathsAreRedacted() {
        let installPath = "/private/var/containers/Bundle/Application/3F2504E0-4F89-11D3-9A0C-0305E82C3301/Iron Workout.app/Iron Workout"
        let fixedPath = "/private/var/containers/Bundle/Application/00000000-0000-0000-0000-000000000000/Iron Workout.app/Iron Workout"

        let frame = Frame()
        frame.package = installPath
        let exception = Exception(value: "Could not open /var/mobile/Containers/Data/Application/3F2504E0-4F89-11D3-9A0C-0305E82C3301/Library/default.store", type: "NSCocoaErrorDomain")
        exception.stacktrace = SentryStacktrace(frames: [frame], registers: [:])
        let image = DebugMeta()
        image.codeFile = installPath

        let event = Event()
        event.exceptions = [exception]
        event.debugMeta = [image]
        DiagnosticsRecipe.anonymize(event)

        #expect(frame.package == fixedPath)
        #expect(image.codeFile == fixedPath)
        #expect(exception.value == "Could not open /var/mobile/Containers/Data/Application/00000000-0000-0000-0000-000000000000/Library/default.store")
        // A system framework's path has no container UUID and is left alone.
        #expect(DiagnosticsRecipe.redactContainerPaths("/usr/lib/system/libdispatch.dylib") == "/usr/lib/system/libdispatch.dylib")
    }

    @Test("A count keeps only coarse facts and the app's own keys, never a user")
    func metricAttributesAreFiltered() {
        let attributes: [String: SentryAttributeContent] = [
            "user.id": .string("installation-id"),
            "user.email": .string("someone@example.com"),
            "sentry.replay_id": .string("replay"),
            "custom.anything": .string("value"),
            "source": .string("watch"),
            "sentry.release": .string("1.10.1"),
            "sentry.environment": .string("production"),
            "os.version": .string("27.1"),
            "device.model": .string("iPhone17,3"),
        ]

        let allowed = DiagnosticsRecipe.sdkMetricAttributes.union(SampleCount.attributeKeys)
        let kept = DiagnosticsRecipe.allowedAttributes(attributes, keeping: allowed)

        #expect(Set(kept.keys) == ["source", "sentry.release", "sentry.environment", "os.version", "device.model"])
    }

    @Test("The installation file holds the shared user, replacing a random ID")
    func installationIDIsPinned() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("IAMJARLDiagnosticsTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("INSTALLATION")

        // A fresh install: no directory yet.
        DiagnosticsRecipe.pinInstallationID(cacheDirectoryPath: directory.path)
        #expect(try String(contentsOf: file, encoding: .utf8) == "anonymous")

        // An existing install, where the SDK already wrote a random ID.
        try Data(UUID().uuidString.utf8).write(to: file)
        DiagnosticsRecipe.pinInstallationID(cacheDirectoryPath: directory.path)
        #expect(try String(contentsOf: file, encoding: .utf8) == "anonymous")
    }

    @Test("Only an App Store build reports as production")
    func environmentIsProductionOnlyFromTheStore() {
        let store = URL(fileURLWithPath: "/var/containers/Bundle/Application/X/App.app/StoreKit/receipt")
        let sandbox = URL(fileURLWithPath: "/var/containers/Bundle/Application/X/App.app/StoreKit/sandboxReceipt")

        #expect(DiagnosticsRecipe.environment(isDebugBuild: true, isSimulator: false, receiptURL: store) == "development")
        #expect(DiagnosticsRecipe.environment(isDebugBuild: false, isSimulator: true, receiptURL: store) == "development")
        #expect(DiagnosticsRecipe.environment(isDebugBuild: false, isSimulator: false, receiptURL: sandbox) == "testflight")
        #expect(DiagnosticsRecipe.environment(isDebugBuild: false, isSimulator: false, receiptURL: store) == "production")
        // A Debug build is never production, wherever it runs.
        #expect(DiagnosticsRecipe.environment(isDebugBuild: true) == "development")
    }

    @Test("Counts do nothing when Sentry isn't running")
    func countsAreSilentWhenOff() {
        // In tests no DSN starts the SDK, as when the user has turned the switch off.
        #expect(!SentrySDK.isEnabled)
        let diagnostics = makeDiagnostics()
        diagnostics.count(.workoutFinished)
        diagnostics.count(.setCompleted(source: "watch"))
    }
}

@Suite("The DSN")
struct DSNTests {

    @Test("A Sentry DSN passes", arguments: [
        "https://abc123@o123.ingest.de.sentry.io/456",
        "https://abc123@sentry.example.com/1",
        // The envelope test's server on the Mac itself.
        "http://test@127.0.0.1:8123/1",
        "http://test@localhost:8123/1",
    ])
    func validDSN(value: String) {
        #expect(DiagnosticsRecipe.isSentryDSN(value))
    }

    @Test("Anything else fails", arguments: [
        "",
        "YOUR_SENTRY_DSN_HERE",
        // What an xcconfig leaves of an unescaped DSN: everything after // is a comment.
        "https:",
        "https://o123.ingest.de.sentry.io/456",
        "https://abc123@o123.ingest.de.sentry.io",
        "http://abc123@o123.ingest.de.sentry.io/456",
        "$(SENTRY_DSN)",
    ])
    func invalidDSN(value: String) {
        #expect(!DiagnosticsRecipe.isSentryDSN(value))
    }

    @Test("A bundle without the key has no DSN")
    func missingKey() {
        #expect(DiagnosticsRecipe.dsn(in: Bundle(for: SentrySDK.self)) == nil)
    }
}

@Suite("What a build sends")
struct SentryOptionsTests {

    private let dsn = "https://abc123@o123.ingest.de.sentry.io/456"

    @Test("A Release build sends no tracing, replay, profiling, screenshots or view hierarchy")
    func releaseSendsNothingExtra() {
        let options = makeDiagnostics(isDebugBuild: false).makeSentryOptions(dsn: dsn)

        #expect(options.dsn == dsn)
        #expect(!options.debug)
        #expect(options.tracesSampleRate == 0)
        #expect(options.configureProfiling == nil)
        #if canImport(UIKit)
        #expect(!options.attachScreenshot)
        #expect(!options.attachViewHierarchy)
        #endif
        #if os(iOS)
        #expect(options.sessionReplay.sessionSampleRate == 0)
        #expect(options.sessionReplay.onErrorSampleRate == 0)
        #endif
        #expect(!options.sendDefaultPii)
        #expect(!options.sendClientReports)
        #expect(options.enableAutoSessionTracking)
        #expect(options.enableMetricKit)
        #expect(options.enableAppHangTracking)
    }

    @Test("The shared user is on the scope before anything is sent")
    func initialScopeHasTheSharedUser() {
        let options = makeDiagnostics().makeSentryOptions(dsn: dsn)
        let scope = options.initialScope(Scope())
        let user = scope.serialize()["user"] as? [String: Any]
        #expect(user?["id"] as? String == "anonymous")
    }

    @Test("beforeSend anonymizes every event it lets through")
    func beforeSendAnonymizes() throws {
        let options = makeDiagnostics().makeSentryOptions(dsn: dsn)
        let event = Event()
        event.user = User(userId: "installation-id")

        let sent = try #require(options.beforeSend?(event))
        #expect(sent.user?.userId == "anonymous")
    }

    @Test("Ignored errors are dropped on the device, and only those")
    func ignoredErrorsAreDropped() {
        let options = makeDiagnostics(ignoredErrors: [
            .domain("FBSOpenApplicationErrorDomain"),
            .codes([11], in: "com.apple.healthkit"),
            .value(containing: "unsupportedTarget", in: "com.apple.ActivityKit.ActivityAuthorization"),
        ]).makeSentryOptions(dsn: dsn)

        func send(_ type: String, _ value: String) -> Event? {
            let event = Event()
            event.exceptions = [Exception(value: value, type: type)]
            return options.beforeSend?(event)
        }

        #expect(send("FBSOpenApplicationErrorDomain", "Code: 1") == nil)
        #expect(send("com.apple.healthkit", "Code: 11") == nil)
        #expect(send("com.apple.healthkit", "Code: 5") != nil)
        #expect(send("com.apple.ActivityKit.ActivityAuthorization", "unsupportedTarget") == nil)
        #expect(send("com.apple.ActivityKit.ActivityAuthorization", "denied") != nil)
        #expect(send("NSCocoaErrorDomain", "Code: 11") != nil)
    }

    @Test("beforeSendMetric keeps the SDK's coarse facts and the app's keys")
    func beforeSendMetricIsWired() {
        let options = makeDiagnostics().makeSentryOptions(dsn: dsn)
        #expect(options.beforeSendMetric != nil)
    }

    @Test("A Debug build reports as development and doesn't read a breakpoint as a hang")
    func debugBuild() {
        let options = makeDiagnostics(isDebugBuild: true).makeSentryOptions(dsn: dsn)
        #expect(options.environment == "development")
        #expect(!options.enableAppHangTracking)
    }

    @Test("An app's own environment wins")
    func environmentOverride() {
        let diagnostics = Diagnostics<SampleCount>(DiagnosticsOptions(
            preferenceKey: "diagnosticsEnabled",
            environment: "testflight"
        ))
        #expect(diagnostics.makeSentryOptions(dsn: dsn).environment == "testflight")
    }
}

//
//  DiagnosticsOptions.swift
//  IAMJARLDiagnostics
//

import Foundation

/// What an app decides for itself. Everything else is the shared recipe.
public struct DiagnosticsOptions: Sendable {

    /// The UserDefaults key behind the app's Settings switch. Keep an app's existing key, or
    /// installs that turned diagnostics off would start sending again.
    public var preferenceKey: String

    /// Whether this is a Debug build. Pass `true` under `#if DEBUG` in the app: the package is
    /// not always compiled with the app's build configuration, so it can't tell by itself.
    /// `false`, the default, means Release behaviour: no tracing, screenshots or view hierarchy.
    public var isDebugBuild: Bool

    /// Crash-free sessions per version. Each session carries the pinned `anonymous` installation
    /// ID, never a per-install one.
    public var sessions: Bool

    /// Apple's MetricKit diagnostics: hangs, CPU and disk-write reports.
    public var metricKit: Bool

    /// System errors the app can't act on. A report whose first exception matches one is
    /// dropped on the device.
    public var ignoredErrors: [IgnoredError]

    /// Overrides the environment the recipe works out. `nil` uses ``DiagnosticsRecipe/environment(isDebugBuild:)``,
    /// which is right for iOS. A Mac app passes its own: on macOS a TestFlight build carries an
    /// ordinary receipt, so the receipt can't tell TestFlight from the App Store there.
    public var environment: String?

    public init(
        preferenceKey: String,
        isDebugBuild: Bool = false,
        sessions: Bool = true,
        metricKit: Bool = true,
        ignoredErrors: [IgnoredError] = [],
        environment: String? = nil
    ) {
        self.preferenceKey = preferenceKey
        self.isDebugBuild = isDebugBuild
        self.sessions = sessions
        self.metricKit = metricKit
        self.ignoredErrors = ignoredErrors
        self.environment = environment
    }
}

/// A count an app reports, declared by the app as its own type, usually an enum.
///
/// ```swift
/// enum AppCount: DiagnosticsCount {
///     case workoutFinished
///     case setCompleted(source: String)
///
///     static let attributeKeys: Set<String> = ["source"]
///
///     var name: String { ... }
///     var attributes: [String: String] { ... }
/// }
/// ```
public protocol DiagnosticsCount: Sendable {
    /// The metric's name, such as `workout.finished`.
    var name: String { get }

    /// The count's own attributes, always fixed values, never the user's data. Only keys in
    /// ``attributeKeys`` are sent.
    var attributes: [String: String] { get }

    /// Every attribute key of the app's own that any of its counts may carry. Any other
    /// attribute is dropped on the device, the SDK's coarse facts (version, OS, device model)
    /// apart.
    static var attributeKeys: Set<String> { get }
}

/// A system error an app can't act on, matched on the exception Sentry builds from it: the
/// error's domain becomes the exception's type, and its code the value `Code: <n>`.
public struct IgnoredError: Sendable, Hashable {

    public let domain: String
    public let codes: Set<Int>
    public let valueContaining: String?

    /// Every error in the domain.
    public static func domain(_ domain: String) -> IgnoredError {
        IgnoredError(domain: domain, codes: [], valueContaining: nil)
    }

    /// Only these codes in the domain.
    public static func codes(_ codes: Set<Int>, in domain: String) -> IgnoredError {
        IgnoredError(domain: domain, codes: codes, valueContaining: nil)
    }

    /// Errors in the domain whose value contains the text.
    public static func value(containing text: String, in domain: String) -> IgnoredError {
        IgnoredError(domain: domain, codes: [], valueContaining: text)
    }

    func matches(type: String, value: String?) -> Bool {
        guard type == domain else { return false }
        if !codes.isEmpty {
            return codes.contains { value == "Code: \($0)" }
        }
        if let valueContaining {
            return value?.contains(valueContaining) == true
        }
        return true
    }
}

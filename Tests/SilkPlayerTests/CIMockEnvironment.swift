import Foundation

/// Compile-time + runtime detection of the open-source SilkCoreKitMock CI environment.
/// Works identically under both `swift test` and `xcodebuild test`.
var isSilkCIMockEnvironment: Bool {
    #if GITHUB_ACTIONS
    return true
    #else
    return ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"
    #endif
}

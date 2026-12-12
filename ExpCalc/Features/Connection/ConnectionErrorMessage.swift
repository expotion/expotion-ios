import Foundation

extension ConnectionRegion {
    // Network failures are presented once, above the active screen or sheet.
    static func inlineMessage(for error: Error) -> String? {
        guard !needsCheck(error), !(error is CancellationError),
              (error as? URLError)?.code != .cancelled else { return nil }
        return error.localizedDescription
    }
}

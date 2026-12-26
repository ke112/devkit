import AppKit
import Foundation

enum AppBuildInfo {
    static let commitHashResourceName = "GitCommitHash"

    static func commitShortHash(from bundle: Bundle = .main) -> String? {
        guard let resourceURL = bundle.url(
            forResource: commitHashResourceName,
            withExtension: "txt"
        ), let rawHash = try? String(contentsOf: resourceURL, encoding: .utf8) else {
            return nil
        }
        return normalizedCommitHash(rawHash)
    }

    static func normalizedCommitHash(_ rawHash: String) -> String? {
        let trimmedHash = rawHash.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedHash.isEmpty else { return nil }
        if trimmedHash.count == 40 || trimmedHash.count == 64 {
            return String(trimmedHash.prefix(7))
        }
        return trimmedHash
    }

    static func copyCommitShortHashToPasteboard(from bundle: Bundle = .main) -> Bool {
        guard let commitHash = commitShortHash(from: bundle) else {
            return false
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(commitHash, forType: .string)
        return true
    }
}

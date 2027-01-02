import Foundation
import Observation
import SwiftUI

@Observable
@MainActor
final class DeveloperScriptJob {
    private(set) var isRunning = false
    private(set) var terminationStatus: Int32?
    private(set) var output = ""
    private(set) var errorMessage: String?
    @ObservationIgnored private var activeRun: UUID?

    func reset() {
        guard !isRunning else { return }
        terminationStatus = nil
        output = ""
        errorMessage = nil
    }

    func start(
        script: String,
        arguments: [String],
        accessing urls: [URL],
        makeInput: () async throws -> Pipe? = { nil }
    ) async {
        guard !isRunning else { return }
        reset()
        guard let scriptURL = Bundle.main.url(forResource: script, withExtension: "sh") else {
            errorMessage = "找不到内置脚本，请检查 DevKit 安装"
            return
        }

        isRunning = true
        let run = UUID()
        activeRun = run
        let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer {
            scoped.forEach { $0.stopAccessingSecurityScopedResource() }
            activeRun = nil
            isRunning = false
        }

        do {
            let input = try await makeInput()
            let result = try await StreamingProcess.run(
                executableURL: URL(fileURLWithPath: "/bin/bash"),
                arguments: [scriptURL.path] + arguments,
                currentDirectoryURL: FileManager.default.temporaryDirectory,
                environment: ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"],
                standardInput: input
            ) { [weak self] chunk in
                Task { @MainActor in
                    guard let self, self.activeRun == run else { return }
                    self.output += chunk
                }
            }
            terminationStatus = result.terminationStatus
            output = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct DeveloperScriptLog: View {
    let output: String

    var body: some View {
        ScrollView {
            Text(output)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
        }
        .frame(height: 150)
    }
}

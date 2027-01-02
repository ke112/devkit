import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct IOSAppIconView: View {
    private enum Selection {
        case source
        case output
    }

    let job: DeveloperScriptJob
    @Binding var source: URL?
    @Binding var outputParent: URL

    @State private var selection = Selection.source
    @State private var isChoosing = false
    @State private var selectionError: String?

    var body: some View {
        Form {
            Section("图标") {
                LabeledContent {
                    Button("选择 PNG…") { choose(.source) }
                } label: {
                    Text(source?.lastPathComponent ?? "1024 × 1024 PNG")
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
            }
            .disabled(job.isRunning)

            Section("输出") {
                LabeledContent {
                    Button("选择目录…") { choose(.output) }
                } label: {
                    Text(outputParent.path(percentEncoded: false))
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
                Text("在所选目录生成 AppIcon.appiconset，已有的同名项目会移至备份目录。")
                    .foregroundStyle(.secondary)
                if let selectionError {
                    Text(selectionError).foregroundStyle(.red)
                }
            }
            .disabled(job.isRunning)

            Section {
                Button {
                    generate()
                } label: {
                    Label("生成图标", systemImage: "app.badge")
                }
                .buttonStyle(.borderedProminent)
                .disabled(source == nil || job.isRunning)
            }

            if job.isRunning || job.terminationStatus != nil || job.errorMessage != nil || !job.output.isEmpty {
                Section("生成状态") {
                    if job.isRunning {
                        ProgressView("正在生成图标…").controlSize(.small)
                    } else if let error = job.errorMessage {
                        Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red)
                    } else if let status = job.terminationStatus {
                        if status == 0 {
                            Button("在 Finder 中显示图标") { revealResult() }
                        } else {
                            Label("生成失败", systemImage: "exclamationmark.circle").foregroundStyle(.red)
                        }
                    }
                    if !job.output.isEmpty {
                        DeveloperScriptLog(output: job.output)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("iOS 图标生成")
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: selection == .source ? [.png] : [.folder]) { result in
            switch result {
            case .success(let url):
                switch selection {
                case .source: source = url
                case .output: outputParent = url
                }
                selectionError = nil
                job.reset()
            case .failure(let error):
                selectionError = error.localizedDescription
            }
        }
    }

    private func choose(_ target: Selection) {
        selection = target
        isChoosing = true
    }

    private func generate() {
        guard let source, !job.isRunning else { return }
        let output = outputParent
        Task {
            await job.start(
                script: "ios_logo",
                arguments: ["--output-parent", output.path, "--", source.path],
                accessing: [source, output]
            )
        }
    }

    private func revealResult() {
        let destination = outputParent.appending(path: "AppIcon.appiconset", directoryHint: .isDirectory)
        NSWorkspace.shared.activateFileViewerSelecting([destination])
    }
}

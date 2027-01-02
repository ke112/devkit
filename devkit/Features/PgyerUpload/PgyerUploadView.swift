import SwiftUI
import UniformTypeIdentifiers

struct PgyerUploadView: View {
    private enum CredentialSource: Hashable {
        case manual
        case keychain
    }

    let job: DeveloperScriptJob
    @Binding var archive: URL?

    @State private var credentialSource = CredentialSource.manual
    @State private var manualKey = ""
    @State private var isChoosingArchive = false
    @State private var isConfirmingUpload = false
    @State private var isSavingKey = false
    @State private var savedKeyMessage: String?
    @State private var selectionError: String?

    private let archiveTypes = ["ipa", "apk"].map { UTType(filenameExtension: $0) ?? .data }
    private let dashboard = URL(string: "https://www.pgyer.com/manager/dashboard/app/")!

    var body: some View {
        Form {
            Section("安装包") {
                LabeledContent {
                    Button("选择文件…") { isChoosingArchive = true }
                } label: {
                    Text(archive?.lastPathComponent ?? "请选择 IPA 或 APK")
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
                if let selectionError {
                    Text(selectionError).foregroundStyle(.red)
                }
            }
            .disabled(job.isRunning)

            Section("凭据") {
                Picker("API Key 来源", selection: $credentialSource) {
                    Text("手动输入").tag(CredentialSource.manual)
                    Text("DevKit 钥匙串").tag(CredentialSource.keychain)
                }
                if credentialSource == .manual {
                    SecureField("API Key", text: $manualKey)
                    Button("存入钥匙串") { saveKey() }
                        .disabled(!hasManualKey)
                }
                if let savedKeyMessage {
                    Text(savedKeyMessage).foregroundStyle(.secondary)
                }
            }
            .disabled(job.isRunning || isSavingKey)

            Section {
                Button {
                    isConfirmingUpload = true
                } label: {
                    Label("上传到蒲公英", systemImage: "icloud.and.arrow.up")
                }
                .buttonStyle(.borderedProminent)
                .disabled(archive == nil || job.isRunning || isSavingKey ||
                    (credentialSource == .manual && !hasManualKey))
            }

            if job.isRunning || job.terminationStatus != nil || job.errorMessage != nil || !job.output.isEmpty {
                Section("发布状态") {
                    if job.isRunning {
                        ProgressView("正在上传或等待发布…").controlSize(.small)
                    } else if let error = job.errorMessage {
                        Label(error, systemImage: "exclamationmark.circle")
                            .foregroundStyle(.red)
                    } else if let status = job.terminationStatus {
                        publicationResult(status)
                    }
                    if !job.output.isEmpty {
                        DeveloperScriptLog(output: job.output)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("蒲公英安装包上传")
        .fileImporter(isPresented: $isChoosingArchive, allowedContentTypes: archiveTypes) { result in
            switch result {
            case .success(let url):
                guard url.isFileURL, ["ipa", "apk"].contains(url.pathExtension.lowercased()) else {
                    selectionError = "请选择 IPA 或 APK 安装包"
                    return
                }
                archive = url
                selectionError = nil
                job.reset()
            case .failure(let error):
                selectionError = error.localizedDescription
            }
        }
        .confirmationDialog("确认上传到蒲公英？", isPresented: $isConfirmingUpload, titleVisibility: .visible) {
            Button("确认上传") { upload() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将发送 \(archive?.lastPathComponent ?? "安装包")，蒲公英会处理并发布此构建。")
        }
    }

    private var hasManualKey: Bool {
        !manualKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @ViewBuilder
    private func publicationResult(_ status: Int32) -> some View {
        switch status {
        case 0:
            Label("发布成功", systemImage: "checkmark.circle").foregroundStyle(.green)
            if let installed = publishedURL(prefix: "安装链接 ") {
                Link("打开安装链接", destination: installed)
            }
            if let qrCode = publishedURL(prefix: "二维码链接 ") {
                Link("打开二维码", destination: qrCode)
            }
            Link("打开蒲公英后台", destination: dashboard)
        case 2:
            Label("文件已上传，发布状态待确认", systemImage: "clock.badge.exclamationmark")
            Link("到蒲公英后台核查", destination: dashboard)
        default:
            Label("上传失败", systemImage: "exclamationmark.circle").foregroundStyle(.red)
        }
    }

    private func publishedURL(prefix: String) -> URL? {
        for line in job.output.split(whereSeparator: \.isNewline) where line.hasPrefix(prefix) {
            if let url = URL(string: String(line.dropFirst(prefix.count))), url.scheme == "https",
               let host = url.host, host == "pgyer.com" || host.hasSuffix(".pgyer.com") {
                return url
            }
        }
        return nil
    }

    private func saveKey() {
        guard hasManualKey, !isSavingKey, !job.isRunning else { return }
        let key = manualKey
        isSavingKey = true
        Task {
            defer { isSavingKey = false }
            do {
                try await Task.detached { try PgyerKeychain.save(key) }.value
                manualKey = ""
                credentialSource = .keychain
                savedKeyMessage = "已保存到钥匙串"
            } catch {
                savedKeyMessage = error.localizedDescription
            }
        }
    }

    private func upload() {
        guard let archive, !job.isRunning, !isSavingKey else { return }
        let enteredKey = credentialSource == .manual ? manualKey : nil
        manualKey = ""
        Task {
            await job.start(
                script: "upload",
                arguments: ["--key-stdin", "--no-open", "--", archive.path],
                accessing: [archive]
            ) {
                if let enteredKey {
                    return try PgyerKeychain.pipe(for: enteredKey)
                }
                let saved = try await Task.detached { try PgyerKeychain.load() }.value
                return try PgyerKeychain.pipe(for: saved)
            }
        }
    }
}

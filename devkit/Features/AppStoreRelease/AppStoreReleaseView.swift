import Observation
import SwiftUI
import UniformTypeIdentifiers

struct AppStoreReleaseView: View {
    @State private var model = AppStoreReleaseModel()
    @State private var isUploadConfirmationPresented = false
    @State private var isImportingConfiguration = false
    @State private var isExamplePresented = false
    @State private var shouldExportExampleAfterDismiss = false
    @State private var isExportingExample = false
    @State private var exampleDocument: AppStoreConfigurationDocument?
    @State private var exampleFilename = ""
    @State private var isImportLocaleMapValid = true
    @State private var isScreenshotDirectoryMapValid = true
    @State private var isVersionManagerPresented = false
    @State private var versionManagerInitialVersion = ""

    var body: some View {
        HSplitView {
            configurationPane
                .frame(minWidth: 360, idealWidth: 420, maxWidth: 520)

            workflowPane
                .frame(minWidth: 440)
        }
        .navigationTitle("iOS App 发版")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    isImportingConfiguration = true
                } label: {
                    Label("导入配置", systemImage: "arrow.down.doc")
                }
                .help("导入本地 App Store Connect 配置")

                Button {
                    isExamplePresented = true
                } label: {
                    Label("示例配置", systemImage: "doc.text.magnifyingglass")
                }
                .help("查看发版示例、编辑物料规则和阅读填表说明")
            }
        }
        .confirmationDialog(
            "确认上传到 App Store Connect？",
            isPresented: $isUploadConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("上传 \(model.versionDisplayName)", role: .destructive) {
                model.runUpload()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将上传 \(model.uploadLocaleSummary) 的商店物料，此操作会修改线上数据。")
        }
        .alert(
            "操作失败",
            isPresented: Binding(
                get: { model.alertMessage != nil },
                set: { if !$0 { model.alertMessage = nil } }
            )
        ) {
            Button("好", role: .cancel) {}
        } message: {
            Text(model.alertMessage ?? "未知错误")
        }
        .alert("首次使用发版流程", isPresented: $model.isFirstUse) {
            Button("查看示例配置") {
                isExamplePresented = true
            }
            Button("稍后设置", role: .cancel) {}
        } message: {
            Text("当前使用的是 DevKit 独立配置。你可以从右上角导入本地配置，也可以先下载示例配置修改后再导入。")
        }
        .fileImporter(
            isPresented: $isImportingConfiguration,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                model.importConfiguration(from: url)
            case .failure(let error):
                model.alertMessage = error.localizedDescription
            }
        }
        .fileExporter(
            isPresented: $isExportingExample,
            document: exampleDocument,
            contentType: .json,
            defaultFilename: exampleFilename
        ) { result in
            if case .failure(let error) = result {
                model.alertMessage = error.localizedDescription
            }
        }
        .sheet(isPresented: $isExamplePresented, onDismiss: {
            guard shouldExportExampleAfterDismiss else { return }
            shouldExportExampleAfterDismiss = false
            isExportingExample = true
        }) {
            AppStoreConfigurationExampleView(
                storageDirectory: model.storageDirectoryURL,
                sheetURL: model.configuration?.importSettings.feishuSheetURL
            ) { content, filename in
                exampleDocument = AppStoreConfigurationDocument(data: Data(content.utf8))
                exampleFilename = filename
                shouldExportExampleAfterDismiss = true
                isExamplePresented = false
            }
        }
        .sheet(isPresented: $isVersionManagerPresented) {
            AppStoreVersionManagerView(
                model: model,
                initialVersionString: versionManagerInitialVersion
            )
        }
        .sheet(
            isPresented: Binding(
                get: { !model.appInfoMatches.isEmpty },
                set: {
                    if !$0 {
                        model.appInfoMatches = []
                        model.appInfoCacheHint = nil
                    }
                }
            )
        ) {
            AppStoreAppPickerView(
                apps: model.appInfoMatches,
                isRefreshing: model.appInfoFetchStage != .idle,
                cacheHint: model.appInfoCacheHint
            ) { app in
                model.applyAppInfo(app)
            }
        }
        .onChange(of: model.versionManagerRequest) { _, newValue in
            guard let newValue else { return }
            versionManagerInitialVersion = newValue
            model.versionManagerRequest = nil
            isVersionManagerPresented = true
        }
        .onChange(of: model.configurationRevision) {
            isImportLocaleMapValid = true
            isScreenshotDirectoryMapValid = true
        }
    }

    @ViewBuilder
    private var configurationPane: some View {
        if model.configuration != nil {
            ScrollView {
                AppStoreReleaseConfigurationForm(
                    configuration: Binding(
                        get: { model.configuration! },
                        set: { model.updateConfiguration($0) }
                    ),
                    configURL: model.configURL,
                    isImportLocaleMapValid: $isImportLocaleMapValid,
                    isScreenshotDirectoryMapValid: $isScreenshotDirectoryMapValid,
                    isFetchingAppInfo: model.isAppInfoFetchBlocking,
                    onFetchAppInfo: { model.fetchAppInfo() }
                )
                .id(model.configurationRevision)
                .disabled(model.isRunning || model.isVersionRequestRunning)
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 8) {
                    Image(systemName: model.saveStatus.systemImage)
                    Text(model.saveStatus.message)
                    Spacer()
                }
                .font(.caption)
                .foregroundStyle(model.saveStatus.isError ? .red : .secondary)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(.bar)
            }
        } else {
            ContentUnavailableView(
                "无法读取发版配置",
                systemImage: "doc.badge.gearshape",
                description: Text(model.alertMessage ?? model.configURL.path)
            )
        }
    }

    private var workflowPane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("发版物料")
                        .font(.headline)
                    Text(model.versionDisplayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    model.runImport()
                } label: {
                    Label("导入物料", systemImage: "tray.and.arrow.down")
                }
                .disabled(!canRun)

                Button {
                    versionManagerInitialVersion = ""
                    isVersionManagerPresented = true
                    model.loadVersions()
                } label: {
                    Label("版本管理", systemImage: "list.number")
                }
                .disabled(model.isRunning || model.isVersionRequestRunning)

                Button {
                    isUploadConfirmationPresented = true
                } label: {
                    Label("确认上传", systemImage: "arrow.up.circle")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canRun)
            }
            .controlSize(.large)
            .padding(20)

            Divider()

            VSplitView {
                materialPane
                    .frame(minHeight: 240)

                executionPane
                    .frame(minHeight: 150, idealHeight: 220)
            }
        }
    }

    private var materialPane: some View {
        Group {
            if model.materials.isEmpty {
                ContentUnavailableView(
                    "暂无本地物料",
                    systemImage: "doc.text.magnifyingglass",
                    description: Text("导入后将在这里展示各语种 metadata.json")
                )
            } else {
                HSplitView {
                    List(model.materials, selection: $model.selectedMaterialID) { material in
                        Text(material.locale)
                            .tag(material.id)
                    }
                    .frame(minWidth: 110, idealWidth: 130, maxWidth: 180)

                    ScrollView([.horizontal, .vertical]) {
                        Text(model.selectedMaterial?.content ?? "")
                            .font(.system(.body, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .padding(16)
                    }
                }
            }
        }
    }

    private var executionPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if model.isRunning {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: model.operationStatusSystemImage)
                        .foregroundStyle(.secondary)
                }
                Text(model.operationStatus)
                    .font(.subheadline.weight(.medium))
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            ScrollViewReader { proxy in
                ScrollView([.horizontal, .vertical]) {
                    Text(model.output.isEmpty ? "等待执行" : model.output)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .padding(12)
                    Color.clear
                        .frame(height: 1)
                        .id("output-end")
                }
                .onChange(of: model.output) {
                    proxy.scrollTo("output-end", anchor: .bottom)
                }
            }
        }
    }

    private var canRun: Bool {
        model.configuration != nil
            && !model.isRunning
            && !model.isVersionRequestRunning
            && isImportLocaleMapValid
            && isScreenshotDirectoryMapValid
    }
}

private struct AppStoreReleaseConfigurationForm: View {
    @Binding var configuration: AppStoreReleaseConfiguration
    let configURL: URL
    @Binding var isImportLocaleMapValid: Bool
    @Binding var isScreenshotDirectoryMapValid: Bool
    let isFetchingAppInfo: Bool
    let onFetchAppInfo: () -> Void

    var body: some View {
        Form {
            Section("App Store Connect 认证") {
                TextField("Issuer ID", text: $configuration.auth.issuerID)
                TextField("Key ID", text: $configuration.auth.keyID)
                PathField(
                    title: "私钥路径",
                    path: $configuration.auth.privateKeyPath,
                    selection: .file
                )
                HStack(spacing: 8) {
                    Button {
                        onFetchAppInfo()
                    } label: {
                        Label("自动填充 App 信息", systemImage: "wand.and.stars")
                    }
                    .disabled(!hasAuthenticationValues || isFetchingAppInfo)
                    if isFetchingAppInfo {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                Text("使用上方认证信息读取可访问的 App，自动填充下方 App ID、Bundle ID、默认名称；匹配到多个 App 时可选择。结果本地缓存，之后秒开；首次读取约需十几秒。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("App") {
                TextField("App ID", text: $configuration.app.appID)
                TextField("Bundle ID", text: $configuration.app.bundleID)
                TextField("版本号", text: $configuration.app.versionString)
                TextField("默认名称", text: $configuration.app.defaultName)
            }

            Section("物料导入") {
                PathField(
                    title: "物料目录",
                    path: materialDirectory,
                    selection: .directory
                )
                TextField("飞书表格", text: $configuration.importSettings.feishuSheetURL)
                LocaleListField(
                    title: "跳过语种（可选）",
                    locales: disabledLocales,
                    help: "填写后，这些 locale 不会导入或上传；留空则处理全部语种。"
                )
                StringMapField(
                    title: "语种映射（可选）",
                    mapping: $configuration.importSettings.localeMap,
                    isValid: $isImportLocaleMapValid,
                    help: "仅在飞书语言名称无法被内置规则识别时填写，例如 英语=en-US。"
                )
            }

            Section("App Store 上传") {
                PathField(
                    title: "截图目录",
                    path: $configuration.upload.screenshotsRoot,
                    selection: .directory
                )
                Text(
                    hasValidScreenshotDirectory
                        ? "将从该目录读取截图。"
                        : "目录为空或无效时，将跳过全部截图操作，包括清空线上截图。"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                Group {
                    StringMapField(
                        title: "截图目录映射（可选）",
                        mapping: $configuration.upload.localeScreenshotDirectoryMap,
                        isValid: $isScreenshotDirectoryMapValid,
                        help: "仅在截图子目录名与 locale 不一致时填写。"
                    )
                    TextField(
                        "截图显示类型",
                        text: $configuration.upload.defaultScreenshotDisplayType
                    )
                    Toggle(
                        "上传前清空截图",
                        isOn: $configuration.upload.clearExistingScreenshots
                    )
                }
                .disabled(!hasValidScreenshotDirectory)
                Toggle(
                    "允许创建本地化",
                    isOn: $configuration.upload.allowCreateLocalizations
                )
                Toggle(
                    "单语种失败后继续",
                    isOn: $configuration.upload.continueOnLocaleError
                )
                TextField(
                    "轮询间隔（秒）",
                    value: $configuration.upload.pollIntervalSeconds,
                    format: .number
                )
                TextField(
                    "轮询超时（秒）",
                    value: $configuration.upload.pollTimeoutSeconds,
                    format: .number
                )
            }
        }
        .formStyle(.grouped)
        .textFieldStyle(.roundedBorder)
    }

    private var hasAuthenticationValues: Bool {
        [
            configuration.auth.issuerID,
            configuration.auth.keyID,
            configuration.auth.privateKeyPath,
        ]
        .allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private var materialDirectory: Binding<String> {
        Binding(
            get: { configuration.importSettings.localizationsRoot },
            set: {
                configuration.importSettings.localizationsRoot = $0
                configuration.upload.localizationsRoot = $0
            }
        )
    }

    private var disabledLocales: Binding<[String]> {
        Binding(
            get: { configuration.importSettings.disabledLocales },
            set: {
                configuration.importSettings.disabledLocales = $0
                configuration.upload.disabledLocales = $0
            }
        )
    }

    private var hasValidScreenshotDirectory: Bool {
        AppStoreReleaseConfigurationFile.existingDirectory(
            configuration.upload.screenshotsRoot,
            relativeTo: configURL
        ) != nil
    }
}

private struct LocaleListField: View {
    let title: String
    @Binding var locales: [String]
    let help: String
    @State private var text: String

    init(title: String, locales: Binding<[String]>, help: String) {
        self.title = title
        _locales = locales
        self.help = help
        _text = State(initialValue: locales.wrappedValue.joined(separator: ", "))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            TextField(title, text: $text, prompt: Text("en-US, id"))
                .onChange(of: text) { _, newValue in
                    locales = newValue
                        .split(separator: ",")
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                }
            Text(help)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct StringMapField: View {
    let title: String
    @Binding var mapping: [String: String]
    @Binding var isValid: Bool
    let help: String
    @State private var text: String

    init(
        title: String,
        mapping: Binding<[String: String]>,
        isValid: Binding<Bool>,
        help: String
    ) {
        self.title = title
        _mapping = mapping
        _isValid = isValid
        self.help = help
        _text = State(initialValue: Self.formatted(mapping.wrappedValue))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
            TextEditor(text: $text)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 64)
                .overlay {
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(isValid ? Color.secondary.opacity(0.25) : Color.red)
                }
                .onChange(of: text) { _, newValue in
                    if let parsed = Self.parse(newValue) {
                        isValid = true
                        mapping = parsed
                    } else {
                        isValid = false
                    }
                }
            Text(isValid ? help : "每行使用 名称=值 格式")
                .font(.caption)
                .foregroundStyle(isValid ? Color.secondary : Color.red)
        }
    }

    private static func formatted(_ mapping: [String: String]) -> String {
        mapping.keys.sorted().map { "\($0)=\(mapping[$0] ?? "")" }.joined(separator: "\n")
    }

    private static func parse(_ text: String) -> [String: String]? {
        var result: [String: String] = [:]
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let parts = rawLine.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { return nil }
            let key = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let value = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !value.isEmpty else { return nil }
            result[key] = value
        }
        return result
    }
}

private struct PathField: View {
    enum Selection: Equatable {
        case file
        case directory

        var contentType: UTType {
            switch self {
            case .file: .data
            case .directory: .folder
            }
        }

        func accepts(_ url: URL) -> Bool {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
                return false
            }
            switch self {
            case .file: return !isDirectory.boolValue
            case .directory: return isDirectory.boolValue
            }
        }
    }

    let title: String
    @Binding var path: String
    let selection: Selection
    @State private var isImporterPresented = false

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                TextField("", text: $path)
                Button {
                    isImporterPresented = true
                } label: {
                    Image(systemName: selection == .directory ? "folder" : "doc")
                }
                .buttonStyle(.borderless)
                .help(selection == .directory ? "选择目录" : "选择文件")
            }
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first(where: selection.accepts) else { return false }
                path = url.path
                return true
            }
        }
        .fileImporter(
            isPresented: $isImporterPresented,
            allowedContentTypes: [selection.contentType],
            allowsMultipleSelection: false
        ) { result in
            guard case .success(let urls) = result,
                  let url = urls.first,
                  selection.accepts(url) else {
                return
            }
            path = url.path
        }
    }
}

private struct AppStoreConfigurationDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private struct AppStoreConfigurationExampleView: View {
    private enum Example: String, CaseIterable {
        case profile = "物料规则"
        case appStore = "App Store Connect"
        case guide = "飞书填表说明"

        var filename: String {
            switch self {
            case .profile: "feishu-profile.json"
            case .appStore: "app_store_connect.example.json"
            case .guide: "feishu-import-guide.md"
            }
        }

        func load() throws -> String {
            switch self {
            case .profile:
                return try String(contentsOf: AppStoreReleaseConfigurationFile.profileExampleURL(), encoding: .utf8)
            case .appStore:
                let configuration = try AppStoreReleaseConfigurationFile.exampleConfiguration()
                return String(decoding: try AppStoreReleaseConfigurationFile.encodedData(configuration), as: UTF8.self)
            case .guide:
                guard let url = Bundle.main.url(forResource: "feishu-import-guide", withExtension: "md") else {
                    throw CocoaError(.fileNoSuchFile)
                }
                return try String(contentsOf: url, encoding: .utf8)
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var selection = Example.profile
    @State private var content = ""
    @State private var errorMessage: String?
    let storageDirectory: URL
    let sheetURL: String?
    let onDownload: (String, String) -> Void

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("示例配置")
                        .font(.title2.bold())
                    Spacer()
                    Button("关闭") { dismiss() }
                }
                Picker("示例", selection: $selection) {
                    ForEach(Example.allCases, id: \.self) { example in
                        Text(example.rawValue).tag(example)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if selection == .profile {
                    Text("相同表头的文档共用一份规则。点「编辑本地规则」修改通用规则，已有专属规则的文档会打开自己的文件。")
                        .foregroundStyle(.secondary)
                } else if selection == .appStore {
                    Text("下载后可编辑，再通过右上角「导入配置」加载。")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(20)

            Divider()

            ScrollView {
                Text(verbatim: content)
                    .font(.system(.body, design: selection == .guide ? .default : .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
            if selection != .guide {
                Divider()
                HStack {
                    Button("下载示例") { onDownload(content, selection.filename) }
                        .disabled(content.isEmpty)
                    Spacer()
                    if selection == .profile {
                        Button("编辑本地规则") {
                            Task {
                                do {
                                    let url = try AppStoreReleaseConfigurationFile.editableProfile(
                                        in: storageDirectory,
                                        sheetURL: sheetURL
                                    )
                                    guard let editor = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") else {
                                        throw CocoaError(.fileNoSuchFile)
                                    }
                                    try await NSWorkspace.shared.open([url], withApplicationAt: editor, configuration: .init())
                                } catch {
                                    errorMessage = "无法打开本地规则：\(error.localizedDescription)"
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(16)
            }
        }
        .frame(minWidth: 720, minHeight: 600)
        .onChange(of: selection, initial: true) {
            do {
                content = try selection.load()
            } catch {
                content = ""
                errorMessage = "无法读取示例：\(error.localizedDescription)"
            }
        }
        .alert("操作失败", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("好") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }
}

private struct AppStoreVersionManagerView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: AppStoreReleaseModel
    @State private var isNewVersionPresented: Bool
    @State private var newVersionInitialValue: String

    init(model: AppStoreReleaseModel, initialVersionString: String = "") {
        self.model = model
        _isNewVersionPresented = State(initialValue: !initialVersionString.isEmpty)
        _newVersionInitialValue = State(initialValue: initialVersionString)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("App Store 版本")
                        .font(.title2.bold())
                }
                Spacer()
                Button {
                    model.loadVersions()
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .disabled(model.isRunning || model.isVersionRequestRunning)
                Button {
                    newVersionInitialValue = ""
                    isNewVersionPresented = true
                } label: {
                    Label("新增版本", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canCreateVersion)
                .help(model.versionListing?.creationBlockedReason ?? "新增 App Store 版本")
                Button("关闭") {
                    dismiss()
                }
            }
            .padding(20)

            Divider()

            if model.appStoreVersions.isEmpty && model.isVersionRequestRunning {
                ProgressView("正在读取 App Store Connect 版本")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.appStoreVersions.isEmpty {
                ContentUnavailableView(
                    "暂无版本数据",
                    systemImage: "shippingbox",
                    description: Text(model.versionRequestStatus)
                )
            } else {
                Table(model.appStoreVersions) {
                    TableColumn("版本") { version in
                        HStack(spacing: 6) {
                            Text(version.versionString)
                                .fontWeight(version.versionString == model.configuration?.app.versionString ? .semibold : .regular)
                            if version.versionString == model.configuration?.app.versionString {
                                Text("当前")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    TableColumn("状态") { version in
                        Label(version.stateDisplayName, systemImage: version.appStoreState == "READY_FOR_SALE" ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(version.appStoreState == "READY_FOR_SALE" ? .green : .secondary)
                            .help(version.appStoreState)
                    }
                    TableColumn("发布方式") { version in
                        Text(version.releaseTypeDisplayName)
                    }
                    TableColumn("创建时间") { version in
                        Text(version.createdDateDisplayName)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(minHeight: 260)
            }

            Divider()
            HStack {
                Image(systemName: model.isVersionRequestRunning ? "arrow.triangle.2.circlepath" : "info.circle")
                Text(model.versionRequestStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .frame(minWidth: 860, minHeight: 520)
        .sheet(isPresented: $isNewVersionPresented) {
            if let listing = model.versionListing {
                NewAppStoreVersionView(listing: listing, initialVersionString: newVersionInitialValue) { versionString in
                    model.createVersion(versionString)
                    isNewVersionPresented = false
                }
            }
        }
    }
}

private struct AppStoreAppPickerView: View {
    @Environment(\.dismiss) private var dismiss

    let apps: [AppStoreAppSummary]
    let isRefreshing: Bool
    let cacheHint: String?
    let onPick: (AppStoreAppSummary) -> Void
    @State private var selection: AppStoreAppSummary.ID?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("选择要填充的 App")
                        .font(.title2.bold())
                    HStack(spacing: 6) {
                        if isRefreshing {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text(cacheHint ?? "当前 API Key 可访问多个 App，选择一个填充到配置中。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("取消") {
                    dismiss()
                }
                Button("填充所选") {
                    if let app = apps.first(where: { $0.id == selection }) {
                        onPick(app)
                    }
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(selection == nil)
            }
            .padding(20)

            Divider()

            Table(apps, selection: $selection) {
                TableColumn("默认名称") { app in
                    Text(app.name.isEmpty ? "未知" : app.name)
                }
                TableColumn("App ID") { app in
                    Text(app.id)
                }
                TableColumn("Bundle ID") { app in
                    Text(app.bundleID.isEmpty ? "未知" : app.bundleID)
                }
                TableColumn("可编辑版本") { app in
                    Text(app.suggestedVersion ?? "")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 300)
        }
        .frame(minWidth: 720, minHeight: 460)
    }
}

private struct NewAppStoreVersionView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var versionString: String
    @State private var isConfirmationPresented = false

    let listing: AppStoreVersionsResponse
    let onCreate: (String) -> Void

    init(
        listing: AppStoreVersionsResponse,
        initialVersionString: String = "",
        onCreate: @escaping (String) -> Void
    ) {
        _versionString = State(initialValue: initialVersionString)
        self.listing = listing
        self.onCreate = onCreate
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("新增 App Store 版本")
                .font(.title2.bold())
            TextField("版本号，例如 2.2.0", text: $versionString)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("取消") {
                    dismiss()
                }
                Button {
                    isConfirmationPresented = true
                } label: {
                    Label("创建版本", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!isValidVersion)
            }
        }
        .padding(24)
        .frame(width: 440)
        .confirmationDialog(
            "确认创建版本 \(versionString.trimmingCharacters(in: .whitespacesAndNewlines))？",
            isPresented: $isConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("创建并刷新") {
                onCreate(versionString.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("此操作会修改线上 App Store Connect 数据。")
        }
    }

    private var isValidVersion: Bool {
        let value = versionString.trimmingCharacters(in: .whitespacesAndNewlines)
        return AppStoreVersion.isValidVersionString(value) && listing.canCreate(value)
    }
}

@MainActor
@Observable
private final class AppStoreReleaseModel {
    enum AppInfoFetchStage: Equatable {
        case idle
        /// 快速拉取 App 列表（跳过版本查询），首次无缓存时使用。
        case fast
        /// 完整刷新（含每个 App 的建议版本），后台进行，不阻塞点击。
        case full
    }

    enum SaveStatus {
        case saved
        case saving
        case failed(String)

        var message: String {
            switch self {
            case .saved:
                "配置已保存到本地文件"
            case .saving:
                "正在保存配置"
            case .failed(let message):
                "保存失败：\(message)"
            }
        }

        var systemImage: String {
            switch self {
            case .saved:
                "checkmark.circle"
            case .saving:
                "arrow.triangle.2.circlepath"
            case .failed:
                "exclamationmark.triangle"
            }
        }

        var isError: Bool {
            if case .failed = self { return true }
            return false
        }
    }

    let storageDirectoryURL: URL
    let configURL: URL
    var configuration: AppStoreReleaseConfiguration?
    var materials: [AppStoreMaterial] = []
    var selectedMaterialID: String?
    var output = ""
    var isRunning = false
    var operationStatus = "尚未执行"
    var operationStatusSystemImage = "terminal"
    var saveStatus: SaveStatus = .saved
    var alertMessage: String?
    var isFirstUse = false
    var configurationRevision = UUID()
    private(set) var versionListing: AppStoreVersionsResponse?
    var appStoreVersions: [AppStoreVersion] { versionListing?.versions ?? [] }
    var canCreateVersion: Bool {
        guard let versionListing else { return false }
        return !isRunning && !isVersionRequestRunning && versionListing.creationBlockedReason == nil
    }
    var isVersionRequestRunning = false
    var versionRequestStatus = "尚未读取 App Store Connect 版本"
    var versionManagerRequest: String?
    var appInfoFetchStage: AppInfoFetchStage = .idle
    var appInfoMatches: [AppStoreAppSummary] = []
    var appInfoCacheHint: String?
    private var appInfoRoundDidPresent = false

    /// fast 阶段没有可展示的缓存，点击无效，需要禁用按钮；full 阶段允许随时点击重放缓存。
    var isAppInfoFetchBlocking: Bool { appInfoFetchStage == .fast }

    init(storageDirectoryURL: URL? = nil) {
        let resolvedStorageDirectory = storageDirectoryURL
            ?? AppStoreReleaseConfigurationFile.storageDirectoryURL
        self.storageDirectoryURL = resolvedStorageDirectory
        configURL = AppStoreReleaseConfigurationFile.configURL(
            storageDirectory: resolvedStorageDirectory
        )
        do {
            let prepared = try AppStoreReleaseConfigurationFile.prepareConfiguration(
                storageDirectory: resolvedStorageDirectory
            )
            configuration = prepared.configuration
            isFirstUse = prepared.isFirstUse
            try reloadMaterials()
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    var selectedMaterial: AppStoreMaterial? {
        materials.first { $0.id == selectedMaterialID }
    }

    var versionDisplayName: String {
        guard let version = configuration?.app.versionString, !version.isEmpty else {
            return "当前版本"
        }
        return "版本 \(version)"
    }

    var uploadLocaleSummary: String {
        guard let configuration else { return "当前配置语种" }
        let disabled = Set(configuration.upload.disabledLocales)
        let locales = Set(configuration.importSettings.localeMap.values)
            .subtracting(disabled)
            .sorted()
        return locales.isEmpty ? "当前配置语种" : locales.joined(separator: "、")
    }

    func loadVersions(forMissingVersion missingVersion: String? = nil) {
        runVersionRequest(missingVersion: missingVersion)
    }

    func createVersion(_ versionString: String) {
        guard versionListing?.canCreate(versionString) == true else { return }
        runVersionRequest(creating: versionString)
    }

    func fetchAppInfo() {
        guard !isRunning, !isVersionRequestRunning, let configuration else { return }
        guard saveConfiguration() else { return }
        guard AppStoreReleaseConfigurationFile.scriptURL(named: "app_store_versions") != nil else {
            alertMessage = "App 内缺少脚本：app_store_versions.py"
            return
        }

        let authKey = AppStoreAppsCache.authKey(for: configuration)
        let cache = loadAppInfoCache(matching: authKey)

        if appInfoFetchStage != .idle {
            // 已有刷新在后台进行：直接重放缓存，不打断、不重复起进程。
            if let cache, !cache.apps.isEmpty {
                presentAppInfo(cache.apps, cacheFetchedAt: cache.fetchedAt)
            } else {
                operationStatus = "正在后台读取 App 信息，请稍候…"
                operationStatusSystemImage = "terminal"
            }
            return
        }

        appInfoRoundDidPresent = false
        appInfoMatches = []
        appInfoCacheHint = nil

        if let cache, !cache.apps.isEmpty {
            presentAppInfo(cache.apps, cacheFetchedAt: cache.fetchedAt)
            runAppInfoScript(stage: .full, authKey: authKey)
        } else {
            // 首次没有缓存：先快速拉取 App 列表让选择器尽快出现，版本信息由后续完整刷新补齐。
            runAppInfoScript(stage: .fast, authKey: authKey)
        }
    }

    func applyAppInfo(_ app: AppStoreAppSummary) {
        guard let configuration else { return }
        updateConfiguration(app.applied(to: configuration))
    }

    /// 展示结果：单个 App 直接填充，多个 App 弹出选择器。
    /// 本轮已向用户展示过结果，后续后台刷新失败时只更新状态，不再弹窗打断。
    private func presentAppInfo(_ apps: [AppStoreAppSummary], cacheFetchedAt: Date? = nil) {
        appInfoRoundDidPresent = true
        if apps.count == 1 {
            applyAppInfo(apps[0])
            operationStatus = cacheFetchedAt == nil ? "已自动填充 App 信息" : "已按缓存自动填充 App 信息"
            operationStatusSystemImage = "checkmark.circle"
            return
        }
        appInfoMatches = apps
        if let cacheFetchedAt {
            appInfoCacheHint = "当前展示 \(cacheFetchedAt.formatted(.relative(presentation: .named)))的缓存，后台刷新后将自动更新。"
        }
        operationStatus = "该 Key 可访问 \(apps.count) 个 App，请选择要填充的 App"
        operationStatusSystemImage = "checkmark.circle"
    }

    private func runAppInfoScript(stage: AppInfoFetchStage, authKey: String) {
        guard let scriptURL = AppStoreReleaseConfigurationFile.scriptURL(named: "app_store_versions") else {
            appInfoFetchStage = .idle
            alertMessage = "App 内缺少脚本：app_store_versions.py"
            return
        }
        appInfoFetchStage = stage
        output = ""
        if !appInfoRoundDidPresent {
            operationStatus = stage == .fast ? "正在读取 App Store Connect App 列表" : "正在后台刷新 App 信息"
            operationStatusSystemImage = "terminal"
        }
        let outputURL = storageDirectoryURL.appending(path: "app_store_apps-\(UUID().uuidString).json")
        var arguments = [
            "-l",
            "-c",
            "exec python3 -B -u \"$@\"",
            "devkit",
            scriptURL.path,
            "--config",
            configURL.path,
            "--output",
            outputURL.path,
            "apps",
        ]
        if stage == .fast {
            arguments += ["--skip-versions"]
        }

        Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await StreamingProcess.run(
                    executableURL: URL(fileURLWithPath: "/bin/zsh"),
                    arguments: arguments,
                    currentDirectoryURL: storageDirectoryURL
                ) { chunk in
                    Task { @MainActor [weak self] in
                        self?.output.append(chunk)
                    }
                }
                let status = result.terminationStatus
                defer { try? FileManager.default.removeItem(at: outputURL) }
                guard status == 0 else {
                    handleAppInfoFetchFailure(
                        stage: stage,
                        message: AppStoreVersion.errorMessage(in: output)
                            ?? "读取 App Store Connect App 信息失败。"
                    )
                    return
                }
                let response = try JSONDecoder().decode(
                    AppStoreAppsResponse.self,
                    from: Data(contentsOf: outputURL)
                )
                saveAppInfoCache(response.apps, authKey: authKey)
                appInfoFetchStage = .idle
                if response.apps.isEmpty {
                    operationStatus = "未读取到可访问的 App"
                    operationStatusSystemImage = "xmark.circle"
                    alertMessage = "该 API Key 没有可访问的 App，请确认 Key 所属账号与权限。"
                } else if stage == .fast {
                    presentAppInfo(response.apps)
                    runAppInfoScript(stage: .full, authKey: authKey)
                } else if !appInfoMatches.isEmpty {
                    appInfoMatches = response.apps
                    appInfoCacheHint = nil
                    operationStatus = "App 信息已刷新，请选择要填充的 App"
                    operationStatusSystemImage = "checkmark.circle"
                } else if appInfoRoundDidPresent {
                    operationStatus = "App 信息已刷新，缓存已更新（共 \(response.apps.count) 个 App）。"
                    operationStatusSystemImage = "checkmark.circle"
                } else {
                    presentAppInfo(response.apps)
                }
            } catch {
                handleAppInfoFetchFailure(stage: stage, message: error.localizedDescription)
            }
        }
    }

    private func handleAppInfoFetchFailure(stage: AppInfoFetchStage, message: String) {
        appInfoFetchStage = .idle
        guard !appInfoRoundDidPresent else {
            operationStatus = "App 信息刷新失败，当前展示的结果保持不变。"
            operationStatusSystemImage = "xmark.circle"
            return
        }
        operationStatus = stage == .fast ? "读取 App 信息失败" : "App 信息刷新失败"
        operationStatusSystemImage = "xmark.circle"
        alertMessage = message
    }

    private var appInfoCacheURL: URL {
        storageDirectoryURL.appending(path: "app_store_apps_cache.json")
    }

    private func loadAppInfoCache(matching authKey: String) -> AppStoreAppsCache? {
        guard let data = try? Data(contentsOf: appInfoCacheURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let cache = try? decoder.decode(AppStoreAppsCache.self, from: data),
              cache.authKey == authKey else {
            return nil
        }
        return cache
    }

    private func saveAppInfoCache(_ apps: [AppStoreAppSummary], authKey: String) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(
            AppStoreAppsCache(authKey: authKey, apps: apps, fetchedAt: Date())
        ) else { return }
        try? data.write(to: appInfoCacheURL, options: .atomic)
    }

    func updateConfiguration(_ newValue: AppStoreReleaseConfiguration) {
        resetVersionsIfContextChanged(from: configuration, to: newValue)
        configuration = AppStoreReleaseConfigurationFile.normalizedForApp(newValue)
        saveStatus = .saving
        saveConfiguration()
    }

    func importConfiguration(from sourceURL: URL) {
        let hasAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if hasAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        do {
            let imported = AppStoreReleaseConfigurationFile.normalizedImportedConfiguration(
                try AppStoreReleaseConfigurationFile.load(from: sourceURL)
            )
            try AppStoreReleaseConfigurationFile.save(imported, to: configURL)
            configuration = imported
            versionListing = nil
            versionRequestStatus = "配置已更新，请重新读取 App Store Connect 版本。"
            configurationRevision = UUID()
            isFirstUse = false
            saveStatus = .saved
            try reloadMaterials()
            operationStatus = "配置导入完成"
            operationStatusSystemImage = "checkmark.circle"
        } catch {
            alertMessage = "配置导入失败：\(error.localizedDescription)"
        }
    }

    func runImport() {
        run(
            scriptName: "import_feishu_store_localizations",
            title: "正在从飞书导入物料",
            successTitle: "物料导入完成",
            reloadsMaterials: true
        )
    }

    func runUpload() {
        let skipsScreenshots = configuration.map {
            AppStoreReleaseConfigurationFile.existingDirectory(
                $0.upload.screenshotsRoot,
                relativeTo: configURL
            ) == nil
        } ?? true
        run(
            scriptName: "upload_localizations",
            title: "正在上传到 App Store Connect",
            successTitle: "App Store Connect 上传完成",
            reloadsMaterials: false,
            additionalArguments: skipsScreenshots ? ["--skip-screenshots"] : []
        )
    }

    private func run(
        scriptName: String,
        title: String,
        successTitle: String,
        reloadsMaterials: Bool,
        additionalArguments: [String] = []
    ) {
        guard !isRunning, configuration != nil else { return }
        guard saveConfiguration() else { return }
        guard let scriptURL = AppStoreReleaseConfigurationFile.scriptURL(named: scriptName) else {
            alertMessage = "App 内缺少脚本：\(scriptName).py"
            return
        }

        isRunning = true
        output = ""
        operationStatus = title
        operationStatusSystemImage = "terminal"

        Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await StreamingProcess.run(
                    executableURL: URL(fileURLWithPath: "/bin/zsh"),
                    arguments: [
                        "-l",
                        "-c",
                        "exec python3 -u \"$@\"",
                        "devkit",
                        scriptURL.path,
                        "--config",
                        configURL.path,
                    ] + additionalArguments,
                    currentDirectoryURL: storageDirectoryURL
                ) { chunk in
                    Task { @MainActor [weak self] in
                        self?.output.append(chunk)
                    }
                }
                let status = result.terminationStatus
                isRunning = false
                if status == 0 {
                    operationStatus = successTitle
                    operationStatusSystemImage = "checkmark.circle"
                    if reloadsMaterials {
                        try reloadMaterials()
                    }
                } else {
                    operationStatus = "执行失败（退出码 \(status)）"
                    operationStatusSystemImage = "xmark.circle"
                    if scriptName == "upload_localizations",
                       let expectedVersion = configuration?.app.versionString,
                       let missingVersion = AppStoreVersion.missingVersion(
                           in: result.output,
                           expectedVersion: expectedVersion
                       ) {
                        loadVersions(forMissingVersion: missingVersion)
                    } else {
                        alertMessage = "脚本执行失败，退出码 \(status)。请查看执行日志。"
                    }
                }
            } catch {
                isRunning = false
                operationStatus = "执行失败"
                operationStatusSystemImage = "xmark.circle"
                alertMessage = error.localizedDescription
            }
        }
    }

    private func runVersionRequest(creating versionString: String? = nil, missingVersion: String? = nil) {
        guard !isVersionRequestRunning, !isRunning, configuration != nil else { return }
        guard saveConfiguration() else { return }
        guard let scriptURL = AppStoreReleaseConfigurationFile.scriptURL(named: "app_store_versions") else {
            alertMessage = "App 内缺少脚本：app_store_versions.py"
            return
        }

        let command = versionString == nil ? "list" : "create"
        isVersionRequestRunning = true
        versionRequestStatus = command == "create" ? "正在创建 App Store 版本" : "正在读取 App Store Connect 版本"
        operationStatus = versionRequestStatus
        operationStatusSystemImage = "terminal"
        if missingVersion == nil { output = "" }
        let outputURL = storageDirectoryURL.appending(path: "app_store_versions-\(UUID().uuidString).json")
        var arguments = [
            "-l",
            "-c",
            "exec python3 -B -u \"$@\"",
            "devkit",
            scriptURL.path,
            "--config",
            configURL.path,
            "--output",
            outputURL.path,
            command,
        ]
        if let versionString {
            arguments += ["--version-string", versionString]
        }

        Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await StreamingProcess.run(
                    executableURL: URL(fileURLWithPath: "/bin/zsh"),
                    arguments: arguments,
                    currentDirectoryURL: storageDirectoryURL
                ) { chunk in
                    Task { @MainActor [weak self] in
                        self?.output.append(chunk)
                    }
                }
                let status = result.terminationStatus
                defer { try? FileManager.default.removeItem(at: outputURL) }
                guard status == 0 else {
                    isVersionRequestRunning = false
                    versionListing = nil
                    versionRequestStatus = AppStoreVersion.errorMessage(in: result.output)
                        ?? "App Store Connect 版本操作失败，请刷新后重试。"
                    operationStatus = "版本操作失败（退出码 \(status)）"
                    operationStatusSystemImage = "xmark.circle"
                    alertMessage = versionRequestStatus
                    return
                }
                let response = try JSONDecoder().decode(
                    AppStoreVersionsResponse.self,
                    from: Data(contentsOf: outputURL)
                )
                versionListing = response
                if let versionString {
                    var updatedConfiguration = configuration
                    updatedConfiguration?.app.versionString = versionString
                    if let updatedConfiguration {
                        configuration = AppStoreReleaseConfigurationFile.normalizedForApp(updatedConfiguration)
                        _ = saveConfiguration()
                    }
                    versionRequestStatus = "版本 \(versionString) 已创建并设为当前上传目标。"
                } else if let missingVersion, response.versions.contains(where: { $0.versionString == missingVersion }) {
                    versionRequestStatus = "版本 \(missingVersion) 已出现在列表中，无需重复创建。"
                } else {
                    versionRequestStatus = "已读取 \(response.versions.count) 个 iOS 版本。"
                }
                if let reason = response.creationBlockedReason {
                    versionRequestStatus += reason
                }
                if let missingVersion {
                    versionManagerRequest = response.canCreate(missingVersion) ? missingVersion : ""
                    operationStatus = "物料未上传，请确认版本 \(missingVersion) 的状态。"
                    operationStatusSystemImage = "exclamationmark.circle"
                } else {
                    operationStatus = versionRequestStatus
                    operationStatusSystemImage = "checkmark.circle"
                }
                isVersionRequestRunning = false
            } catch {
                isVersionRequestRunning = false
                versionListing = nil
                versionRequestStatus = "版本操作失败。"
                operationStatus = "版本操作失败"
                operationStatusSystemImage = "xmark.circle"
                alertMessage = error.localizedDescription
            }
        }
    }

    private func resetVersionsIfContextChanged(
        from oldConfiguration: AppStoreReleaseConfiguration?,
        to newConfiguration: AppStoreReleaseConfiguration
    ) {
        guard oldConfiguration.map(versionContext) != versionContext(newConfiguration) else {
            return
        }
        versionListing = nil
        versionRequestStatus = "配置已更新，请重新读取 App Store Connect 版本。"
    }

    private func versionContext(_ configuration: AppStoreReleaseConfiguration) -> [String] {
        [
            configuration.auth.issuerID,
            configuration.auth.keyID,
            configuration.auth.privateKeyPath,
            configuration.app.appID,
            configuration.app.bundleID,
            configuration.app.platform,
        ]
    }

    @discardableResult
    private func saveConfiguration() -> Bool {
        guard let configuration else { return false }
        do {
            let normalized = AppStoreReleaseConfigurationFile.normalizedForApp(configuration)
            self.configuration = normalized
            try AppStoreReleaseConfigurationFile.save(normalized, to: configURL)
            saveStatus = .saved
            return true
        } catch {
            saveStatus = .failed(error.localizedDescription)
            alertMessage = error.localizedDescription
            return false
        }
    }

    private func reloadMaterials() throws {
        guard let configuration else { return }
        let rootURL = AppStoreReleaseConfigurationFile.resolvedDirectory(
            configuration.importSettings.localizationsRoot,
            relativeTo: configURL
        )
        materials = try AppStoreMaterialLoader.load(from: rootURL)
        if !materials.contains(where: { $0.id == selectedMaterialID }) {
            selectedMaterialID = materials.first?.id
        }
    }
}

#Preview {
    NavigationStack {
        AppStoreReleaseView()
    }
    .frame(width: 1_100, height: 760)
}

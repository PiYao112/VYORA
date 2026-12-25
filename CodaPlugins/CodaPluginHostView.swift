
import SwiftUI
import UniformTypeIdentifiers
import CryptoKit

// MARK: - 在线插件目录模型

private struct CodaRemoteIndex: Decodable {
    let name: String?
    let plugins: [CodaRemotePlugin]
}

private struct CodaRemotePlugin: Decodable, Identifiable {
    let id: String
    let name: String
    let version: String
    let description: String?
    let author: String?
    let url: String
    let sha256: String?
}

// MARK: - 音乐源管理页面

@MainActor
struct CodaPluginHostView: View {
    @StateObject private var manager = CodaPluginManager.shared

    @State private var showingImporter = false
    @State private var showingDeleteConfirmation = false
    @State private var pluginPendingDeletion: CodaPluginInfo?

    @State private var alertMessage = ""
    @State private var showingAlert = false

    @State private var repositoryURL =
        "https://raw.githubusercontent.com/meizijiu-18/coda-plugins/main/index.json"

    @State private var remotePlugins: [CodaRemotePlugin] = []
    @State private var repositoryName = "在线音乐源"
    @State private var isLoadingRepository = false
    @State private var installingPluginID: String?
    @State private var repositoryLoaded = false

    var body: some View {
        List {
            addressSection
            remotePluginsSection
            localInstallSection
            installedPluginsSection
            informationSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle("音乐源管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    manager.refreshInstalledPlugins()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(manager.isBusy || isLoadingRepository)
                .accessibilityLabel("刷新插件列表")
            }
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: false,
            onCompletion: handleImport
        )
        .confirmationDialog(
            "确定卸载这个插件？",
            isPresented: $showingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("卸载插件", role: .destructive) {
                deletePendingPlugin()
            }
            Button("取消", role: .cancel) {
                pluginPendingDeletion = nil
            }
        } message: {
            Text("卸载后需要重新安装插件包才能使用。")
        }
        .alert("音乐源管理", isPresented: $showingAlert) {
            Button("好", role: .cancel) { }
        } message: {
            Text(alertMessage)
        }
        .onAppear {
            manager.refreshInstalledPlugins()
        }
    }

    // MARK: - 按地址添加

    private var addressSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Label("按地址添加", systemImage: "link")
                    .font(.headline)

                TextField(
                    "粘贴插件目录 index.json 地址",
                    text: $repositoryURL
                )
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)

                Button {
                    Task {
                        await loadRepository()
                    }
                } label: {
                    HStack {
                        Spacer()
                        if isLoadingRepository {
                            ProgressView()
                                .tint(.white)
                            Text("正在读取音乐源...")
                        } else {
                            Image(systemName: "arrow.down.circle.fill")
                            Text("读取在线音乐源")
                        }
                        Spacer()
                    }
                    .padding(.vertical, 5)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isLoadingRepository || installingPluginID != nil)

                Text("输入 Coda 插件目录地址，读取后即可在线查看和安装插件。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
        } header: {
            Text("在线音乐源")
        }
    }

    // MARK: - 在线插件列表

    private var remotePluginsSection: some View {
        Section {
            if !repositoryLoaded {
                VStack(alignment: .leading, spacing: 6) {
                    Label("尚未读取在线目录", systemImage: "cloud")
                        .font(.subheadline)
                    Text("输入地址后点击“读取在线音乐源”。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            } else if remotePlugins.isEmpty {
                ContentUnavailableView(
                    "没有找到插件",
                    systemImage: "music.note.list",
                    description: Text("请检查在线目录内容。")
                )
            } else {
                ForEach(remotePlugins) { plugin in
                    remotePluginRow(plugin)
                }
            }
        } header: {
            HStack {
                Text(repositoryName)
                Spacer()
                if repositoryLoaded {
                    Text("\(remotePlugins.count) 个插件")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func remotePluginRow(
        _ plugin: CodaRemotePlugin
    ) -> some View {
        let installed = manager.plugins.contains {
            $0.id == plugin.id
        }

        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "music.note")
                    .font(.title2)
                    .foregroundStyle(.tint)
                    .frame(width: 35, height: 35)
                    .background(
                        Color.accentColor.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 9)
                    )

                VStack(alignment: .leading, spacing: 4) {
                    Text(plugin.name)
                        .font(.headline)

                    Text("版本 \(plugin.version) · \(plugin.id)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    if let author = plugin.author,
                       !author.isEmpty {
                        Text("作者：\(author)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                if installed {
                    Label("已安装", systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }

            if let description = plugin.description,
               !description.isEmpty {
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
            }

            Button {
                Task {
                    await installRemotePlugin(plugin)
                }
            } label: {
                HStack {
                    Spacer()
                    if installingPluginID == plugin.id {
                        ProgressView()
                            .padding(.trailing, 5)
                        Text("正在下载并安装...")
                    } else if installed {
                        Label("重新安装", systemImage: "arrow.clockwise")
                    } else {
                        Label("下载并安装", systemImage: "arrow.down.circle.fill")
                    }
                    Spacer()
                }
            }
            .buttonStyle(.bordered)
            .disabled(
                installingPluginID != nil ||
                isLoadingRepository ||
                manager.isBusy
            )
        }
        .padding(.vertical, 8)
    }

    // MARK: - 读取在线目录

    private func loadRepository() async {
        let cleanURL = repositoryURL.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        guard let url = URL(string: cleanURL),
              let scheme = url.scheme?.lowercased(),
              ["https", "http"].contains(scheme),
              url.host != nil else {
            showMessage("请输入有效的 HTTP 或 HTTPS 目录地址。")
            return
        }

        isLoadingRepository = true
        defer { isLoadingRepository = false }

        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 25
            request.cachePolicy = .reloadIgnoringLocalCacheData

            let (data, response) = try await URLSession.shared.data(
                for: request
            )

            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else {
                throw RemotePluginError.serverResponse
            }

            let index = try JSONDecoder().decode(
                CodaRemoteIndex.self,
                from: data
            )

            guard !index.plugins.isEmpty else {
                throw RemotePluginError.emptyIndex
            }

            remotePlugins = index.plugins
            repositoryName = index.name ?? "在线音乐源"
            repositoryLoaded = true

            showMessage(
                "读取成功！共找到 \(index.plugins.count) 个插件。"
            )
        } catch {
            repositoryLoaded = false
            remotePlugins = []
            showMessage("读取目录失败：\(error.localizedDescription)")
        }
    }

    // MARK: - 下载并安装在线插件

    private func installRemotePlugin(
        _ plugin: CodaRemotePlugin
    ) async {
        guard let url = URL(string: plugin.url),
              let scheme = url.scheme?.lowercased(),
              ["https", "http"].contains(scheme),
              url.host != nil else {
            showMessage("插件下载地址无效。")
            return
        }

        installingPluginID = plugin.id
        defer { installingPluginID = nil }

        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 60
            request.cachePolicy = .reloadIgnoringLocalCacheData

            let (data, response) = try await URLSession.shared.data(
                for: request
            )

            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else {
                throw RemotePluginError.downloadFailed
            }

            guard !data.isEmpty else {
                throw RemotePluginError.emptyPackage
            }

            // 校验在线目录提供的 SHA-256
            if let expectedHash = plugin.sha256,
               !expectedHash.isEmpty {
                let digest = SHA256.hash(data: data)
                let actualHash = digest.map {
                    String(format: "%02x", $0)
                }.joined()

                guard actualHash.lowercased() ==
                        expectedHash.lowercased() else {
                    throw RemotePluginError.hashMismatch
                }
            }

            let temporaryURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(
                    "\(UUID().uuidString).codaplugin"
                )

            try data.write(to: temporaryURL, options: .atomic)

            defer {
                try? FileManager.default.removeItem(at: temporaryURL)
            }

            try await manager.installPlugin(
                from: temporaryURL,
                expectedSHA256: plugin.sha256
            )

            manager.refreshInstalledPlugins()

            showMessage(
                "\(plugin.name) \(plugin.version) 安装成功！"
            )
        } catch {
            showMessage(
                "\(plugin.name) 安装失败：\(error.localizedDescription)"
            )
        }
    }

    // MARK: - 本地文件安装

    private var localInstallSection: some View {
        Section {
            Button {
                showingImporter = true
            } label: {
                Label(
                    "从文件导入 .codaplugin",
                    systemImage: "folder.badge.plus"
                )
            }
            .disabled(manager.isBusy || installingPluginID != nil)
        } header: {
            Text("本地安装")
        } footer: {
            Text("也可以从 iPhone“文件”中选择已有的 .codaplugin 插件包。")
        }
    }

    // MARK: - 已安装插件

    private var installedPluginsSection: some View {
        Section {
            if manager.plugins.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "puzzlepiece.extension")
                        .font(.system(size: 34))
                        .foregroundStyle(.secondary)

                    Text("还没有安装音乐插件")
                        .font(.headline)

                    Text("读取在线目录或导入插件文件即可开始安装。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .listRowBackground(Color.clear)
            } else {
                ForEach(manager.plugins) { plugin in
                    pluginRow(plugin)
                }
            }
        } header: {
            HStack {
                Text("已安装插件")
                Spacer()
                Text("\(manager.plugins.count) 个")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func pluginRow(
        _ plugin: CodaPluginInfo
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "music.note.list")
                    .font(.system(size: 23))
                    .foregroundStyle(.tint)
                    .frame(width: 36, height: 36)
                    .background(
                        Color.accentColor.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 10)
                    )

                VStack(alignment: .leading, spacing: 4) {
                    Text(plugin.name)
                        .font(.headline)

                    Text("版本 \(plugin.version) · \(plugin.id)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(statusColor(plugin.status))
                            .frame(width: 7, height: 7)

                        Text(plugin.status.rawValue)
                            .font(.caption)
                            .foregroundStyle(statusColor(plugin.status))
                    }
                }

                Spacer()

                Menu {
                    if manager.isPluginRunning(id: plugin.id) {
                        Button {
                            manager.unloadPlugin(id: plugin.id)
                        } label: {
                            Label("停止插件", systemImage: "stop.circle")
                        }
                    } else {
                        Button {
                            loadPlugin(plugin)
                        } label: {
                            Label("运行插件", systemImage: "play.circle")
                        }
                    }

                    Button(role: .destructive) {
                        pluginPendingDeletion = plugin
                        showingDeleteConfirmation = true
                    } label: {
                        Label("卸载插件", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
            }

            if let error = plugin.errorMessage,
               !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            if manager.isPluginRunning(id: plugin.id) {
                NavigationLink {
                    CodaPluginContainerView(
                        pluginID: plugin.id,
                        manager: manager
                    )
                } label: {
                    Label("进入插件", systemImage: "arrow.up.right.square")
                        .font(.subheadline.weight(.medium))
                }
            } else {
                Button {
                    loadPlugin(plugin)
                } label: {
                    Label("运行插件", systemImage: "play.fill")
                        .font(.subheadline.weight(.medium))
                }
            }

            let sources = manager.registeredSources(for: plugin.id)

            if !sources.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("已注册音乐源")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    ForEach(sources) { source in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(source.name)
                                .font(.caption.weight(.medium))

                            if !source.description.isEmpty {
                                Text(source.description)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .padding(.vertical, 8)
    }

    // MARK: - 管理说明

    private var informationSection: some View {
        Section {
            Label("在线目录读取", systemImage: "cloud")
            Label("插件下载与完整性校验", systemImage: "checkmark.shield")
            Label("本地插件导入", systemImage: "folder")
            Label("插件运行与停止", systemImage: "playpause")
            Label("插件卸载", systemImage: "trash")
        } header: {
            Text("管理功能")
        } footer: {
            Text("在线安装只负责获取和安装插件包。插件的搜索、登录、歌词和播放能力，还需要插件运行时与 VYORA 播放器接口兼容。")
        }
    }

    // MARK: - 操作处理

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }

            Task {
                do {
                    try await manager.installPlugin(from: url)
                    manager.refreshInstalledPlugins()
                    showMessage(
                        "插件安装成功：\(url.deletingPathExtension().lastPathComponent)"
                    )
                } catch {
                    showMessage("安装失败：\(error.localizedDescription)")
                }
            }

        case .failure(let error):
            showMessage("无法选择插件文件：\(error.localizedDescription)")
        }
    }

    private func loadPlugin(_ plugin: CodaPluginInfo) {
        do {
            try manager.loadPlugin(id: plugin.id)
            showMessage("\(plugin.name) 已启动。")
        } catch {
            showMessage("插件启动失败：\(error.localizedDescription)")
        }
    }

    private func deletePendingPlugin() {
        guard let plugin = pluginPendingDeletion else { return }

        do {
            try manager.removePlugin(id: plugin.id)
            showMessage("已卸载：\(plugin.name)")
        } catch {
            showMessage("卸载失败：\(error.localizedDescription)")
        }

        pluginPendingDeletion = nil
    }

    private func showMessage(_ message: String) {
        alertMessage = message
        showingAlert = true
    }

    private func statusColor(_ status: CodaPluginStatus) -> Color {
        switch status {
        case .running: return .green
        case .loading: return .orange
        case .failed: return .red
        case .installed: return .secondary
        case .notInstalled: return .secondary
        }
    }
}

// MARK: - 在线目录错误

private enum RemotePluginError: LocalizedError {
    case serverResponse
    case emptyIndex
    case downloadFailed
    case emptyPackage
    case hashMismatch

    var errorDescription: String? {
        switch self {
        case .serverResponse:
            return "服务器响应异常。"
        case .emptyIndex:
            return "目录中没有可用插件。"
        case .downloadFailed:
            return "插件下载失败，请检查网络。"
        case .emptyPackage:
            return "下载到的插件文件为空。"
        case .hashMismatch:
            return "SHA-256 校验失败，插件文件可能已损坏或被修改。"
        }
    }
}

// MARK: - 插件运行详情页

@MainActor
struct CodaPluginContainerView: View {
    let pluginID: String
    @ObservedObject var manager: CodaPluginManager

    var body: some View {
        Group {
            if let plugin = manager.plugin(id: pluginID) {
                List {
                    Section("插件信息") {
                        LabeledContent("名称", value: plugin.name)
                        LabeledContent("版本", value: plugin.version)
                        LabeledContent("插件 ID", value: plugin.id)
                        LabeledContent("状态", value: plugin.status.rawValue)
                    }

                    Section("已注册音乐源") {
                        let sources = manager.registeredSources(for: pluginID)

                        if sources.isEmpty {
                            Text("插件尚未注册音乐源")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(sources) { source in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(source.name)
                                        .font(.headline)

                                    if !source.description.isEmpty {
                                        Text(source.description)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }

                                    Text(source.id)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.vertical, 3)
                            }
                        }
                    }

                    if let error = plugin.errorMessage,
                       !error.isEmpty {
                        Section("错误信息") {
                            Text(error)
                                .foregroundStyle(.red)
                        }
                    }

                    Section {
                        if manager.isPluginRunning(id: pluginID) {
                            Button(role: .destructive) {
                                manager.unloadPlugin(id: pluginID)
                            } label: {
                                Label("停止插件", systemImage: "stop.circle")
                            }
                        } else {
                            Button {
                                do {
                                    try manager.loadPlugin(id: pluginID)
                                } catch {
                                    // 错误显示在插件状态中
                                }
                            } label: {
                                Label("运行插件", systemImage: "play.circle.fill")
                            }
                        }
                    }

                    Section("运行能力说明") {
                        Label(
                            "插件运行详情页已连接管理器。",
                            systemImage: "checkmark.circle"
                        )

                        Text("目前可查看插件状态和已注册音乐源。插件自身的搜索、登录及播放界面，需要后续完成 JavaScript 插件 API 与播放器的连接后才能显示。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                ContentUnavailableView(
                    "找不到插件",
                    systemImage: "puzzlepiece.extension",
                    description: Text("请返回音乐源管理页面刷新插件列表。")
                )
            }
        }
        .navigationTitle("插件详情")
        .navigationBarTitleDisplayMode(.inline)
    }
}

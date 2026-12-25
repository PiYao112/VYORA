import SwiftUI
import UniformTypeIdentifiers

// MARK: - 在线音乐源目录模型
private struct VYORAMusicSourceCatalog: Decodable {
    let name: String?
    let plugins: [VYORAMusicSourcePackage]
}

private struct VYORAMusicSourcePackage: Decodable, Identifiable {
    let id: String
    let name: String
    let version: String
    let description: String?
    let author: String?
    let url: String
    let sha256: String?
}

/// VYORA 音乐源管理：在线市场、网址添加、本地导入和插件运行入口。
@MainActor
struct CodaPluginHostView: View {
    @StateObject private var manager = CodaPluginManager.shared

    @State private var showingImporter = false
    @State private var showingDeleteConfirmation = false
    @State private var pluginPendingDeletion: CodaPluginInfo?
    @State private var alertMessage: String?
    @State private var showingAlert = false
    @State private var isInstalling = false
    @State private var isLoadingCatalog = false
    @State private var selectedPluginID: String?
    @State private var showPluginContainer = false
    @State private var catalogPlugins: [VYORAMusicSourcePackage] = []
    @State private var catalogSearchText = ""
    @State private var customURLInput = ""

    @AppStorage("VYORA.lastUsedMusicSourceID") private var lastUsedMusicSourceID = ""
    @AppStorage("VYORA.musicSourceCatalogURL") private var savedCatalogURL = "https://raw.githubusercontent.com/meizijiu-18/coda-plugins/main/index.json"

    private var filteredCatalogPlugins: [VYORAMusicSourcePackage] {
        let keyword = catalogSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return catalogPlugins }
        return catalogPlugins.filter {
            $0.name.localizedCaseInsensitiveContains(keyword)
                || $0.id.localizedCaseInsensitiveContains(keyword)
                || ($0.description ?? "").localizedCaseInsensitiveContains(keyword)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                onlineCatalogSection
                addByURLSection
                localInstallSection
                installedPluginsSection
                informationSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("音乐源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { refreshCatalog() } label: {
                        if isLoadingCatalog { ProgressView() }
                        else { Image(systemName: "arrow.clockwise") }
                    }
                    .disabled(isLoadingCatalog || isInstalling || manager.isBusy)
                    .accessibilityLabel("刷新在线音乐源")
                }
            }
            .navigationDestination(isPresented: $showPluginContainer) {
                if let id = selectedPluginID {
                    CodaPluginContainerView(pluginID: id, manager: manager)
                } else {
                    ContentUnavailableView("没有选择音乐源", systemImage: "music.note")
                }
            }
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: [.item],
                allowsMultipleSelection: false,
                onCompletion: handleImport
            )
            .confirmationDialog(
                "确定卸载这个音乐源？",
                isPresented: $showingDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("卸载音乐源", role: .destructive) { deletePendingPlugin() }
                Button("取消", role: .cancel) { pluginPendingDeletion = nil }
            } message: {
                Text("卸载后需要重新从在线市场、网址或文件导入。")
            }
            .alert("音乐源", isPresented: $showingAlert) {
                Button("好", role: .cancel) { }
            } message: {
                Text(alertMessage ?? "操作完成")
            }
            .task {
                manager.refreshInstalledPlugins()
                customURLInput = savedCatalogURL
                refreshCatalog()
                restoreLastUsedSource()
            }
        }
    }

    // MARK: 在线市场
    private var onlineCatalogSection: some View {
        Section {
            HStack(spacing: 10) {
                Image(systemName: "globe.americas.fill")
                    .font(.title2)
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text("在线音乐源市场").font(.headline)
                    Text(isLoadingCatalog ? "正在获取最新插件目录…" : "从音乐源仓库浏览并安装平台")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if isLoadingCatalog { ProgressView() }
                else { Text("\(catalogPlugins.count) 个").font(.caption).foregroundStyle(.secondary) }
            }
            TextField("搜索音乐平台", text: $catalogSearchText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            if catalogPlugins.isEmpty && !isLoadingCatalog {
                ContentUnavailableView(
                    "暂时没有在线目录",
                    systemImage: "wifi.slash",
                    description: Text("检查网络，或在下方输入音乐源目录网址后重新载入。")
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(filteredCatalogPlugins) { item in
                    catalogPluginRow(item)
                }
            }
        } header: {
            Text("在线获取")
        } footer: {
            Text("安装前会下载插件包，并在插件包内校验清单；若目录提供 SHA-256，也会进行完整性校验。")
        }
    }

    private func catalogPluginRow(_ item: VYORAMusicSourcePackage) -> some View {
        let installed = manager.plugins.contains { $0.id == item.id }
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: "music.note.list")
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 34, height: 34)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.name).font(.headline)
                    Text(item.version)
                        .font(.caption2).foregroundStyle(.secondary)
                }
                if let description = item.description, !description.isEmpty {
                    Text(description)
                        .font(.caption).foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                if let author = item.author {
                    Text("作者：\(author)")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 4)
            if installed {
                Label("已安装", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.medium)).foregroundStyle(.green)
            } else {
                Button {
                    installFromCatalog(item)
                } label: {
                    if isInstalling { ProgressView() }
                    else { Text("安装") }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(isInstalling || manager.isBusy)
            }
        }
        .padding(.vertical, 5)
    }

    // MARK: 网址添加
    private var addByURLSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 9) {
                Text("粘贴音乐源目录 index.json，或单个 .codaplugin 插件包网址。")
                    .font(.caption).foregroundStyle(.secondary)
                TextField("https://…/index.json 或 .codaplugin", text: $customURLInput)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button {
                    loadCustomURL()
                } label: {
                    Label("载入网址 / 添加音乐源", systemImage: "link.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(customURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoadingCatalog || isInstalling)
            }
            .padding(.vertical, 4)
        } header: {
            Text("通过网址添加")
        }
    }

    // MARK: 本地导入
    private var localInstallSection: some View {
        Section {
            Button { showingImporter = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "plus.app.fill")
                        .font(.system(size: 24)).foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("从文件导入音乐源").font(.headline).foregroundStyle(.primary)
                        Text("选择已下载的 .codaplugin 文件")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if isInstalling || manager.isBusy { ProgressView() }
                    else { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary) }
                }
                .padding(.vertical, 5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isInstalling || manager.isBusy)
        } header: {
            Text("本地安装")
        }
    }

    // MARK: 已安装
    private var installedPluginsSection: some View {
        Section {
            if manager.plugins.isEmpty {
                VStack(spacing: 9) {
                    Image(systemName: "puzzlepiece.extension")
                        .font(.system(size: 32)).foregroundStyle(.secondary)
                    Text("还没有安装音乐源").font(.headline)
                    Text("可以从在线市场、网址或文件添加。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 20)
                .listRowBackground(Color.clear)
            } else {
                ForEach(manager.plugins) { plugin in pluginRow(plugin) }
            }
        } header: {
            HStack {
                Text("已安装音乐源")
                Spacer()
                Text("\(manager.plugins.count) 个").foregroundStyle(.secondary)
            }
        }
    }

    private func pluginRow(_ plugin: CodaPluginInfo) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top, spacing: 11) {
                Image(systemName: "waveform")
                    .font(.title2).foregroundStyle(.tint)
                    .frame(width: 36, height: 36)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 4) {
                    Text(plugin.name).font(.headline)
                    Text("版本 \(plugin.version) · \(plugin.id)")
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                    HStack(spacing: 5) {
                        Circle().fill(statusColor(plugin.status)).frame(width: 7, height: 7)
                        Text(plugin.status.rawValue).font(.caption).foregroundStyle(statusColor(plugin.status))
                    }
                }
                Spacer(minLength: 3)
                Menu {
                    if manager.isPluginRunning(id: plugin.id) {
                        Button { manager.unloadPlugin(id: plugin.id) } label: {
                            Label("停止音乐源", systemImage: "stop.circle")
                        }
                    } else {
                        Button { runPlugin(plugin) } label: {
                            Label("运行并打开", systemImage: "play.circle")
                        }
                    }
                    Button(role: .destructive) {
                        pluginPendingDeletion = plugin
                        showingDeleteConfirmation = true
                    } label: { Label("卸载音乐源", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(.secondary)
                }
            }
            if let error = plugin.errorMessage, !error.isEmpty {
                Text(error).font(.caption).foregroundStyle(.red)
            }
            if manager.isPluginRunning(id: plugin.id) {
                Button { openContainer(for: plugin) } label: {
                    Label("打开音乐源工作台", systemImage: "rectangle.inset.filled.and.person.filled")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button { runPlugin(plugin) } label: {
                    Label("运行音乐源", systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 7)
    }

    private var informationSection: some View {
        Section {
            Label("在线市场、网址和本地文件均可添加", systemImage: "arrow.down.circle")
            Label("插件由 JavaScriptCore 执行", systemImage: "curlybraces")
            Label("网页授权由内置网页会话承载", systemImage: "safari")
            Label("运行后进入 VYORA 原生音乐源工作台", systemImage: "app")
        } header: {
            Text("运行方式")
        } footer: {
            Text("插件的搜索、歌曲列表、歌词和音频播放，需要插件 API 与 VYORA 播放器接口完成对应连接。")
        }
    }

    // MARK: 目录与网址操作
    private func refreshCatalog() {
        let urlString = savedCatalogURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !urlString.isEmpty else { return }
        loadCatalog(urlString: urlString, persistURL: false)
    }

    private func loadCustomURL() {
        let value = customURLInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: value),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              url.host != nil else {
            alertMessage = "网址格式不正确，请输入 http 或 https 开头的有效网址。"
            showingAlert = true
            return
        }

        if url.path.lowercased().hasSuffix(".codaplugin") {
            installDirectPackage(from: value)
        } else {
            loadCatalog(urlString: value, persistURL: true)
        }
    }

    private func loadCatalog(urlString: String, persistURL: Bool) {
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), url.host != nil else {
            alertMessage = "音乐源目录网址无效。"
            showingAlert = true
            return
        }

        isLoadingCatalog = true
        Task {
            defer { isLoadingCatalog = false }
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 25
                request.setValue("application/json", forHTTPHeaderField: "Accept")
                let (data, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse,
                   !(200...299).contains(http.statusCode) {
                    throw MusicSourceWebError.httpStatus(http.statusCode)
                }
                let catalog = try JSONDecoder().decode(VYORAMusicSourceCatalog.self, from: data)
                catalogPlugins = catalog.plugins
                if persistURL {
                    savedCatalogURL = urlString
                }
                if catalog.plugins.isEmpty {
                    alertMessage = "目录已读取，但里面没有可用插件。"
                    showingAlert = true
                }
            } catch {
                alertMessage = "读取音乐源目录失败：\(error.localizedDescription)"
                showingAlert = true
            }
        }
    }

    private func installFromCatalog(_ item: VYORAMusicSourcePackage) {
        installPackage(urlString: item.url, expectedSHA256: item.sha256, displayName: item.name)
    }

    private func installDirectPackage(from urlString: String) {
        installPackage(urlString: urlString, expectedSHA256: nil, displayName: URL(string: urlString)?.deletingPathExtension().lastPathComponent ?? "音乐源")
    }

    private func installPackage(urlString: String, expectedSHA256: String?, displayName: String) {
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), url.host != nil else {
            alertMessage = "插件下载网址无效。"
            showingAlert = true
            return
        }

        isInstalling = true
        Task {
            let temporaryURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("VYORA-\(UUID().uuidString).codaplugin")
            defer {
                isInstalling = false
                try? FileManager.default.removeItem(at: temporaryURL)
            }
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 60
                let (data, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse,
                   !(200...299).contains(http.statusCode) {
                    throw MusicSourceWebError.httpStatus(http.statusCode)
                }
                guard data.count >= 4,
                      data.prefix(2) == Data([0x50, 0x4B]) else {
                    throw MusicSourceWebError.invalidPackage
                }
                try data.write(to: temporaryURL, options: .atomic)
                try await manager.installPlugin(from: temporaryURL, expectedSHA256: expectedSHA256)
                manager.refreshInstalledPlugins()
                alertMessage = "音乐源安装成功：\(displayName)"
                showingAlert = true
            } catch {
                alertMessage = "安装失败：\(error.localizedDescription)"
                showingAlert = true
            }
        }
    }

    // MARK: 插件运行
    private func runPlugin(_ plugin: CodaPluginInfo) {
        do {
            if !manager.isPluginRunning(id: plugin.id) {
                try manager.loadPlugin(id: plugin.id)
            }
            openContainer(for: plugin)
        } catch {
            alertMessage = "\(plugin.name) 启动失败：\(error.localizedDescription)"
            showingAlert = true
        }
    }

    private func restoreLastUsedSource() {
        guard !lastUsedMusicSourceID.isEmpty else { return }
        guard let plugin = manager.plugin(id: lastUsedMusicSourceID) else {
            lastUsedMusicSourceID = ""
            return
        }
        do {
            if !manager.isPluginRunning(id: plugin.id) {
                try manager.loadPlugin(id: plugin.id)
            }
            openContainer(for: plugin)
        } catch {
            alertMessage = "无法恢复上次使用的音乐源：\(error.localizedDescription)"
            showingAlert = true
        }
    }

    private func openContainer(for plugin: CodaPluginInfo) {
        lastUsedMusicSourceID = plugin.id
        selectedPluginID = plugin.id
        showPluginContainer = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            showPluginContainer = true
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let hasAccess = url.startAccessingSecurityScopedResource()
            isInstalling = true
            Task {
                defer {
                    if hasAccess { url.stopAccessingSecurityScopedResource() }
                    isInstalling = false
                }
                do {
                    try await manager.installPlugin(from: url)
                    manager.refreshInstalledPlugins()
                    alertMessage = "音乐源安装成功：\(url.deletingPathExtension().lastPathComponent)"
                    showingAlert = true
                } catch {
                    alertMessage = "安装失败：\(error.localizedDescription)"
                    showingAlert = true
                }
            }
        case .failure(let error):
            alertMessage = "无法选择插件文件：\(error.localizedDescription)"
            showingAlert = true
        }
    }

    private func deletePendingPlugin() {
        guard let plugin = pluginPendingDeletion else { return }
        do {
            try manager.removePlugin(id: plugin.id)
            if lastUsedMusicSourceID == plugin.id { lastUsedMusicSourceID = "" }
            alertMessage = "已卸载：\(plugin.name)"
        } catch {
            alertMessage = "卸载失败：\(error.localizedDescription)"
        }
        pluginPendingDeletion = nil
        showingAlert = true
    }

    private func statusColor(_ status: CodaPluginStatus) -> Color {
        switch status {
        case .running: return .green
        case .loading: return .orange
        case .failed: return .red
        case .installed, .notInstalled: return .secondary
        }
    }
}

private enum MusicSourceWebError: LocalizedError {
    case httpStatus(Int)
    case invalidPackage

    var errorDescription: String? {
        switch self {
        case .httpStatus(let code): return "服务器返回 HTTP \(code)"
        case .invalidPackage: return "下载内容不是有效的 ZIP 插件包（.codaplugin）。"
        }
    }
}

// MARK: - 原生插件运行工作台
@MainActor
struct CodaPluginContainerView: View {
    let pluginID: String
    @ObservedObject var manager: CodaPluginManager

    var body: some View {
        Group {
            if let plugin = manager.plugin(id: pluginID) {
                List {
                    Section {
                        HStack(spacing: 14) {
                            Image(systemName: "waveform.circle.fill")
                                .font(.system(size: 42)).foregroundStyle(.tint)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(plugin.name).font(.title3.bold())
                                Text("版本 \(plugin.version)").font(.caption).foregroundStyle(.secondary)
                                Label(plugin.status.rawValue, systemImage: "circle.fill")
                                    .font(.caption).foregroundStyle(manager.isPluginRunning(id: pluginID) ? Color.green : Color.secondary)
                            }
                        }
                        .padding(.vertical, 8)
                    }
                    Section("音乐源运行状态") {
                        if manager.isPluginRunning(id: pluginID) {
                            Label("JavaScriptCore 插件运行中", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        } else {
                            Label("插件已停止", systemImage: "pause.circle")
                                .foregroundStyle(.secondary)
                        }
                        Text("插件的网页登录/授权通过 Coda 的内置网页会话打开，不会跳出 VYORA。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Section("插件已注册的音乐源") {
                        let sources = manager.registeredSources(for: pluginID)
                        if sources.isEmpty {
                            Text("插件尚未注册可展示的音乐源信息。")
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            ForEach(sources) { source in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(source.name).font(.headline)
                                    if !source.description.isEmpty {
                                        Text(source.description).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.vertical, 3)
                            }
                        }
                    }
                    if let error = plugin.errorMessage, !error.isEmpty {
                        Section("错误信息") { Text(error).foregroundStyle(.red) }
                    }
                    Section("播放器连接") {
                        Label("原生搜索、歌曲列表、歌词与音频播放接口待接通", systemImage: "point.3.connected.trianglepath.dotted")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Section {
                        if manager.isPluginRunning(id: pluginID) {
                            Button(role: .destructive) {
                                manager.unloadPlugin(id: pluginID)
                            } label: { Label("停止音乐源", systemImage: "stop.circle") }
                        } else {
                            Button {
                                do { try manager.loadPlugin(id: pluginID) }
                                catch { }
                            } label: { Label("重新运行", systemImage: "play.circle.fill") }
                        }
                    }
                }
            } else {
                ContentUnavailableView("找不到音乐源", systemImage: "music.note", description: Text("请返回管理页面刷新列表。"))
            }
        }
        .navigationTitle("音乐源工作台")
        .navigationBarTitleDisplayMode(.inline)
    }
}

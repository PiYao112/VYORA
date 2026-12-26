import SwiftUI
import UniformTypeIdentifiers1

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

// MARK: - 原生音乐歌曲模型
private struct CodaMusicSong: Identifiable {
    let id: String
    let title: String
    let artist: String
    let album: String
    let duration: String
    let coverURL: URL?
    let raw: [String: Any]

    init?(raw: [String: Any]) {
        let songID = raw["id"] as? String ?? ""
        let songTitle = raw["title"] as? String ?? raw["name"] as? String ?? ""
        guard !songTitle.isEmpty else { return nil }
        id = songID.isEmpty ? UUID().uuidString : songID
        title = songTitle

        if let names = raw["artists"] as? [String] {
            artist = names.joined(separator: " / ")
        } else if let values = raw["artists"] as? [[String: Any]] {
            artist = values.compactMap { $0["name"] as? String }.joined(separator: " / ")
        } else {
            artist = raw["artists"] as? String ?? "未知歌手"
        }

        if let albumObject = raw["album"] as? [String: Any] {
            album = albumObject["name"] as? String ?? "未知专辑"
        } else {
            album = raw["album"] as? String ?? "未知专辑"
        }

        let milliseconds = raw["durationMs"] as? Double
            ?? (raw["durationMs"] as? Int).map(Double.init)
            ?? 0
        let totalSeconds = max(0, Int(milliseconds / 1000))
        duration = String(format: "%d:%02d", totalSeconds / 60, totalSeconds % 60)
        if let cover = raw["coverUrl"] as? String {
            coverURL = URL(string: cover)
        } else {
            coverURL = nil
        }
        self.raw = raw
    }
}

// MARK: - 原生插件运行工作台
@MainActor
struct CodaPluginContainerView: View {
    let pluginID: String
    @ObservedObject var manager: CodaPluginManager
    @EnvironmentObject private var audio: AudioEngineManager

    @State private var searchText = ""
    @State private var songs: [CodaMusicSong] = []
    @State private var selectedSong: CodaMusicSong?
    @State private var lyricsText = "选择歌曲后显示歌词"
    @State private var isSearching = false
    @State private var isPlayingRequest = false
    @State private var isLoadingLyrics = false
    @State private var isLoggingIn = false
    @State private var message: String?

    private var sourceID: String {
        manager.registeredSources(for: pluginID).first?.id ?? pluginID
    }

    private var pluginName: String {
        manager.plugin(id: pluginID)?.name ?? "音乐源工作台"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                playerStatusCard
                loginCard
                searchPanel
                if isSearching {
                    HStack { ProgressView(); Text("正在搜索歌曲…").font(.caption).foregroundStyle(.secondary) }
                        .frame(maxWidth: .infinity)
                }
                if !songs.isEmpty {
                    songResults
                } else if !isSearching {
                    ContentUnavailableView(
                        "搜索你喜欢的音乐",
                        systemImage: "magnifyingglass",
                        description: Text("输入歌名或歌手，搜索结果会显示在这里。")
                    )
                    .padding(.vertical, 12)
                }
                lyricsPanel
                if let message, !message.isEmpty {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(message.hasPrefix("失败") ? .red : .secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(pluginName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await login() }
                } label: {
                    if isLoggingIn { ProgressView() }
                    else { Image(systemName: "person.crop.circle.badge.key") }
                }
                .disabled(isLoggingIn || !manager.isPluginRunning(id: pluginID))
                .accessibilityLabel("登录音乐源")
            }
        }
        .task {
            if !manager.isPluginRunning(id: pluginID) {
                do { try manager.loadPlugin(id: pluginID) }
                catch { message = "失败：\(error.localizedDescription)" }
            }
        }
    }

    private var playerStatusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 42))
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 4) {
                    Text(pluginName).font(.headline)
                    Text(manager.isPluginRunning(id: pluginID) ? "音乐源已连接到 VYORA 播放器" : "音乐源未运行")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Circle()
                    .fill(manager.isPluginRunning(id: pluginID) ? Color.green : Color.secondary)
                    .frame(width: 9, height: 9)
            }
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("当前播放").font(.caption).foregroundStyle(.secondary)
                    Text(audio.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                }
                Spacer()
                Button {
                    audio.isPlaying ? audio.pause() : audio.play()
                } label: {
                    Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3)
                        .frame(width: 42, height: 42)
                        .background(.thinMaterial, in: Circle())
                }
                .disabled(audio.currentURL == nil)
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var loginCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "person.crop.circle.badge.checkmark")
                .font(.title2).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 3) {
                Text("账号登录").font(.subheadline.weight(.semibold))
                Text("在 VYORA 内打开音乐平台授权页面")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                Task { await login() }
            } label: {
                if isLoggingIn { ProgressView() }
                else { Text("网页登录") }
            }
            .buttonStyle(.bordered)
            .disabled(isLoggingIn || !manager.isPluginRunning(id: pluginID))
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var searchPanel: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索歌曲、歌手", text: $searchText)
                .submitLabel(.search)
                .onSubmit { Task { await searchSongs() } }
            Button {
                Task { await searchSongs() }
            } label: {
                if isSearching { ProgressView() }
                else { Text("搜索").fontWeight(.semibold) }
            }
            .disabled(searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSearching || !manager.isPluginRunning(id: pluginID))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    private var songResults: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("歌曲结果").font(.headline)
                Spacer()
                Text("\(songs.count) 首").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(songs) { song in
                Button {
                    selectedSong = song
                    Task { await play(song) }
                } label: {
                    HStack(spacing: 12) {
                        if let coverURL = song.coverURL {
                            AsyncImage(url: coverURL) { image in
                                image.resizable().scaledToFill()
                            } placeholder: {
                                RoundedRectangle(cornerRadius: 9).fill(.quaternary)
                            }
                            .frame(width: 48, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                        } else {
                            Image(systemName: "music.note")
                                .font(.title2).foregroundStyle(.tint)
                                .frame(width: 48, height: 48)
                                .background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(song.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                            Text(song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            Text(song.album).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Text(song.duration).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        Image(systemName: selectedSong?.id == song.id && isPlayingRequest ? "waveform" : "play.circle")
                            .font(.title3).foregroundStyle(.tint)
                    }
                    .padding(10)
                    .background(selectedSong?.id == song.id ? Color.accentColor.opacity(0.10) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 13))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isPlayingRequest)
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var lyricsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("歌词", systemImage: "text.quote").font(.headline)
                Spacer()
                if isLoadingLyrics { ProgressView() }
            }
            if let selectedSong {
                Text(selectedSong.title).font(.caption).foregroundStyle(.secondary)
            }
            Text(lyricsText)
                .font(.system(size: 14))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .padding(.vertical, 8)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func searchSongs() async {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        isSearching = true
        message = nil
        defer { isSearching = false }
        do {
            let result = try await manager.callSourceMethod(
                pluginID: pluginID,
                sourceID: sourceID,
                capability: "search@1",
                method: "searchSongs",
                arguments: [keyword, 30, 0]
            )
            let items: [[String: Any]]
            if let dictionary = result as? [String: Any] {
                items = dictionary["items"] as? [[String: Any]] ?? []
            } else {
                items = result as? [[String: Any]] ?? []
            }
            songs = items.compactMap(CodaMusicSong.init(raw:))
            if songs.isEmpty { message = "没有找到相关歌曲，请换个关键词试试。" }
        } catch {
            message = "失败：\(error.localizedDescription)"
        }
    }

    private func login() async {
        isLoggingIn = true
        message = nil
        defer { isLoggingIn = false }
        do {
            let nickname = try await manager.login(pluginID: pluginID, sourceID: sourceID)
            message = "已登录：\(nickname)"
        } catch {
            message = "失败：\(error.localizedDescription)"
        }
    }

    private func play(_ song: CodaMusicSong) async {
        selectedSong = song
        isPlayingRequest = true
        message = nil
        defer { isPlayingRequest = false }
        do {
            let result = try await manager.callSourceMethod(
                pluginID: pluginID,
                sourceID: sourceID,
                capability: "playback.audio@1",
                method: "getAudioSource",
                arguments: [song.raw, "standard"]
            )
            guard let dictionary = result as? [String: Any],
                  let urlString = dictionary["url"] as? String,
                  let url = URL(string: urlString),
                  manager.isAllowedResourceURL(pluginID: pluginID, url: urlString) else {
                throw CodaPluginContainerError.invalidAudioURL
            }
            try await audio.playRemoteTrack(from: url, title: song.title)
            message = "正在播放：\(song.title)"
            await loadLyrics(for: song)
        } catch {
            message = "失败：\(error.localizedDescription)"
        }
    }

    private func loadLyrics(for song: CodaMusicSong) async {
        isLoadingLyrics = true
        defer { isLoadingLyrics = false }
        do {
            let result = try await manager.callSourceMethod(
                pluginID: pluginID,
                sourceID: sourceID,
                capability: "lyrics@1",
                method: "getLyrics",
                arguments: [song.raw]
            )
            guard let dictionary = result as? [String: Any] else {
                lyricsText = "暂时没有可显示的歌词。"
                return
            }
            if dictionary["instrumental"] as? Bool == true {
                lyricsText = "纯音乐 · 暂无歌词"
                return
            }
            var sections: [String] = []
            if let main = dictionary["main"] as? [String: Any],
               let text = main["text"] as? String, !text.isEmpty {
                sections.append(text)
            }
            if let lrc = dictionary["lrc"] as? String, !lrc.isEmpty {
                sections.append(lrc)
            }
            if let translation = dictionary["translation"] as? String, !translation.isEmpty {
                sections.append("翻译\n\(translation)")
            }
            lyricsText = sections.isEmpty ? "暂时没有可显示的歌词。" : sections.joined(separator: "\n\n")
        } catch {
            lyricsText = "歌词获取失败：\(error.localizedDescription)"
        }
    }
}

private enum CodaPluginContainerError: LocalizedError {
    case invalidAudioURL

    var errorDescription: String? {
        switch self {
        case .invalidAudioURL: return "插件返回的音频地址无效，或该地址不在插件允许的域名范围内。"
        }
    }
}

// MARK: - 将在线音乐接入 VYORA 原生 AudioEngine
@MainActor
extension AudioEngineManager {
    func playRemoteTrack(from remoteURL: URL, title: String) async throws {
        guard let scheme = remoteURL.scheme?.lowercased(), scheme == "https" else {
            throw CodaPluginContainerError.invalidAudioURL
        }

        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let musicFolder = documents.appendingPathComponent("ImportedMusic", isDirectory: true)
        try FileManager.default.createDirectory(at: musicFolder, withIntermediateDirectories: true)

        let allowedCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_. ")
        let safeTitle = title.unicodeScalars.map { allowedCharacters.contains($0) ? String($0) : "_" }.joined()
        let cleanTitle = safeTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let fileName = cleanTitle.isEmpty ? "VYORA-Online-Track" : cleanTitle
        var fileExtension = remoteURL.pathExtension.lowercased()
        if fileExtension.isEmpty || fileExtension.count > 8 || !fileExtension.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) }) {
            fileExtension = "mp3"
        }
        let destinationURL = musicFolder.appendingPathComponent(fileName).appendingPathExtension(fileExtension)

        var request = URLRequest(url: remoteURL, timeoutInterval: 120)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148", forHTTPHeaderField: "User-Agent")
        request.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")

        let (temporaryURL, response) = try await URLSession.shared.download(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "VYORAOnlinePlayback", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "音乐服务器返回 HTTP \(http.statusCode)"])
        }

        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try FileManager.default.removeItem(at: destinationURL)
        }
        try FileManager.default.moveItem(at: temporaryURL, to: destinationURL)

        let track = MusicTrack(fileURL: destinationURL, duration: 0)
        refreshLibrary()
        try loadTrack(track)
        play()
    }
}

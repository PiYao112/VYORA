
import SwiftUI
import Foundation

struct OnlineMusicView: View {

    @EnvironmentObject private var manager: MusicSourceManager

    @StateObject private var pluginManager = CodaPluginManager.shared

    @State private var showingAddSource = false
    @State private var sourceName = ""
    @State private var sourceURL = ""
    @State private var errorMessage = ""
    @State private var searchText = ""

    @State private var showingOperationAlert = false
    @State private var operationMessage = ""
    @State private var installingPluginID: String?

    private var filteredPlugins: [CodaPlugin] {
        let keyword = searchText.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        guard !keyword.isEmpty else {
            return manager.catalogPlugins
        }

        return manager.catalogPlugins.filter {
            $0.name.localizedCaseInsensitiveContains(keyword) ||
            $0.id.localizedCaseInsensitiveContains(keyword) ||
            ($0.description ?? "").localizedCaseInsensitiveContains(keyword)
        }
    }

    var body: some View {
        NavigationStack {
            List {

                // MARK: 顶部介绍

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(
                            "VYORA 在线音乐",
                            systemImage: "music.note.list"
                        )
                        .font(.title2.bold())

                        Text("管理音乐源，安装和管理在线音乐插件")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                }

                // MARK: 音乐源

                Section("已添加的音乐源") {

                    if manager.sources.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "music.note")
                                .font(.system(size: 34))
                                .foregroundStyle(.secondary)

                            Text("暂无音乐源")
                                .font(.headline)

                            Text("点击下方按钮添加音乐源")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                        .listRowBackground(Color.clear)
                    }

                    ForEach(manager.sources) { source in
                        VStack(alignment: .leading, spacing: 12) {

                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(source.name)
                                        .font(.headline)

                                    Text(source.isEnabled ? "已启用" : "已停用")
                                        .font(.caption)
                                        .foregroundStyle(
                                            source.isEnabled
                                            ? Color.green
                                            : Color.secondary
                                        )
                                }

                                Spacer()

                                Toggle(
                                    "启用",
                                    isOn: Binding(
                                        get: { source.isEnabled },
                                        set: { _ in
                                            manager.toggleSource(id: source.id)
                                        }
                                    )
                                )
                                .labelsHidden()
                            }

                            Text(source.url)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)

                            Text(source.statusText)
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            HStack {
                                Button {
                                    Task {
                                        await manager.loadPluginCatalog(
                                            sourceID: source.id
                                        )
                                    }
                                } label: {
                                    Label(
                                        "读取插件目录",
                                        systemImage: "square.grid.2x2"
                                    )
                                }
                                .buttonStyle(.bordered)
                                .disabled(
                                    !source.isEnabled ||
                                    manager.isLoadingCatalog
                                )

                                Spacer()

                                Button {
                                    Task {
                                        await manager.testSource(id: source.id)
                                    }
                                } label: {
                                    Label(
                                        "测试连接",
                                        systemImage: "network"
                                    )
                                }
                                .buttonStyle(.bordered)
                            }

                            HStack {
                                Spacer()

                                Button(role: .destructive) {
                                    manager.deleteSource(id: source.id)
                                } label: {
                                    Label("删除音乐源", systemImage: "trash")
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding(.vertical, 8)
                    }
                }

                // MARK: 添加音乐源

                Section {
                    Button {
                        showingAddSource = true
                    } label: {
                        Label(
                            "添加音乐源",
                            systemImage: "plus.circle.fill"
                        )
                    }
                }

                // MARK: 插件目录

                Section {

                    VStack(alignment: .leading, spacing: 10) {

                        HStack {
                            Label(
                                "插件目录",
                                systemImage: "square.grid.2x2.fill"
                            )
                            .font(.headline)

                            Spacer()

                            if manager.isLoadingCatalog {
                                ProgressView()
                            }
                        }

                        if !manager.catalogSourceName.isEmpty {
                            Text(manager.catalogSourceName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Text(
                            manager.catalogStatus.isEmpty
                            ? "请先读取上方音乐源的插件目录"
                            : manager.catalogStatus
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)

                    if !manager.catalogPlugins.isEmpty {

                        TextField("搜索插件名称", text: $searchText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        ForEach(filteredPlugins) { plugin in
                            pluginRow(plugin)
                        }

                        if filteredPlugins.isEmpty {
                            Text("没有找到匹配的插件")
                                .foregroundStyle(.secondary)
                        }

                    } else if !manager.isLoadingCatalog {
                        Text("读取插件目录后，这里会显示可用插件。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 8)
                    }
                } header: {
                    Text("在线音乐插件")
                }

                // MARK: 已安装插件

                Section("已安装的插件") {

                    if pluginManager.plugins.isEmpty {
                        Text("目前还没有安装插件")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    ForEach(pluginManager.plugins) { plugin in
                        VStack(alignment: .leading, spacing: 9) {

                            HStack {
                                Text(plugin.name)
                                    .font(.headline)

                                Spacer()

                                Text(plugin.status.rawValue)
                                    .font(.caption)
                                    .foregroundStyle(
                                        plugin.status == .running
                                        ? Color.green
                                        : Color.secondary
                                    )
                            }

                            Text("ID：\(plugin.id)")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            Text("版本：\(plugin.version)")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            if let error = plugin.errorMessage {
                                Text(error)
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }

                            HStack {

                                if plugin.status == .running {

                                    Button {
                                        pluginManager.unloadPlugin(
                                            id: plugin.id
                                        )
                                    } label: {
                                        Label("停止", systemImage: "stop.fill")
                                    }
                                    .buttonStyle(.bordered)

                                } else {

                                    Button {
                                        loadPlugin(plugin.id)
                                    } label: {
                                        Label(
                                            "加载插件",
                                            systemImage: "play.fill"
                                        )
                                    }
                                    .buttonStyle(.bordered)
                                }

                                Spacer()

                                Button(role: .destructive) {
                                    removePlugin(plugin.id)
                                } label: {
                                    Label("卸载", systemImage: "trash")
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding(.vertical, 7)
                    }
                }

                // MARK: 功能说明

                Section("功能说明") {
                    Text("目前支持读取插件目录、下载插件包、安装插件、加载和卸载。歌曲搜索、登录、歌词和在线播放仍需要继续完成接口接入和测试。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("在线音乐")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showingAddSource) {
                addSourceSheet
            }
            .alert(
                "插件操作",
                isPresented: $showingOperationAlert
            ) {
                Button("好", role: .cancel) {}
            } message: {
                Text(operationMessage)
            }
            .onAppear {
                pluginManager.refreshInstalledPlugins()
            }
        }
    }

    // MARK: - 插件卡片

    private func pluginRow(_ plugin: CodaPlugin) -> some View {

        let installed = pluginManager.plugin(id: plugin.id)

        return VStack(alignment: .leading, spacing: 9) {

            HStack {
                Text(plugin.name)
                    .font(.headline)

                Spacer()

                Text("v\(plugin.version)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(plugin.id)
                .font(.caption)
                .foregroundStyle(.secondary)

            if let author = plugin.author, !author.isEmpty {
                Text("作者：\(author)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let description = plugin.description,
               !description.isEmpty {
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(
                        horizontal: false,
                        vertical: true
                    )
            }

            if let hash = plugin.sha256, !hash.isEmpty {
                Text("SHA-256：\(hash)")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .textSelection(.enabled)
            }

            HStack {

                if let installed {

                    Label(
                        installed.status.rawValue,
                        systemImage: "checkmark.circle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(.green)

                    Spacer()

                    Button {
                        loadPlugin(plugin.id)
                    } label: {
                        Label("加载", systemImage: "play.fill")
                    }
                    .buttonStyle(.bordered)
                    .disabled(
                        installed.status == .running ||
                        pluginManager.isBusy
                    )

                } else {

                    Button {
                        installPlugin(plugin)
                    } label: {

                        if installingPluginID == plugin.id {
                            ProgressView()
                                .padding(.horizontal, 12)
                        } else {
                            Label(
                                "安装插件",
                                systemImage: "arrow.down.circle.fill"
                            )
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(
                        plugin.url == nil ||
                        plugin.url?.isEmpty == true ||
                        pluginManager.isBusy ||
                        installingPluginID != nil
                    )

                    Spacer()

                    if plugin.url == nil || plugin.url?.isEmpty == true {
                        Text("没有下载地址")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 9)
    }

    // MARK: - 下载并安装插件

    private func installPlugin(_ plugin: CodaPlugin) {

        guard let address = plugin.url,
              let downloadURL = URL(string: address),
              let scheme = downloadURL.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              downloadURL.host != nil else {

            showMessage("插件下载地址无效")
            return
        }

        installingPluginID = plugin.id

        Task {
            do {
                var request = URLRequest(url: downloadURL)
                request.timeoutInterval = 60

                let (downloadedURL, response) =
                    try await URLSession.shared.download(for: request)

                guard let http = response as? HTTPURLResponse,
                      (200...299).contains(http.statusCode) else {
                    throw DownloadError.invalidResponse
                }

                let temporaryURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent(
                        "\(UUID().uuidString).codaplugin"
                    )

                try FileManager.default.moveItem(
                    at: downloadedURL,
                    to: temporaryURL
                )

                defer {
                    try? FileManager.default.removeItem(
                        at: temporaryURL
                    )
                }

                try await pluginManager.installPlugin(
                    from: temporaryURL,
                    expectedSHA256: plugin.sha256
                )

                pluginManager.refreshInstalledPlugins()

                showMessage("插件 \(plugin.name) 安装成功。你可以尝试加载插件。")

            } catch {
                showMessage(
                    "安装失败：\(error.localizedDescription)"
                )
            }

            installingPluginID = nil
        }
    }

    // MARK: - 加载插件

    private func loadPlugin(_ id: String) {
        do {
            try pluginManager.loadPlugin(id: id)
            showMessage("插件加载操作完成。请继续检查插件运行状态。")
        } catch {
            showMessage("插件加载失败：\(error.localizedDescription)")
        }
    }

    // MARK: - 删除插件

    private func removePlugin(_ id: String) {
        do {
            try pluginManager.removePlugin(id: id)
            showMessage("插件已卸载")
        } catch {
            showMessage("卸载失败：\(error.localizedDescription)")
        }
    }

    // MARK: - 提示

    private func showMessage(_ message: String) {
        operationMessage = message
        showingOperationAlert = true
    }

    // MARK: - 添加音乐源页面

    private var addSourceSheet: some View {
        NavigationStack {
            Form {

                Section("音乐源信息") {
                    TextField("音乐源名称", text: $sourceName)

                    TextField("音乐源网址", text: $sourceURL)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                }

                if !errorMessage.isEmpty {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button("确认添加") {
                        addSource()
                    }
                    .disabled(
                        sourceName.trimmingCharacters(
                            in: .whitespacesAndNewlines
                        ).isEmpty ||
                        sourceURL.trimmingCharacters(
                            in: .whitespacesAndNewlines
                        ).isEmpty
                    )
                }
            }
            .navigationTitle("添加音乐源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("取消") {
                        showingAddSource = false
                    }
                }
            }
        }
    }

    // MARK: - 添加操作

    private func addSource() {
        do {
            try manager.addSource(
                name: sourceName,
                url: sourceURL
            )

            sourceName = ""
            sourceURL = ""
            errorMessage = ""
            showingAddSource = false

        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - 下载错误

    private enum DownloadError: LocalizedError {
        case invalidResponse

        var errorDescription: String? {
            "服务器没有返回有效的插件文件"
        }
    }
}

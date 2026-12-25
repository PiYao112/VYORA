import SwiftUI
import UniformTypeIdentifiers

/// VYORA 音乐源管理与插件运行入口
@MainActor
struct CodaPluginHostView: View {
    @StateObject private var manager = CodaPluginManager.shared
    @State private var showingImporter = false
    @State private var showingDeleteConfirmation = false
    @State private var pluginPendingDeletion: CodaPluginInfo?
    @State private var alertMessage: String?
    @State private var showingAlert = false
    @State private var isInstalling = false
    @State private var selectedPluginID: String?
    @State private var showPluginContainer = false
    @AppStorage("VYORA.lastUsedMusicSourceID") private var lastUsedMusicSourceID = ""

    var body: some View {
        NavigationStack {
            List {
                installSection
                installedPluginsSection
                informationSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("音乐源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        manager.refreshInstalledPlugins()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(manager.isBusy || isInstalling)
                    .accessibilityLabel("刷新音乐源")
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
                "确定卸载这个插件？",
                isPresented: $showingDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("卸载插件", role: .destructive) { deletePendingPlugin() }
                Button("取消", role: .cancel) { pluginPendingDeletion = nil }
            } message: {
                Text("卸载后需要重新导入插件包才能使用。")
            }
            .alert("音乐源管理", isPresented: $showingAlert) {
                Button("好", role: .cancel) { }
            } message: {
                Text(alertMessage ?? "操作完成")
            }
            .onAppear {
                manager.refreshInstalledPlugins()
                restoreLastUsedSource()
            }
        }
    }

    private var installSection: some View {
        Section {
            Button { showingImporter = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "plus.app.fill")
                        .font(.system(size: 25))
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("安装音乐插件").font(.headline).foregroundStyle(.primary)
                        Text("选择 .codaplugin 文件进行安装")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if isInstalling || manager.isBusy { ProgressView() }
                    else { Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) }
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isInstalling || manager.isBusy)
        } header: {
            Text("添加音乐源")
        } footer: {
            Text("从“文件”中选择已下载的 .codaplugin 插件包。安装后会显示在下方。")
        }
    }

    private var installedPluginsSection: some View {
        Section {
            if manager.plugins.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "puzzlepiece.extension")
                        .font(.system(size: 34)).foregroundStyle(.secondary)
                    Text("还没有安装音乐插件").font(.headline)
                    Text("点击上方安装音乐插件，导入 QQ 音乐等音源。")
                        .font(.caption).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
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
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "music.note.list")
                    .font(.system(size: 23)).foregroundStyle(.tint)
                    .frame(width: 38, height: 38)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 4) {
                    Text(plugin.name).font(.headline)
                    Text("版本 \(plugin.version) · \(plugin.id)")
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                    HStack(spacing: 5) {
                        Circle().fill(statusColor(plugin.status)).frame(width: 7, height: 7)
                        Text(plugin.status.rawValue).font(.caption).foregroundStyle(statusColor(plugin.status))
                    }
                }
                Spacer(minLength: 4)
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
                    Label("打开音乐源容器", systemImage: "rectangle.inset.filled.and.person.filled")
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
        .padding(.vertical, 8)
    }

    private var informationSection: some View {
        Section {
            Label("插件安装与管理", systemImage: "shippingbox")
            Label("运行后自动进入容器页面", systemImage: "rectangle.portrait.and.arrow.forward")
            Label("支持停止和卸载", systemImage: "playpause")
        } header: {
            Text("管理功能")
        } footer: {
            Text("容器页面负责承载插件功能。插件的搜索、登录、歌词和播放能力仍取决于插件接口与 VYORA 播放器的实际连接。")
        }
    }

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

    /// 再次打开“音乐源”时，自动恢复上次使用的平台。
    private func restoreLastUsedSource() {
        guard !lastUsedMusicSourceID.isEmpty else { return }
        guard let plugin = manager.plugin(id: lastUsedMusicSourceID) else {
            // 上次使用的音乐源已被卸载，回到音乐源列表。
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
        // 只在用户实际打开平台时更新记录。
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
                    alertMessage = "插件安装成功：\(url.deletingPathExtension().lastPathComponent)"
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
            if lastUsedMusicSourceID == plugin.id {
                lastUsedMusicSourceID = ""
            }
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

// MARK: - 插件运行容器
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
                    Section("音乐源功能") {
                        if manager.isPluginRunning(id: pluginID) {
                            Label("插件已加载，运行容器已连接", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        } else {
                            Label("插件当前已停止", systemImage: "pause.circle")
                                .foregroundStyle(.secondary)
                        }
                        let sources = manager.registeredSources(for: pluginID)
                        if sources.isEmpty {
                            Text("插件尚未向 VYORA 注册可显示的音乐源功能。")
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            ForEach(Array(sources.indices), id: \.self) { index in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(String(describing: sources[index])).font(.body)
                                }
                                .padding(.vertical, 3)
                            }
                        }
                    }
                    if let error = plugin.errorMessage, !error.isEmpty {
                        Section("错误信息") { Text(error).foregroundStyle(.red) }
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
                    Section {
                        Text("此页面是插件运行容器。它已经接通插件管理器；搜索、登录、歌曲列表、歌词和实际音频播放还需要对应 JavaScript API 与播放器接口完成对接。")
                            .font(.caption).foregroundStyle(.secondary)
                    } header: { Text("说明") }
                }
            } else {
                ContentUnavailableView("找不到音乐源", systemImage: "music.note", description: Text("请返回管理页面刷新列表。"))
            }
        }
        .navigationTitle("音乐源工作台")
        .navigationBarTitleDisplayMode(.inline)
    }
}

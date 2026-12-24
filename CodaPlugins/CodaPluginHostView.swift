import SwiftUI
import UniformTypeIdentifiers

/// VYORA 插件与音乐源管理页面
@MainActor
struct CodaPluginHostView: View {
    @StateObject private var manager = CodaPluginManager.shared

    @State private var showingImporter = false
    @State private var showingDeleteConfirmation = false
    @State private var pluginPendingDeletion: CodaPluginInfo?
    @State private var alertMessage: String?
    @State private var showingAlert = false
    @State private var isInstalling = false

    var body: some View {
        List {
            installSection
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
                .disabled(manager.isBusy || isInstalling)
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
            Text("卸载后需要重新导入插件包才能使用。")
        }
        .alert("插件管理", isPresented: $showingAlert) {
            Button("好", role: .cancel) { }
        } message: {
            Text(alertMessage ?? "操作完成")
        }
        .onAppear {
            manager.refreshInstalledPlugins()
        }
    }

    private var installSection: some View {
        Section {
            Button {
                showingImporter = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "plus.app.fill")
                        .font(.system(size: 25))
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("安装音乐插件")
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text("选择 .codaplugin 插件文件进行安装")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if isInstalling || manager.isBusy {
                        ProgressView()
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isInstalling || manager.isBusy)
        } header: {
            Text("添加音乐源")
        } footer: {
            Text("从“文件”中选择你下载的 .codaplugin 文件。安装完成后会显示在下方列表。")
        }
    }

    private var installedPluginsSection: some View {
        Section {
            if manager.plugins.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "puzzlepiece.extension")
                        .font(.system(size: 34))
                        .foregroundStyle(.secondary)
                    Text("还没有安装音乐插件")
                        .font(.headline)
                    Text("点击上方“安装音乐插件”，导入 QQ 音乐等音源插件。")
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

    private func pluginRow(_ plugin: CodaPluginInfo) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "music.note.list")
                    .font(.system(size: 23))
                    .foregroundStyle(.tint)
                    .frame(width: 36, height: 36)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 4) {
                    Text(plugin.name)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text("版本 \(plugin.version) · \(plugin.id)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(statusColor(plugin.status))
                            .frame(width: 7, height: 7)
                        Text(plugin.status.rawValue)
                            .font(.caption)
                            .foregroundStyle(statusColor(plugin.status))
                    }
                }
                Spacer(minLength: 4)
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
                        .padding(.leading, 8)
                }
            }

            if let error = plugin.errorMessage, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            if manager.isPluginRunning(id: plugin.id) {
                NavigationLink {
                    CodaPluginContainerView(pluginID: plugin.id, manager: manager)
                } label: {
                    Label("进入插件", systemImage: "arrow.up.right.square")
                        .font(.subheadline.weight(.medium))
                }
                .padding(.top, 2)
            } else {
                Button {
                    loadPlugin(plugin)
                } label: {
                    Label("运行插件", systemImage: "play.fill")
                        .font(.subheadline.weight(.medium))
                }
                .padding(.top, 2)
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
                                .foregroundStyle(.primary)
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

    private var informationSection: some View {
        Section {
            Label("插件安装", systemImage: "shippingbox")
            Label("运行与停止", systemImage: "playpause")
            Label("插件卸载", systemImage: "trash")
            Label("音乐源入口", systemImage: "music.note")
        } header: {
            Text("管理功能")
        } footer: {
            Text("插件能否正常搜索和播放歌曲，还取决于插件自身与 VYORA 播放器接口是否兼容。")
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            isInstalling = true
            Task {
                defer { isInstalling = false }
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

    private func loadPlugin(_ plugin: CodaPluginInfo) {
        do {
            try manager.loadPlugin(id: plugin.id)
            alertMessage = "\(plugin.name) 已启动。"
        } catch {
            alertMessage = "插件启动失败：\(error.localizedDescription)"
        }
        showingAlert = true
    }

    private func deletePendingPlugin() {
        guard let plugin = pluginPendingDeletion else { return }
        do {
            try manager.removePlugin(id: plugin.id)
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
        case .installed: return .secondary
        case .notInstalled: return .secondary
        }
    }
}


// MARK: - 插件运行详情页
// 当前运行时已支持插件加载与音乐源注册；插件内嵌交互界面/API桥接尚未完成。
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

                    if let error = plugin.errorMessage, !error.isEmpty {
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
                                    // 错误已写入插件状态，由上方错误区显示。
                                }
                            } label: {
                                Label("运行插件", systemImage: "play.circle.fill")
                            }
                        }
                    }

                    Section {
                        Label("插件运行详情页已连接管理器。", systemImage: "checkmark.circle")
                        Text("目前可查看插件状态和已注册音乐源。插件自身的搜索、登录及播放界面，需要后续完成 JavaScript 插件 API 与播放器的连接后才能显示。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } header: {
                        Text("运行能力说明")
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

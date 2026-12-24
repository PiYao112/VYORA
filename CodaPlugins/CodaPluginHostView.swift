import SwiftUI
// MARK: - VYORA 通用插件运行容器
@MainActor
struct CodaPluginHostView: View {
    @StateObject private var manager = CodaPluginManager.shared
    @State private var selectedPluginID = ""
    @State private var showContainer = false
    @State private var showError = false
    @State private var errorMessage = ""
    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("VYORA PLUGINS")
                            .font(.caption)
                            .fontWeight(.bold)
                            .foregroundColor(.secondary)
                        Text("插件中心")
                            .font(.largeTitle)
                            .fontWeight(.bold)
                        Text("运行并打开已安装的插件")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 8)
                }
                Section("已安装插件") {
                    if manager.plugins.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "puzzlepiece.extension")
                                .font(.system(size: 36))
                                .foregroundColor(.secondary)
                            Text("暂时没有已安装的插件")
                                .font(.headline)
                            Text("安装插件后，它们会显示在这里。")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                    } else {
                        ForEach(manager.plugins) { plugin in
                            pluginRow(plugin)
                        }
                    }
                }
                Section {
                    HStack {
                        Image(systemName: "shippingbox")
                            .foregroundColor(.secondary)
                        Text("通用插件运行容器")
                            .font(.subheadline)
                        Spacer()
                        Text("VYORA")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        manager.refreshInstalledPlugins()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .onAppear {
                manager.refreshInstalledPlugins()
            }
            .navigationDestination(isPresented: $showContainer) {
                if !selectedPluginID.isEmpty {
                    CodaPluginContainerView(
                        pluginID: selectedPluginID,
                        manager: manager
                    )
                }
            }
            .alert("插件启动失败", isPresented: $showError) {
                Button("知道了", role: .cancel) {}
            } message: {
                Text(errorMessage)
            }
        }
    }
    // MARK: - 插件列表行
    @ViewBuilder
    private func pluginRow(_ plugin: CodaPluginInfo) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 13)
                    .fill(Color.blue.opacity(0.12))
                    .frame(width: 48, height: 48)
                Image(systemName: plugin.id.lowercased().contains("qq")
                      ? "music.note"
                      : "puzzlepiece.extension")
                    .font(.system(size: 22))
                    .foregroundColor(.blue)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(plugin.name)
                    .font(.headline)
                Text("版本 \(plugin.version)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                HStack(spacing: 5) {
                    Circle()
                        .fill(statusColor(plugin.status))
                        .frame(width: 7, height: 7)
                    Text(plugin.status.rawValue)
                        .font(.caption)
                        .foregroundColor(statusColor(plugin.status))
                }
            }
            Spacer()
            Button {
                openPlugin(plugin)
            } label: {
                Text(manager.isPluginRunning(id: plugin.id) ? "进入" : "运行")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                    .padding(.horizontal, 17)
                    .padding(.vertical, 9)
                    .background(Color.blue)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 6)
    }
    // MARK: - 启动并进入插件
    private func openPlugin(_ plugin: CodaPluginInfo) {
        do {
            if !manager.isPluginRunning(id: plugin.id) {
                try manager.loadPlugin(id: plugin.id)
            }
            selectedPluginID = plugin.id
            showContainer = true
        } catch {
            errorMessage = error.localizedDescription
            showError = true
        }
    }
    private func statusColor(_ status: CodaPluginStatus) -> Color {
        switch status {
        case .running:
            return .green
        case .loading:
            return .orange
        case .failed:
            return .red
        case .installed:
            return .blue
        case .notInstalled:
            return .secondary
        }
    }
}
// MARK: - 插件通用运行页面
@MainActor
private struct CodaPluginContainerView: View {
    let pluginID: String
    @ObservedObject var manager: CodaPluginManager
    @State private var searchText = ""
    private var plugin: CodaPluginInfo? {
        manager.plugin(id: pluginID)
    }
    private var isQQMusic: Bool {
        pluginID.lowercased().contains("qq") ||
        plugin?.name.localizedCaseInsensitiveContains("QQ") == true
    }
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // 插件顶部信息
                VStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 24)
                            .fill(Color.blue.opacity(0.12))
                            .frame(width: 82, height: 82)
                        Image(systemName: isQQMusic
                              ? "music.note"
                              : "puzzlepiece.extension")
                            .font(.system(size: 38))
                            .foregroundColor(.blue)
                    }
                    Text(plugin?.name ?? "插件")
                        .font(.title2)
                        .fontWeight(.bold)
                    HStack(spacing: 6) {
                        Circle()
                            .fill(manager.isPluginRunning(id: pluginID)
                                  ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(manager.isPluginRunning(id: pluginID)
                             ? "插件运行中" : "插件未运行")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Text("版本 \(plugin?.version ?? "--")")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 24)
                if isQQMusic {
                    qqMusicInterface
                } else {
                    generalPluginInterface
                }
                // 已注册音乐源
                VStack(alignment: .leading, spacing: 12) {
                    Label("插件注册信息", systemImage: "list.bullet.rectangle")
                        .font(.headline)
                    let sources = manager.registeredSources(for: pluginID)
                    if sources.isEmpty {
                        emptyState(
                            icon: "music.note.list",
                            title: "暂无注册音乐源",
                            detail: "插件加载并注册音乐源后，会显示在这里。"
                        )
                    } else {
                        ForEach(sources) { source in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(source.name)
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                if !source.description.isEmpty {
                                    Text(source.description)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Text(source.id)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(Color.secondary.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Color.secondary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 18))
                // 停止插件
                Button(role: .destructive) {
                    manager.unloadPlugin(id: pluginID)
                } label: {
                    Label("停止插件", systemImage: "stop.circle")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.red.opacity(0.10))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .padding(.top, 8)
                .disabled(!manager.isPluginRunning(id: pluginID))
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("插件运行")
        .navigationBarTitleDisplayMode(.inline)
    }
    // MARK: - QQ 音乐界面
    private var qqMusicInterface: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("QQ 音乐", systemImage: "music.note")
                .font(.headline)
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                TextField("搜索歌曲、歌手或专辑", text: $searchText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(true)
            }
            .padding(14)
            .background(Color.secondary.opacity(0.10))
            .clipShape(RoundedRectangle(cornerRadius: 13))
            Button {} label: {
                Label("搜索音乐", systemImage: "magnifyingglass")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(13)
                    .background(Color.blue.opacity(0.15))
                    .foregroundColor(.blue)
                    .clipShape(RoundedRectangle(cornerRadius: 13))
            }
            .disabled(true)
            Divider()
            Label("歌曲列表", systemImage: "music.note.list")
                .font(.headline)
            emptyState(
                icon: "music.note",
                title: "等待音乐搜索接口接入",
                detail: "接入 QQ 音乐插件搜索能力后，歌曲结果将在这里显示。"
            )
            Divider()
            Label("正在播放", systemImage: "play.circle")
                .font(.headline)
            emptyState(
                icon: "waveform",
                title: "暂无播放内容",
                detail: "后续将连接 VYORA 主播放器。"
            )
            Divider()
            Label("歌词", systemImage: "text.aligncenter")
                .font(.headline)
            emptyState(
                icon: "text.quote",
                title: "暂无歌词",
                detail: "接入歌词接口后将在这里显示。"
            )
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }
    // MARK: - 其他插件通用界面
    private var generalPluginInterface: some View {
        VStack(spacing: 14) {
            Label("插件运行空间", systemImage: "square.stack.3d.up")
                .font(.headline)
            emptyState(
                icon: "puzzlepiece.extension",
                title: "插件已进入运行容器",
                detail: "这里是通用插件页面。后续可以根据插件能力加载对应的操作界面。"
            )
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }
    // MARK: - 空状态组件
    private func emptyState(
        icon: String,
        title: String,
        detail: String
    ) -> some View {
        VStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 30))
                .foregroundColor(.secondary)
            Text(title)
                .font(.subheadline)
                .fontWeight(.semibold)
            Text(detail)
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
    }
}

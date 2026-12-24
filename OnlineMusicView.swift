import SwiftUI

struct OnlineMusicView: View {

    @EnvironmentObject private var manager: MusicSourceManager

    @State private var showingAddSource = false
    @State private var sourceName = ""
    @State private var sourceURL = ""
    @State private var errorMessage = ""
    @State private var searchText = ""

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

                        Text("管理音乐源，浏览在线音乐插件")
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

                        Text(manager.catalogStatus.isEmpty
                             ? "请先读取上方音乐源的插件目录"
                             : manager.catalogStatus)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)

                    if !manager.catalogPlugins.isEmpty {

                        TextField("搜索插件名称", text: $searchText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        ForEach(filteredPlugins) { plugin in
                            VStack(alignment: .leading, spacing: 7) {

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

                                if let author = plugin.author,
                                   !author.isEmpty {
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

                                if let hash = plugin.sha256,
                                   !hash.isEmpty {
                                    Text("SHA-256：\(hash)")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.tertiary)
                                        .textSelection(.enabled)
                                }
                            }
                            .padding(.vertical, 8)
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

                // MARK: 说明

                Section("功能说明") {
                    Text("当前版本可以读取 Coda 插件目录并浏览插件信息。插件安装、插件运行、歌曲搜索和在线播放还需要继续开发。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("在线音乐")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showingAddSource) {
                addSourceSheet
            }
        }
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
}

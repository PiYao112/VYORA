
import SwiftUI

struct OnlineMusicView: View {

    @EnvironmentObject private var manager: MusicSourceManager

    @State private var showingAddSource = false
    @State private var sourceName = ""
    @State private var sourceURL = ""
    @State private var errorMessage = ""

    var body: some View {
        NavigationStack {
            List {

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("VYORA 在线音乐", systemImage: "music.note.list")
                            .font(.title2.bold())

                        Text("管理你的在线音乐插件源")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                }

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
                                            source.isEnabled ? Color.green : Color.secondary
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
                                        await manager.testSource(id: source.id)
                                    }
                                } label: {
                                    Label("测试连接", systemImage: "network")
                                }
                                .buttonStyle(.bordered)

                                Spacer()

                                Button(role: .destructive) {
                                    manager.deleteSource(id: source.id)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding(.vertical, 8)
                    }
                }

                Section {
                    Button {
                        showingAddSource = true
                    } label: {
                        Label("添加音乐源", systemImage: "plus.circle.fill")
                    }
                }

                Section("说明") {
                    Text("音乐源用于管理在线音乐插件目录。添加目录后，还需要支持相应插件格式的解析器，才能实现歌曲搜索和播放。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("在线音乐")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showingAddSource) {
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
                                sourceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                sourceURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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
        }
    }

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

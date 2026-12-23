
import SwiftUI

struct OnlineMusicView: View {

    @StateObject private var manager = MusicSourceManager()

    @State private var showingAddSource = false
    @State private var sourceName = ""
    @State private var sourceURL = ""
    @State private var errorMessage = ""
    @State private var showingError = false
    @State private var testingID: UUID?

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 18) {

                        header

                        Button {
                            showingAddSource = true
                        } label: {
                            Label("添加音乐源", systemImage: "link.badge.plus")
                                .font(.headline)
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(Color.white)
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                        }

                        platformSection

                        if manager.sources.isEmpty {
                            emptyView
                        } else {
                            VStack(spacing: 12) {
                                ForEach(manager.sources) { source in
                                    sourceCard(source)
                                }
                            }
                        }

                        Text("VYORA · MUSIC SOURCES")
                            .font(.caption2)
                            .foregroundStyle(.gray)
                            .padding(.top, 20)
                    }
                    .padding()
                }
            }
            .navigationBarHidden(true)
            .sheet(isPresented: $showingAddSource) {
                addSourceSheet
            }
            .alert("添加失败", isPresented: $showingError) {
                Button("确定", role: .cancel) {}
            } message: {
                Text(errorMessage)
            }
        }
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "link")
                    .font(.title)
                Text("音乐源锁链")
                    .font(.largeTitle.bold())
            }
            .foregroundStyle(.white)

            Text("管理你的音乐平台和自定义接口")
                .font(.subheadline)
                .foregroundStyle(.gray)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 20)
    }

    private var platformSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("计划接入的平台")
                .font(.headline)
                .foregroundStyle(.white)

            platformRow("QQ 音乐", icon: "music.note")
            platformRow("酷狗音乐", icon: "headphones")
            platformRow("酷我音乐", icon: "waveform")
            platformRow("Spotify", icon: "globe")
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private func platformRow(_ name: String, icon: String) -> some View {
        HStack {
            Image(systemName: icon)
                .frame(width: 28)
            Text(name)
            Spacer()
            Text("待接入")
                .font(.caption)
                .foregroundStyle(.orange)
        }
        .foregroundStyle(.white)
        .padding(.vertical, 4)
    }

    private var emptyView: some View {
        VStack(spacing: 10) {
            Image(systemName: "link")
                .font(.system(size: 36))
                .foregroundStyle(.gray)

            Text("还没有添加音乐源")
                .foregroundStyle(.white)

            Text("点击上方按钮添加自定义接口")
                .font(.caption)
                .foregroundStyle(.gray)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 35)
    }

    private func sourceCard(_ source: MusicSource) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text(source.name)
                        .font(.headline)
                        .foregroundStyle(.white)

                    Text(source.url)
                        .font(.caption)
                        .foregroundStyle(.gray)
                        .lineLimit(2)
                }

                Spacer()

                Toggle(
                    "启用",
                    isOn: Binding(
                        get: { source.isEnabled },
                        set: { _ in manager.toggleSource(id: source.id) }
                    )
                )
                .labelsHidden()
                .tint(.green)
            }

            HStack {
                Text(source.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    testingID = source.id
                    Task {
                        await manager.testSource(id: source.id)
                        if testingID == source.id {
                            testingID = nil
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        if testingID == source.id {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "antenna.radiowaves.left.and.right")
                        }
                        Text("测试")
                    }
                    .font(.caption)
                }
                .disabled(testingID != nil)

                Button(role: .destructive) {
                    manager.deleteSource(id: source.id)
                } label: {
                    Label("删除", systemImage: "trash")
                        .font(.caption)
                }
            }
            .foregroundStyle(.white)
        }
        .padding()
        .background(Color.white.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var addSourceSheet: some View {
        NavigationStack {
            Form {
                Section("音乐源信息") {
                    TextField("音乐源名称", text: $sourceName)
                        .textInputAutocapitalization(.never)

                    TextField("接口网址（https://...）", text: $sourceURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section {
                    Text("请使用你有权访问的合法音乐接口。添加网址不代表平台已经授权搜索或播放。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("添加音乐源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        showingAddSource = false
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        saveSource()
                    }
                    .disabled(
                        sourceName.trimmingCharacters(in: .whitespaces).isEmpty ||
                        sourceURL.trimmingCharacters(in: .whitespaces).isEmpty
                    )
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func saveSource() {
        do {
            try manager.addSource(
                name: sourceName,
                url: sourceURL
            )

            sourceName = ""
            sourceURL = ""
            showingAddSource = false

        } catch {
            errorMessage = error.localizedDescription
            showingError = true
        }
    }
}

import SwiftUI
import UniformTypeIdentifiers
struct MusicLibraryView: View {
    @EnvironmentObject private var audio: AudioEngineManager
    @State private var tracks: [URL] = []
    @State private var showingImporter = false
    @State private var showingRename = false
    @State private var selectedTrack: URL?
    @State private var newName = ""
    @State private var searchText = ""
    @State private var errorMessage = ""
    private var musicFolder: URL {
        FileManager.default.urls(
            for: .documentDirectory,
            in: .userDomainMask
        )[0].appendingPathComponent("ImportedMusic", isDirectory: true)
    }
    private var filteredTracks: [URL] {
        searchText.isEmpty
        ? tracks
        : tracks.filter {
            $0.deletingPathExtension().lastPathComponent
                .localizedCaseInsensitiveContains(searchText)
        }
    }
    var body: some View {
        List {
            Section {
                HStack {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 34))
                        .foregroundColor(.purple)
                    VStack(alignment: .leading) {
                        Text("我的音乐")
                            .font(.title2.bold())
                        Text("\(tracks.count) 首歌曲")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Button {
                        showingImporter = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 30))
                            .foregroundColor(.purple)
                    }
                }
                .padding(.vertical, 8)
            }
            Section("音乐文件") {
                if filteredTracks.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "music.note")
                            .font(.system(size: 42))
                            .foregroundColor(.secondary)
                        Text("暂无音乐")
                            .font(.headline)
                        Text("点击加号导入音乐")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 35)
                    .listRowSeparator(.hidden)
                } else {
                    ForEach(filteredTracks, id: \.absoluteString) { url in
                        HStack {
                            Image(systemName: "waveform")
                                .font(.title2)
                                .foregroundColor(.purple)
                            VStack(alignment: .leading) {
                                Text(url.deletingPathExtension().lastPathComponent)
                                    .lineLimit(1)
                                Text(url.pathExtension.uppercased())
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Menu {
                                Button {
                                    selectedTrack = url
                                    newName = url.deletingPathExtension().lastPathComponent
                                    showingRename = true
                                } label: {
                                    Label("重命名", systemImage: "pencil")
                                }
                                Button(role: .destructive) {
                                    deleteTrack(url)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .padding(8)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("文件管理")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "搜索歌曲")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingImporter = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.audio, .mp3],
            allowsMultipleSelection: true
        ) { result in
            Task {
                await importFiles(result)
            }
        }
        .alert("重命名歌曲", isPresented: $showingRename) {
            TextField("歌曲名称", text: $newName)
            Button("取消", role: .cancel) {}
            Button("保存") {
                renameTrack()
            }
        }
        .alert("提示", isPresented: Binding(
            get: { !errorMessage.isEmpty },
            set: { if !$0 { errorMessage = "" } }
        )) {
            Button("确定") {
                errorMessage = ""
            }
        } message: {
            Text(errorMessage)
        }
        .onAppear {
            refreshTracks()
        }
    }
    private func refreshTracks() {
        do {
            try FileManager.default.createDirectory(
                at: musicFolder,
                withIntermediateDirectories: true
            )
            tracks = try FileManager.default.contentsOfDirectory(
                at: musicFolder,
                includingPropertiesForKeys: nil
            )
            .filter { !$0.hasDirectoryPath }
            .sorted {
                $0.lastPathComponent.localizedStandardCompare(
                    $1.lastPathComponent
                ) == .orderedAscending
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
    @MainActor
    private func importFiles(_ result: Result<[URL], Error>) async {
        switch result {
        case .success(let urls):
            var failures: [String] = []
            for url in urls {
                do {
                    try await audio.importAudio(url)
                } catch {
                    failures.append(
                        "\(url.lastPathComponent)：\(error.localizedDescription)"
                    )
                }
            }
            refreshTracks()
            if !failures.isEmpty {
                errorMessage = failures.joined(separator: "\n")
            }
        case .failure(let error):
            errorMessage = "导入失败：\(error.localizedDescription)"
        }
    }
    private func deleteTrack(_ url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
            refreshTracks()
        } catch {
            errorMessage = "删除失败：\(error.localizedDescription)"
        }
    }
    private func renameTrack() {
        guard let selectedTrack else { return }
        let name = newName.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !name.isEmpty else {
            errorMessage = "名称不能为空"
            return
        }
        let destination = musicFolder
            .appendingPathComponent(name)
            .appendingPathExtension(selectedTrack.pathExtension)
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            errorMessage = "文件名称已经存在"
            return
        }
        do {
            try FileManager.default.moveItem(
                at: selectedTrack,
                to: destination
            )
            refreshTracks()
        } catch {
            errorMessage = "重命名失败：\(error.localizedDescription)"
        }
    }
}

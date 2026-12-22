import SwiftUI
import UniformTypeIdentifiers
import UIKit
import PhotosUI

enum VisualizerStyle: String, CaseIterable, Identifiable {
    case spectrum = "音频频谱"
    case circle = "圆形频谱"
    case waveform = "音频波形"
    case particles = "粒子律动"
    var id: String { rawValue }
}

struct ContentView: View {
    @EnvironmentObject private var audio: AudioEngineManager
    @AppStorage("VYORA.backgroundPath") private var backgroundPath = ""
    @AppStorage("VYORA.backgroundOpacity") private var backgroundOpacity = 0.42
    @AppStorage("VYORA.backgroundBlur") private var backgroundBlur = 8.0
    @AppStorage("VYORA.theme") private var themeName = "紫夜"

    @State private var backgroundImage: UIImage?
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showingImporter = false
    @State private var showingEQ = false
    @State private var showingAbout = false
    @State private var showingVisualizer = false
    @State private var showingBackgroundSettings = false
    @State private var showingMessage = false
    @State private var statusMessage = ""
    @State private var isImporting = false
    @State private var eqGains: [Double] = [0, 0, 0, 0, 0]

    private let frequencies = ["60 Hz", "250 Hz", "1 kHz", "4 kHz", "12 kHz"]

    private var themeColors: [Color] {
        switch themeName {
        case "海蓝": return [Color(red: 0.025, green: 0.10, blue: 0.20), Color(red: 0.025, green: 0.22, blue: 0.30), .black]
        case "玫瑰": return [Color(red: 0.20, green: 0.055, blue: 0.16), Color(red: 0.20, green: 0.035, blue: 0.12), .black]
        case "纯黑": return [.black, Color(white: 0.045), .black]
        default: return [Color(red: 0.10, green: 0.055, blue: 0.23), Color(red: 0.035, green: 0.055, blue: 0.16), .black]
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                backgroundView
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 22) {
                        header
                        visualizerCard
                        nowPlayingCard
                        playbackControls
                        volumeCard
                        quickActions
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                    .padding(.bottom, 32)
                }
            }
            .navigationBarHidden(true)
            .sheet(isPresented: $showingImporter) {
                AudioDocumentPicker(
                    onPick: { urls in
                        showingImporter = false
                        handleImport(urls)
                    },
                    onCancel: { showingImporter = false }
                )
                .ignoresSafeArea()
            }
            .sheet(isPresented: $showingEQ) { equalizerView }
            .sheet(isPresented: $showingAbout) { aboutView }
            .sheet(isPresented: $showingBackgroundSettings) { backgroundSettingsView }
            .fullScreenCover(isPresented: $showingVisualizer) {
                VisualizerFullScreenView().environmentObject(audio)
            }
            .alert("VYORA", isPresented: $showingMessage) {
                Button("好的", role: .cancel) { }
            } message: {
                Text(statusMessage)
            }
            .overlay {
                if isImporting {
                    ZStack {
                        Color.black.opacity(0.68).ignoresSafeArea()
                        VStack(spacing: 14) {
                            ProgressView().tint(.white).scaleEffect(1.3)
                            Text("正在导入音乐…").font(.headline)
                            Text("请保持 VYORA 在前台").font(.caption).foregroundStyle(.white.opacity(0.65))
                        }
                        .foregroundStyle(.white)
                        .padding(30)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
                    }
                }
            }
            .onAppear(perform: loadBackgroundImage)
            .onChange(of: backgroundPath) { _ in loadBackgroundImage() }
        }
        .preferredColorScheme(.dark)
    }

    private var backgroundView: some View {
        ZStack {
            LinearGradient(colors: themeColors, startPoint: .topLeading, endPoint: .bottomTrailing)
            if let image = backgroundImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: backgroundBlur)
                    .opacity(backgroundOpacity)
                    .overlay(Color.black.opacity(0.25))
                    .clipped()
            }
            LinearGradient(colors: [.black.opacity(0.08), .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }

    private func loadBackgroundImage() {
        guard !backgroundPath.isEmpty else { backgroundImage = nil; return }
        backgroundImage = UIImage(contentsOfFile: backgroundPath)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.path")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Color(red: 0.76, green: 0.62, blue: 1))
                    Text("VYORA")
                        .font(.system(size: 29, weight: .black, design: .rounded))
                        .tracking(2.5)
                        .foregroundStyle(.white)
                }
                Text("YOUR MUSIC. YOUR WORLD.")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(2.7)
                    .foregroundStyle(.white.opacity(0.58))
            }
            Spacer()
            Button { showingBackgroundSettings = true } label: {
                Image(systemName: "paintbrush.pointed.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.14), lineWidth: 1))
            }
            Button { showingAbout = true } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.14), lineWidth: 1))
            }
        }
    }

    private var visualizerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("LIVE VISUALIZER", systemImage: "waveform")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.8)
                    .foregroundStyle(.white.opacity(0.7))
                Spacer()
                Text("LIVE")
                    .font(.system(size: 9, weight: .black))
                    .tracking(1.2)
                    .foregroundStyle(Color(red: 0.55, green: 1, blue: 0.82))
            }
            HStack(alignment: .center, spacing: 4) {
                ForEach(Array(audio.levels.enumerated()), id: \.offset) { item in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(LinearGradient(colors: [.cyan, Color(red: 0.68, green: 0.42, blue: 1), .pink], startPoint: .bottom, endPoint: .top))
                        .frame(height: max(5, min(112, 112 * CGFloat(item.element))))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 118)
            .animation(.easeOut(duration: 0.12), value: audio.levels)
            HStack {
                Text("TAP TO EXPLORE")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1.5)
                    .foregroundStyle(.white.opacity(0.42))
                Spacer()
                Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.65))
            }
        }
        .padding(18)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.13), lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 24))
        .onTapGesture { showingVisualizer = true }
    }

    private var nowPlayingCard: some View {
        VStack(spacing: 17) {
            ZStack {
                RoundedRectangle(cornerRadius: 24)
                    .fill(LinearGradient(colors: [Color(red: 0.40, green: 0.24, blue: 0.70), Color(red: 0.10, green: 0.12, blue: 0.28)], startPoint: .topLeading, endPoint: .bottomTrailing))
                Circle().stroke(.white.opacity(0.12), lineWidth: 1).padding(22)
                Circle().stroke(.white.opacity(0.10), lineWidth: 1).padding(42)
                Image(systemName: "waveform").font(.system(size: 62, weight: .light)).foregroundStyle(.white.opacity(0.88))
                Image(systemName: "music.note").font(.system(size: 23, weight: .bold)).foregroundStyle(.white.opacity(0.75)).offset(y: 75)
            }
            .frame(height: 190)
            .clipShape(RoundedRectangle(cornerRadius: 24))

            VStack(spacing: 5) {
                Text("NOW PLAYING")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(2.5)
                    .foregroundStyle(Color(red: 0.75, green: 0.63, blue: 1))
                Text(audio.title)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: 7) {
                Slider(value: Binding(get: { audio.currentTime }, set: { audio.seek(to: $0) }), in: 0...max(audio.duration, 0.01))
                    .tint(Color(red: 0.72, green: 0.56, blue: 1))
                    .disabled(audio.duration <= 0)
                HStack {
                    Text(audio.formatted(audio.currentTime))
                    Spacer()
                    Text(audio.formatted(audio.duration))
                }
                .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(.white.opacity(0.55))
            }
        }
        .padding(18)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28))
        .overlay(RoundedRectangle(cornerRadius: 28).stroke(.white.opacity(0.13), lineWidth: 1))
    }

    private var playbackControls: some View {
        HStack(spacing: 32) {
            Button { audio.playPrevious() } label: {
                Image(systemName: "backward.end.fill").font(.system(size: 22)).foregroundStyle(.white.opacity(0.85))
            }
            Button { audio.stop() } label: {
                Image(systemName: "stop.fill").font(.system(size: 17)).foregroundStyle(.white.opacity(0.65))
            }
            Button {
                if audio.isPlaying { audio.pause() } else { audio.play() }
            } label: {
                Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 27, weight: .bold))
                    .foregroundStyle(.white)
                    .offset(x: audio.isPlaying ? 0 : 2)
                    .frame(width: 70, height: 70)
                    .background(LinearGradient(colors: [Color(red: 0.42, green: 0.30, blue: 0.95), Color(red: 0.72, green: 0.40, blue: 0.92)], startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                    .shadow(color: .purple.opacity(0.45), radius: 18, y: 7)
            }
            Button { audio.playNext() } label: {
                Image(systemName: "forward.end.fill").font(.system(size: 22)).foregroundStyle(.white.opacity(0.85))
            }
        }
        .padding(.vertical, 2)
    }

    private var volumeCard: some View {
        VStack(spacing: 8) {
            HStack {
                Label("音量", systemImage: "speaker.wave.2.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                Spacer()
                Text("\(Int(audio.volume * 100))%")
                    .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.65))
            }
            Slider(value: Binding(get: { Double(audio.volume) }, set: { audio.setVolume(Float($0)) }), in: 0...1)
                .tint(.white.opacity(0.85))
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(.white.opacity(0.10), lineWidth: 1))
    }

    private var quickActions: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("YOUR MUSIC SPACE")
                    .font(.system(size: 10, weight: .black))
                    .tracking(2)
                    .foregroundStyle(.white.opacity(0.58))
                Spacer()
                Text("\(audio.importedTracks.count) 首歌曲")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 11) {
                actionTile("导入音乐", subtitle: "批量添加歌曲", icon: "plus", tint: .cyan) { showingImporter = true }
                NavigationLink { MusicLibraryView().environmentObject(audio) } label: {
                    actionTileLabel("音乐库", subtitle: "浏览全部歌曲", icon: "music.note.list", tint: .purple)
                }
                actionTile("均衡器", subtitle: "五段声音调节", icon: "slider.horizontal.3", tint: .pink) { showingEQ = true }
                actionTile("背景设置", subtitle: "换成你的照片", icon: "photo.fill", tint: .orange) { showingBackgroundSettings = true }
                actionTile("可视化", subtitle: "四种动态效果", icon: "sparkles", tint: .mint) { showingVisualizer = true }
                actionTile("关于 VYORA", subtitle: "版本与开发者", icon: "info.circle", tint: .blue) { showingAbout = true }
            }
        }
    }

    private func actionTileLabel(_ title: String, subtitle: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 11) {
            Image(systemName: icon).font(.system(size: 19, weight: .semibold)).foregroundStyle(tint)
                .frame(width: 40, height: 40).background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                Text(subtitle).font(.system(size: 10)).foregroundStyle(.white.opacity(0.52))
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.10), lineWidth: 1))
    }

    private func actionTile(_ title: String, subtitle: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) { actionTileLabel(title, subtitle: subtitle, icon: icon, tint: tint) }
            .buttonStyle(.plain)
            .disabled(isImporting)
    }

    private func handleImport(_ urls: [URL]) {
        guard !urls.isEmpty, !isImporting else { return }
        isImporting = true
        Task { @MainActor in
            var successCount = 0
            var failedFiles: [String] = []
            for url in urls {
                do {
                    try await audio.importAudio(url)
                    successCount += 1
                } catch {
                    failedFiles.append("\(url.lastPathComponent)：\(error.localizedDescription)")
                }
            }
            audio.refreshLibrary()
            isImporting = false
            statusMessage = failedFiles.isEmpty
                ? "成功导入 \(successCount) 首音乐，已保存到 VYORA 音乐库。"
                : "导入完成\n成功：\(successCount) 首\n失败：\(failedFiles.count) 首\n\n\(failedFiles.joined(separator: "\n"))"
            showingMessage = true
        }
    }

    private var equalizerView: some View {
        NavigationStack {
            VStack(spacing: 25) {
                Toggle("启用均衡器", isOn: Binding(get: { audio.eqEnabled }, set: { audio.setEQEnabled($0) }))
                    .tint(.purple)
                ForEach(0..<5, id: \.self) { index in
                    VStack(spacing: 8) {
                        HStack {
                            Text(frequencies[index])
                            Spacer()
                            Text("\(Int(eqGains[index])) dB")
                        }
                        .foregroundStyle(.white)
                        Slider(value: $eqGains[index], in: -12...12, step: 1)
                            .tint(.purple)
                            .onChange(of: eqGains[index]) { value in audio.setEQGain(Float(value), band: index) }
                    }
                }
                Spacer()
            }
            .padding(22)
            .background(Color(red: 0.055, green: 0.045, blue: 0.10).ignoresSafeArea())
            .navigationTitle("五段均衡器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { showingEQ = false } }
            }
        }
    }

    private var backgroundSettingsView: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("背景主题").font(.headline)
                        HStack(spacing: 10) {
                            themeButton("紫夜", colors: [.purple, .indigo, .black])
                            themeButton("海蓝", colors: [.blue, .teal, .black])
                            themeButton("玫瑰", colors: [.pink, .purple, .black])
                            themeButton("纯黑", colors: [.black, .gray, .black])
                        }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("自定义背景图片").font(.headline)
                        PhotosPicker(selection: $selectedPhoto, matching: .images) {
                            Label("从照片图库选择图片", systemImage: "photo.on.rectangle.angled")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(16)
                                .background(Color.purple.opacity(0.35), in: RoundedRectangle(cornerRadius: 16))
                        }
                        .onChange(of: selectedPhoto) { newItem in
                            guard let newItem else { return }
                            Task { await saveSelectedPhoto(newItem) }
                        }
                        if !backgroundPath.isEmpty {
                            Button(role: .destructive) {
                                try? FileManager.default.removeItem(atPath: backgroundPath)
                                backgroundPath = ""
                                backgroundImage = nil
                            } label: {
                                Label("移除自定义图片", systemImage: "trash")
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("图片显示强度")
                            Spacer()
                            Text("\(Int(backgroundOpacity * 100))%").foregroundStyle(.secondary)
                        }
                        Slider(value: $backgroundOpacity, in: 0.05...0.85).tint(.purple)
                        HStack {
                            Text("背景模糊")
                            Spacer()
                            Text("\(Int(backgroundBlur))").foregroundStyle(.secondary)
                        }
                        Slider(value: $backgroundBlur, in: 0...24).tint(.purple)
                    }
                    Text("背景设置会自动保存，下次打开 VYORA 仍然生效。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(22)
            }
            .background(Color(red: 0.055, green: 0.045, blue: 0.10).ignoresSafeArea())
            .navigationTitle("个性化背景")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { showingBackgroundSettings = false } }
            }
        }
    }

    private func themeButton(_ name: String, colors: [Color]) -> some View {
        Button { themeName = name } label: {
            VStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 12)
                    .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(height: 58)
                    .overlay {
                        if themeName == name {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.white).font(.title3)
                        }
                    }
                Text(name).font(.caption).foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    @MainActor
    private func saveSelectedPhoto(_ item: PhotosPickerItem) async {
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data),
                  let jpeg = image.jpegData(compressionQuality: 0.88) else {
                statusMessage = "无法读取这张图片，请换一张照片。"
                showingMessage = true
                return
            }
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
            let destination = support.appendingPathComponent("VYORA-Background.jpg")
            try jpeg.write(to: destination, options: .atomic)
            backgroundPath = destination.path
            backgroundImage = UIImage(data: jpeg)
        } catch {
            statusMessage = "背景图片保存失败：\(error.localizedDescription)"
            showingMessage = true
        }
    }

    private var aboutView: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 76))
                    .foregroundStyle(LinearGradient(colors: [.cyan, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing))
                Text("VYORA")
                    .font(.system(size: 29, weight: .black, design: .rounded))
                    .tracking(3)
                Text("MUSIC PLAYER")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(3)
                    .foregroundStyle(.secondary)
                Text("版本 1.0").foregroundStyle(.secondary)
                Divider().padding(.vertical, 8)
                Text("开发者").foregroundStyle(.secondary)
                Text("PiYao112").font(.title3.bold())
                Text("YOUR MUSIC. YOUR WORLD.").font(.caption).tracking(1.4).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.top, 42)
            .frame(maxWidth: .infinity)
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("关于 VYORA")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("关闭") { showingAbout = false } }
            }
        }
    }
}

// MARK: 音乐库

struct MusicLibraryView: View {
    @EnvironmentObject private var audio: AudioEngineManager
    @State private var searchText = ""
    @State private var trackToDelete: MusicTrack?
    @State private var showingDeleteConfirmation = false

    private var filteredTracks: [MusicTrack] {
        guard !searchText.isEmpty else { return audio.importedTracks }
        return audio.importedTracks.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.10, green: 0.055, blue: 0.23), .black], startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            VStack(spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("YOUR COLLECTION").font(.system(size: 9, weight: .bold)).tracking(2).foregroundStyle(.white.opacity(0.5))
                        Text("\(audio.importedTracks.count) 首歌曲").font(.title2.bold()).foregroundStyle(.white)
                    }
                    Spacer()
                    Button { audio.refreshLibrary() } label: {
                        Image(systemName: "arrow.clockwise").foregroundStyle(.white).padding(11).background(.white.opacity(0.10), in: Circle())
                    }
                }
                .padding(.horizontal)

                if audio.importedTracks.isEmpty {
                    Spacer()
                    Image(systemName: "music.note.list").font(.system(size: 54)).foregroundStyle(.white.opacity(0.35))
                    Text("音乐库还是空的").font(.headline).foregroundStyle(.white)
                    Text("返回首页，点击「导入音乐」添加歌曲。").font(.caption).foregroundStyle(.white.opacity(0.55))
                    Spacer()
                } else {
                    List {
                        ForEach(filteredTracks) { track in
                            Button { audio.playTrack(track) } label: {
                                HStack(spacing: 13) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 12)
                                            .fill(LinearGradient(colors: [.purple.opacity(0.8), .blue.opacity(0.45)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                            .frame(width: 46, height: 46)
                                        Image(systemName: audio.currentURL == track.fileURL && audio.isPlaying ? "waveform" : "music.note")
                                            .font(.system(size: 18, weight: .semibold))
                                            .foregroundStyle(.white)
                                    }
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(track.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                                        Text(audio.formatted(track.duration)).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                                    }
                                    Spacer()
                                    if audio.currentURL == track.fileURL {
                                        Image(systemName: audio.isPlaying ? "speaker.wave.2.fill" : "pause.circle").foregroundStyle(.purple)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                            .listRowBackground(Color.white.opacity(0.055))
                            .swipeActions {
                                Button(role: .destructive) {
                                    trackToDelete = track
                                    showingDeleteConfirmation = true
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .searchable(text: $searchText, prompt: "搜索歌曲")
                    .listStyle(.plain)
                }
            }
            .padding(.top, 12)
        }
        .navigationTitle("VYORA 音乐库")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("确定删除这首歌曲？", isPresented: $showingDeleteConfirmation, titleVisibility: .visible) {
            Button("删除歌曲", role: .destructive) {
                if let trackToDelete { audio.deleteTrack(trackToDelete) }
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("删除后会从 VYORA 的本地音乐库移除该文件。")
        }
    }
}

// MARK: 全屏可视化

struct VisualizerFullScreenView: View {
    @EnvironmentObject private var audio: AudioEngineManager
    @Environment(\.dismiss) private var dismiss
    @State private var style: VisualizerStyle = .spectrum
    @State private var sensitivity: Double = 1.5
    @State private var visualColor: Color = .cyan
    @State private var showSettings = true

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.08, green: 0.04, blue: 0.19), .black], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("VYORA VISUALIZER").font(.system(size: 20, weight: .black)).tracking(1.5).foregroundStyle(.white)
                        Text(style.rawValue).font(.caption).foregroundStyle(.white.opacity(0.55))
                    }
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 28)).foregroundStyle(.white)
                    }
                }
                .padding(.horizontal)
                Spacer()
                Group {
                    switch style {
                    case .spectrum: spectrumView
                    case .circle: circleView
                    case .waveform: waveformView
                    case .particles: particlesView
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 280)
                .padding(.horizontal, 20)
                Spacer()
                if showSettings {
                    VStack(spacing: 14) {
                        Picker("可视化效果", selection: $style) {
                            ForEach(VisualizerStyle.allCases) { item in Text(item.rawValue).tag(item) }
                        }
                        .pickerStyle(.menu)
                        .tint(.white)
                        ColorPicker("效果颜色", selection: $visualColor, supportsOpacity: false).foregroundStyle(.white)
                        HStack {
                            Text("灵敏度").foregroundStyle(.white)
                            Slider(value: $sensitivity, in: 0.5...3.0).tint(visualColor)
                            Text(String(format: "%.1f", sensitivity)).foregroundStyle(.white).frame(width: 35)
                        }
                    }
                    .padding()
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
                    .padding(.horizontal)
                }
                HStack(spacing: 35) {
                    Button { audio.playPrevious() } label: { Image(systemName: "backward.end.fill").font(.title3).foregroundStyle(.white) }
                    Button {
                        if audio.isPlaying { audio.pause() } else { audio.play() }
                    } label: {
                        Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 27)).foregroundStyle(.white)
                    }
                    Button { showSettings.toggle() } label: { Image(systemName: "slider.horizontal.3").font(.title2).foregroundStyle(.white) }
                    Button { audio.playNext() } label: { Image(systemName: "forward.end.fill").font(.title3).foregroundStyle(.white) }
                }
                .padding(.bottom, 15)
            }
            .padding(.top, 20)
        }
        .preferredColorScheme(.dark)
    }

    private var spectrumView: some View {
        HStack(alignment: .center, spacing: 5) {
            ForEach(Array(audio.levels.enumerated()), id: \.offset) { item in
                RoundedRectangle(cornerRadius: 5)
                    .fill(LinearGradient(colors: [visualColor, .purple, .pink], startPoint: .bottom, endPoint: .top))
                    .frame(height: max(5, min(260, CGFloat(item.element) * 220 * CGFloat(sensitivity))))
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 260)
        .animation(.easeOut(duration: 0.12), value: audio.levels)
    }

    private var circleView: some View {
        GeometryReader { geometry in
            let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)
            let radius = min(geometry.size.width, geometry.size.height) * 0.24
            Canvas { context, _ in
                let count = max(audio.levels.count, 1)
                for index in 0..<count {
                    let value = index < audio.levels.count ? CGFloat(audio.levels[index]) : 0
                    let angle = Double(index) / Double(count) * 2 * Double.pi
                    let outer = radius + min(100, value * 100 * CGFloat(sensitivity))
                    let start = CGPoint(x: center.x + radius * CGFloat(cos(angle)), y: center.y + radius * CGFloat(sin(angle)))
                    let end = CGPoint(x: center.x + outer * CGFloat(cos(angle)), y: center.y + outer * CGFloat(sin(angle)))
                    var path = Path()
                    path.move(to: start)
                    path.addLine(to: end)
                    context.stroke(path, with: .color(visualColor), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                }
                let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                context.stroke(Path(ellipseIn: rect), with: .color(visualColor.opacity(0.6)), lineWidth: 2)
            }
        }
    }

    private var waveformView: some View {
        GeometryReader { _ in
            Canvas { context, size in
                let values = audio.levels
                guard values.count > 1 else { return }
                for direction: CGFloat in [-1, 1] {
                    var path = Path()
                    for index in values.indices {
                        let x = CGFloat(index) / CGFloat(values.count - 1) * size.width
                        let value = min(1, CGFloat(values[index]) * CGFloat(sensitivity))
                        let y = size.height / 2 + direction * value * size.height * 0.45
                        if index == 0 { path.move(to: CGPoint(x: x, y: y)) }
                        else { path.addLine(to: CGPoint(x: x, y: y)) }
                    }
                    context.stroke(path, with: .color(direction < 0 ? visualColor : .purple), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .animation(.easeOut(duration: 0.12), value: audio.levels)
    }

    private var particlesView: some View {
        GeometryReader { _ in
            Canvas { context, size in
                for index in audio.levels.indices {
                    let value = CGFloat(audio.levels[index])
                    let x = CGFloat((index * 67 + 31) % 100) / 100 * size.width
                    let y = CGFloat((index * 43 + 17) % 100) / 100 * size.height
                    let particleSize = max(3, min(24, value * 35 * CGFloat(sensitivity) + 3))
                    let rect = CGRect(x: x, y: y, width: particleSize, height: particleSize)
                    context.fill(Path(ellipseIn: rect), with: .color(visualColor.opacity(min(1, 0.35 + value))))
                }
            }
        }
        .animation(.easeOut(duration: 0.15), value: audio.levels)
    }
}

// MARK: 原生文件选择器，保留已验证成功的 asCopy: true

struct AudioDocumentPicker: UIViewControllerRepresentable {
    let onPick: ([URL]) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.audio], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) { }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onPick: ([URL]) -> Void
        private let onCancel: () -> Void

        init(onPick: @escaping ([URL]) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel()
        }
    }
}


import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var audio: AudioEngineManager

    @State private var showingImporter = false
    @State private var showingEQ = false
    @State private var showingAbout = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    header
                    visualizer
                    trackCard
                    playbackControls
                    toolsGrid
                }
                .padding(20)
            }
            .background(Color(red: 0.035, green: 0.045, blue: 0.075))
            .navigationBarHidden(true)
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: [.audio, .mp3, .mpeg4Audio, .wav, .aiff],
                allowsMultipleSelection: false
            ) { result in
                do {
                    guard let url = try result.get().first else { return }
                    try audio.importAudio(url)
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
            .sheet(isPresented: $showingEQ) {
                EqualizerView()
                    .environmentObject(audio)
            }
            .sheet(isPresented: $showingAbout) {
                AboutView()
            }
            .alert("无法打开音频", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("好", role: .cancel) {
                    errorMessage = nil
                }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("AVEE PLAYER")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .tracking(3)
                    .foregroundStyle(.cyan)

                Text("Music Visualizer")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }

            Spacer()

            Button {
                showingAbout = true
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 23))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("关于软件")

            Button {
                showingImporter = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 48, height: 48)
                    .background(.cyan, in: Circle())
            }
            .accessibilityLabel("导入音乐")
        }
    }

    private var visualizer: some View {
        VStack(spacing: 12) {
            HStack {
                Text("LIVE VISUALIZER")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(2)
                    .foregroundStyle(.white.opacity(0.55))

                Spacer()

                Circle()
                    .fill(audio.isPlaying ? .green : .gray)
                    .frame(width: 7, height: 7)

                Text(audio.isPlaying ? "PLAYING" : "READY")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.65))
            }

            HStack(alignment: .center, spacing: 4) {
                ForEach(Array(audio.levels.enumerated()), id: \.offset) { _, level in
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [.cyan, .blue, .purple],
                                startPoint: .bottom,
                                endPoint: .top
                            )
                        )
                        .frame(maxWidth: .infinity)
                        .frame(height: max(5, 120 * level))
                        .animation(.easeOut(duration: 0.12), value: level)
                }
            }
            .frame(height: 124, alignment: .center)
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 24)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.10, green: 0.14, blue: 0.24),
                            Color(red: 0.07, green: 0.08, blue: 0.15)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24)
                .stroke(.white.opacity(0.08))
        )
    }

    private var trackCard: some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 16)
                .fill(
                    LinearGradient(
                        colors: [.purple, .blue, .cyan],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 64, height: 64)
                .overlay(
                    Image(systemName: "waveform")
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(.white)
                )

            VStack(alignment: .leading, spacing: 5) {
                Text(audio.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text(audio.currentURL == nil ? "从文件导入一首音乐开始" : "本地音频")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
            }

            Spacer()
        }
        .padding(14)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 20))
    }

    private var playbackControls: some View {
        VStack(spacing: 12) {
            Slider(
                value: Binding(
                    get: { audio.currentTime },
                    set: { audio.seek(to: $0) }
                ),
                in: 0...max(audio.duration, 1)
            )
            .tint(.cyan)

            HStack {
                Text(audio.formatted(audio.currentTime))
                Spacer()
                Text(audio.formatted(audio.duration))
            }
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(.white.opacity(0.55))

            HStack(spacing: 34) {
                Button {
                    audio.stop()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.white.opacity(0.8))
                }

                Button {
                    audio.isPlaying ? audio.pause() : audio.play()
                } label: {
                    Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 25, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 66, height: 66)
                        .background(.cyan, in: Circle())
                }

                Button {
                    showingImporter = true
                } label: {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 20))
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
            .padding(.top, 5)
        }
    }

    private var toolsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible())],
            spacing: 12
        ) {
            toolButton("均衡器", subtitle: "5 段 EQ", icon: "slider.horizontal.3") {
                showingEQ = true
            }

            toolButton("导入音乐", subtitle: "从文件 App 选择", icon: "folder") {
                showingImporter = true
            }

            toolButton("海阔天空", subtitle: "播放内置歌曲", icon: "music.note") {
                do {
                    try audio.loadBuiltInSong()
                    audio.play()
                } catch {
                    errorMessage = error.localizedDescription
                }
            }

            toolButton("关于软件", subtitle: "版本与开发者", icon: "info.circle") {
                showingAbout = true
            }

            toolButton(
                "可视化模板",
                subtitle: "后续版本开发",
                icon: "sparkles",
                enabled: false
            ) {}

            toolButton(
                "视频导出",
                subtitle: "后续版本开发",
                icon: "square.and.arrow.up",
                enabled: false
            ) {}
        }
    }

    private func toolButton(
        _ title: String,
        subtitle: String,
        icon: String,
        enabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundStyle(.cyan)

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)

                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.5))
                }

                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 68)
            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 17))
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.48)
    }
}

struct AboutView: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 76))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.cyan, .blue, .purple],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Text("AVEE PLAYER")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)

                Text("Music Visualizer")
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.6))

                VStack(spacing: 14) {
                    aboutRow("软件版本", value: "1.0")
                    aboutRow("软件作者", value: "PiYao112")
                    aboutRow("软件平台", value: "iOS")
                }
                .padding(18)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))

                Spacer()
            }
            .padding(24)
            .padding(.top, 30)
            .background(Color(red: 0.035, green: 0.045, blue: 0.075))
            .navigationTitle("关于软件")
            .navigationBarTitleDisplayMode(.inline)
            .preferredColorScheme(.dark)
        }
    }

    private func aboutRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.white.opacity(0.65))

            Spacer()

            Text(value)
                .foregroundStyle(.white)
                .fontWeight(.semibold)
        }
        .font(.system(size: 14))
    }
}

struct EqualizerView: View {
    @EnvironmentObject private var audio: AudioEngineManager
    @State private var gains: [Double] = [0, 0, 0, 0, 0]

    private let labels = ["60 Hz", "250 Hz", "1 kHz", "4 kHz", "12 kHz"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Toggle(
                    "启用均衡器",
                    isOn: Binding(
                        get: { audio.eqEnabled },
                        set: { audio.setEQEnabled($0) }
                    )
                )
                .tint(.cyan)

                HStack(alignment: .center, spacing: 14) {
                    ForEach(0..<5, id: \.self) { index in
                        VStack(spacing: 10) {
                            Text("\(Int(gains[index]))")
                                .font(.caption.monospacedDigit())

                            Slider(value: $gains[index], in: -12...12)
                                .tint(.cyan)
                                .rotationEffect(.degrees(-90))
                                .frame(width: 130, height: 28)
                                .onChange(of: gains[index]) { value in
                                    audio.setEQGain(Float(value), band: index)
                                }

                            Text(labels[index])
                                .font(.system(size: 10))
                                .fixedSize()
                        }
                        .frame(maxWidth: .infinity)
                    }
                }

                Spacer()
            }
            .padding(22)
            .navigationTitle("均衡器")
            .navigationBarTitleDisplayMode(.inline)
            .background(Color(red: 0.035, green: 0.045, blue: 0.075))
            .preferredColorScheme(.dark)
        }
    }
}

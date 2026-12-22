
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var audio: AudioEngineManager

    @State private var showingImporter = false
    @State private var showingEQ = false
    @State private var showingAbout = false
    @State private var showingMessage = false
    @State private var statusMessage = ""

    @State private var eqGains: [Double] = [0, 0, 0, 0, 0]

    private let eqNames = [
        "低音 60 Hz",
        "低中音 250 Hz",
        "中音 1 kHz",
        "高中音 4 kHz",
        "高音 12 kHz"
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.04, green: 0.05, blue: 0.13),
                        Color(red: 0.10, green: 0.06, blue: 0.20)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 22) {
                        header
                        visualizer
                        trackCard
                        playbackControls
                        progressControl
                        volumeControl
                        toolsGrid
                    }
                    .padding()
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .preferredColorScheme(.dark)

        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.audio],
            allowsMultipleSelection: true
        ) { result in
            handleImport(result)
        }

        .sheet(isPresented: $showingEQ) {
            equalizerSheet
        }

        .sheet(isPresented: $showingAbout) {
            aboutSheet
        }

        .alert(
            "音乐导入",
            isPresented: $showingMessage
        ) {
            Button("确定", role: .cancel) {}
        } message: {
            Text(statusMessage)
        }
    }

    // MARK: - 文件导入

    private func openImporter() {
        showingImporter = true
    }

    private func handleImport(
        _ result: Result<[URL], Error>
    ) {
        switch result {
        case .success(let urls):

            guard !urls.isEmpty else {
                return
            }

            var successCount = 0
            var failedFiles: [String] = []

            for url in urls {
                do {
                    try audio.importAudio(url)
                    successCount += 1
                } catch {
                    failedFiles.append(
                        "\(url.lastPathComponent)：\(error.localizedDescription)"
                    )
                }
            }

            if failedFiles.isEmpty {
                statusMessage =
                    "成功导入 \(successCount) 首音乐！当前播放：\(audio.title)"
            } else {
                statusMessage = """
                成功导入：\(successCount) 首
                导入失败：\(failedFiles.count) 首

                \(failedFiles.joined(separator: "\n"))
                """
            }

            showingMessage = true

        case .failure(let error):

            let nsError = error as NSError

            if nsError.code != NSUserCancelledError {
                statusMessage =
                    "文件选择失败：\(error.localizedDescription)"
                showingMessage = true
            }
        }
    }

    // MARK: - 顶部标题

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text("AVEE PLAYER")
                    .font(.system(size: 27, weight: .black))
                    .foregroundStyle(.white)

                Text("音乐播放器")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.55))
            }

            Spacer()

            Button {
                showingAbout = true
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 23))
                    .foregroundStyle(.cyan)
                    .frame(width: 46, height: 46)
                    .background(.white.opacity(0.08))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)

            Button(action: openImporter) {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(.purple)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 频谱

    private var visualizer: some View {
        VStack(spacing: 12) {
            HStack {
                Text("AUDIO VISUALIZER")
                    .font(.caption.bold())
                    .foregroundStyle(.white.opacity(0.65))

                Spacer()

                Circle()
                    .fill(audio.isPlaying ? .green : .gray)
                    .frame(width: 8, height: 8)

                Text(audio.isPlaying ? "PLAYING" : "STOPPED")
                    .font(.caption2.bold())
                    .foregroundStyle(.white.opacity(0.6))
            }

            HStack(alignment: .center, spacing: 4) {
                ForEach(
                    Array(audio.levels.enumerated()),
                    id: \.offset
                ) { _, level in
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [.cyan, .purple],
                                startPoint: .bottom,
                                endPoint: .top
                            )
                        )
                        .frame(maxWidth: .infinity)
                        .frame(
                            height: max(
                                5,
                                CGFloat(level) * 105
                            )
                        )
                }
            }
            .frame(height: 110)
            .padding(.vertical, 10)
        }
        .padding(18)
        .background(.white.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 22))
    }

    // MARK: - 当前歌曲

    private var trackCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("当前播放")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.55))

            HStack(spacing: 14) {
                Image(systemName: "music.note")
                    .font(.system(size: 28))
                    .foregroundStyle(.cyan)
                    .frame(width: 60, height: 60)
                    .background(.cyan.opacity(0.13))
                    .clipShape(RoundedRectangle(cornerRadius: 15))

                VStack(alignment: .leading, spacing: 6) {
                    Text(audio.title)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text(
                        audio.currentURL == nil
                        ? "请选择音乐文件"
                        : "本地音乐"
                    )
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.55))
                }

                Spacer()

                Image(systemName: "waveform")
                    .font(.title2)
                    .foregroundStyle(.purple)
            }
        }
        .padding(18)
        .background(.white.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }

    // MARK: - 播放控制

    private var playbackControls: some View {
        HStack(spacing: 28) {
            Button {
                audio.stop()
            } label: {
                Image(systemName: "stop.fill")
                    .font(.title2)
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 48, height: 48)
            }
            .buttonStyle(.plain)

            Button {
                if audio.isPlaying {
                    audio.pause()
                } else {
                    audio.play()
                }
            } label: {
                Image(
                    systemName: audio.isPlaying
                    ? "pause.fill"
                    : "play.fill"
                )
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 76, height: 76)
                .background(
                    LinearGradient(
                        colors: [.cyan, .purple],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .clipShape(Circle())
            }
            .buttonStyle(.plain)

            Button(action: openImporter) {
                Image(systemName: "music.note.list")
                    .font(.title2)
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 48, height: 48)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    // MARK: - 播放进度

    private var progressControl: some View {
        VStack(spacing: 8) {
            Slider(
                value: Binding(
                    get: {
                        audio.currentTime
                    },
                    set: {
                        audio.seek(to: $0)
                    }
                ),
                in: 0...max(audio.duration, 1)
            )
            .tint(.cyan)
            .disabled(audio.currentURL == nil)

            HStack {
                Text(audio.formatted(audio.currentTime))

                Spacer()

                Text(audio.formatted(audio.duration))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white.opacity(0.6))
        }
    }

    // MARK: - 音量

    private var volumeControl: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "speaker.fill")

                Text("音量")
                    .font(.subheadline.bold())

                Spacer()

                Text("\(Int(audio.volume * 100))%")
                    .font(.caption.monospacedDigit())
            }
            .foregroundStyle(.white.opacity(0.8))

            Slider(
                value: Binding(
                    get: {
                        Double(audio.volume)
                    },
                    set: {
                        audio.setVolume(Float($0))
                    }
                ),
                in: 0...1
            )
            .tint(.purple)
        }
        .padding(16)
        .background(.white.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    // MARK: - 工具按钮

    private var toolsGrid: some View {
        HStack(spacing: 14) {
            Button(action: openImporter) {
                toolButton(
                    icon: "folder.fill",
                    title: "导入音乐"
                )
            }
            .buttonStyle(.plain)

            Button {
                showingEQ = true
            } label: {
                toolButton(
                    icon: "slider.horizontal.3",
                    title: "均衡器"
                )
            }
            .buttonStyle(.plain)

            Button {
                showingAbout = true
            } label: {
                toolButton(
                    icon: "info.circle.fill",
                    title: "关于软件"
                )
            }
            .buttonStyle(.plain)
        }
    }

    private func toolButton(
        icon: String,
        title: String
    ) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(.cyan)

            Text(title)
                .font(.caption.bold())
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 90)
        .background(.white.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - 均衡器

    private var equalizerSheet: some View {
        NavigationStack {
            Form {
                Section("均衡器设置") {
                    Toggle(
                        "启用均衡器",
                        isOn: Binding(
                            get: {
                                audio.eqEnabled
                            },
                            set: {
                                audio.setEQEnabled($0)
                            }
                        )
                    )
                    .tint(.purple)
                }

                Section("五段频率调节") {
                    ForEach(0..<5, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(eqNames[index])

                                Spacer()

                                Text(
                                    String(
                                        format: "%.1f dB",
                                        eqGains[index]
                                    )
                                )
                                .monospacedDigit()
                            }

                            Slider(
                                value: Binding(
                                    get: {
                                        eqGains[index]
                                    },
                                    set: {
                                        eqGains[index] = $0
                                        audio.setEQGain(
                                            Float($0),
                                            band: index
                                        )
                                    }
                                ),
                                in: -12...12
                            )
                            .tint(.purple)
                        }
                        .padding(.vertical, 5)
                    }
                }

                Section {
                    Button("恢复默认") {
                        for index in 0..<5 {
                            eqGains[index] = 0
                            audio.setEQGain(0, band: index)
                        }
                    }
                }
            }
            .navigationTitle("均衡器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        showingEQ = false
                    }
                }
            }
        }
    }

    // MARK: - 关于软件

    private var aboutSheet: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 75))
                    .foregroundStyle(.cyan)

                Text("AVEE PLAYER")
                    .font(.system(size: 26, weight: .black))
                    .foregroundStyle(.white)

                Text("音乐播放器")
                    .foregroundStyle(.white.opacity(0.65))

                Divider()
                    .overlay(.white.opacity(0.2))

                HStack {
                    Text("版本")
                    Spacer()
                    Text("1.0")
                }

                HStack {
                    Text("开发者")
                    Spacer()
                    Text("PiYao112")
                }

                HStack {
                    Text("平台")
                    Spacer()
                    Text("iOS")
                }

                Spacer()
            }
            .padding(25)
            .background(
                Color(red: 0.07, green: 0.06, blue: 0.15)
            )
            .navigationTitle("关于")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        showingAbout = false
                    }
                }
            }
        }
    }
}

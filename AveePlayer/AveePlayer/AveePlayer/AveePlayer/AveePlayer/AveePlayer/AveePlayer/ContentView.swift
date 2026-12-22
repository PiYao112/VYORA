
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 可视化类型

enum VisualizerStyle: String, CaseIterable, Identifiable {
    case spectrum = "音频频谱"
    case circle = "圆形频谱"
    case waveform = "音频波形"
    case particles = "粒子律动"

    var id: String { rawValue }
}

// MARK: - 主页面

struct ContentView: View {

    @EnvironmentObject private var audio: AudioEngineManager

    @State private var showingImporter = false
    @State private var showingEQ = false
    @State private var showingAbout = false
    @State private var showingMessage = false
    @State private var showingVisualizer = false

    @State private var statusMessage = ""
    @State private var isImporting = false

    @State private var eqGains: [Double] = [
        0, 0, 0, 0, 0
    ]

    private let frequencies = [
        "60 Hz",
        "250 Hz",
        "1 kHz",
        "4 kHz",
        "12 kHz"
    ]

    var body: some View {

        NavigationStack {

            ZStack {

                LinearGradient(
                    colors: [
                        Color(red: 0.035, green: 0.04, blue: 0.12),
                        Color(red: 0.09, green: 0.045, blue: 0.20),
                        .black
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                ScrollView {

                    VStack(spacing: 22) {

                        header

                        visualizer

                        trackCard

                        playbackControls

                        volumeControl

                        toolsGrid
                    }
                    .padding()
                }
            }
            .navigationBarHidden(true)

            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: [.audio],
                allowsMultipleSelection: true
            ) { result in
                handleImport(result)
            }

            .alert(
                "提示",
                isPresented: $showingMessage
            ) {
                Button("确定", role: .cancel) { }
            } message: {
                Text(statusMessage)
            }

            .sheet(isPresented: $showingEQ) {
                equalizerView
            }

            .sheet(isPresented: $showingAbout) {
                aboutView
            }

            .fullScreenCover(isPresented: $showingVisualizer) {
                VisualizerFullScreenView()
                    .environmentObject(audio)
            }

            .overlay {

                if isImporting {

                    ZStack {

                        Color.black.opacity(0.65)
                            .ignoresSafeArea()

                        VStack(spacing: 15) {

                            ProgressView()
                                .tint(.white)
                                .scaleEffect(1.4)

                            Text("正在导入音乐...")
                                .foregroundColor(.white)

                            Text("请不要关闭软件")
                                .font(.system(size: 12))
                                .foregroundColor(.gray)
                        }
                        .padding(30)
                        .background(.ultraThinMaterial)
                        .clipShape(
                            RoundedRectangle(cornerRadius: 20)
                        )
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - 顶部

    private var header: some View {

        HStack {

            VStack(alignment: .leading, spacing: 5) {

                Text("AVEE PLAYER")
                    .font(.system(size: 27, weight: .black))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.cyan, .purple, .pink],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )

                Text("MUSIC EXPERIENCE")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(4)
                    .foregroundColor(.gray)
            }

            Spacer()

            Button {
                showingAbout = true
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 25))
                    .foregroundColor(.white)
            }
        }
    }

    // MARK: - 首页频谱

    private var visualizer: some View {

        HStack(alignment: .center, spacing: 5) {

            ForEach(
                Array(audio.levels.enumerated()),
                id: \.offset
            ) { item in

                let level = CGFloat(item.element)

                RoundedRectangle(cornerRadius: 5)
                    .fill(
                        LinearGradient(
                            colors: [
                                .cyan,
                                .purple,
                                .pink
                            ],
                            startPoint: .bottom,
                            endPoint: .top
                        )
                    )
                    .frame(
                        height: max(
                            8,
                            min(130, 130 * level)
                        )
                    )
            }
        }
        .frame(height: 140)
        .padding()
        .background(Color.white.opacity(0.045))
        .clipShape(
            RoundedRectangle(cornerRadius: 22)
        )
        .onTapGesture {
            showingVisualizer = true
        }
    }

    // MARK: - 音乐信息

    private var trackCard: some View {

        VStack(spacing: 14) {

            Image(systemName: "waveform")
                .font(.system(size: 45))
                .foregroundStyle(
                    LinearGradient(
                        colors: [.cyan, .purple],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Text(audio.title)
                .font(.system(size: 19, weight: .bold))
                .foregroundColor(.white)
                .lineLimit(2)
                .multilineTextAlignment(.center)

            HStack {

                Text(audio.formatted(audio.currentTime))

                Spacer()

                Text(audio.formatted(audio.duration))
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(.gray)

            Slider(
                value: Binding(
                    get: {
                        audio.currentTime
                    },
                    set: {
                        audio.seek(to: $0)
                    }
                ),
                in: 0...max(audio.duration, 0.01)
            )
            .tint(.cyan)
            .disabled(audio.duration <= 0)
        }
        .padding(20)
        .background(Color.white.opacity(0.055))
        .clipShape(
            RoundedRectangle(cornerRadius: 22)
        )
    }

    // MARK: - 播放控制

    private var playbackControls: some View {

        HStack(spacing: 35) {

            Button {
                audio.stop()
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 23))
                    .foregroundColor(.white)
            }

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
                .foregroundColor(.white)
                .frame(width: 75, height: 75)
                .background(
                    LinearGradient(
                        colors: [.cyan, .purple],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .clipShape(Circle())
            }
        }
        .padding(.vertical, 5)
    }

    // MARK: - 音量

    private var volumeControl: some View {

        VStack(alignment: .leading, spacing: 10) {

            HStack {

                Image(systemName: "speaker.fill")

                Text("音量")

                Spacer()

                Text("\(Int(audio.volume * 100))%")
            }
            .foregroundColor(.white)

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
        .padding()
        .background(Color.white.opacity(0.05))
        .clipShape(
            RoundedRectangle(cornerRadius: 18)
        )
    }

    // MARK: - 功能按钮

    private var toolsGrid: some View {

        LazyVGrid(
            columns: [
                GridItem(.flexible()),
                GridItem(.flexible())
            ],
            spacing: 14
        ) {

            toolButton(
                "导入音乐",
                icon: "folder.fill",
                color: .cyan
            ) {
                showingImporter = true
            }

            NavigationLink {
                MusicLibraryView()
                    .environmentObject(audio)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "folder.badge.gearshape")
                        .font(.system(size: 20))

                    Text("文件管理")
                        .font(.system(size: 14, weight: .bold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 19)
                .background(Color.orange.opacity(0.20))
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(
                            Color.orange.opacity(0.5),
                            lineWidth: 1
                        )
                }
                .clipShape(
                    RoundedRectangle(cornerRadius: 16)
                )
            }

            toolButton(
                "均衡器",
                icon: "slider.horizontal.3",
                color: .purple
            ) {
                showingEQ = true
            }

            toolButton(
                "可视化模块",
                icon: "sparkles",
                color: .pink
            ) {
                showingVisualizer = true
            }

            toolButton(
                "停止播放",
                icon: "stop.circle.fill",
                color: .pink
            ) {
                audio.stop()
            }

            toolButton(
                "关于软件",
                icon: "info.circle.fill",
                color: .blue
            ) {
                showingAbout = true
            }
        }
    }

    private func toolButton(
        _ title: String,
        icon: String,
        color: Color,
        action: @escaping () -> Void
    ) -> some View {

        Button(action: action) {

            HStack(spacing: 10) {

                Image(systemName: icon)
                    .font(.system(size: 20))

                Text(title)
                    .font(.system(size: 14, weight: .bold))
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 19)
            .background(color.opacity(0.20))
            .overlay {

                RoundedRectangle(cornerRadius: 16)
                    .stroke(
                        color.opacity(0.5),
                        lineWidth: 1
                    )
            }
            .clipShape(
                RoundedRectangle(cornerRadius: 16)
            )
        }
        .disabled(isImporting)
    }

    // MARK: - 导入音乐

    private func handleImport(
        _ result: Result<[URL], Error>
    ) {

        switch result {

        case .success(let urls):

            guard !urls.isEmpty else {
                return
            }

            guard !isImporting else {
                return
            }

            isImporting = true

            Task { @MainActor in

                var successCount = 0
                var failedFiles: [String] = []

                for url in urls {

                    do {

                        try await audio.importAudio(url)

                        successCount += 1

                    } catch {

                        failedFiles.append(
                            "\(url.lastPathComponent)：\(error.localizedDescription)"
                        )
                    }
                }

                isImporting = false

                if failedFiles.isEmpty {

                    statusMessage =
                        "成功导入 \(successCount) 首音乐！"

                } else {

                    statusMessage = """
                    导入完成

                    成功导入：\(successCount) 首
                    导入失败：\(failedFiles.count) 首

                    \(failedFiles.joined(separator: "\n"))
                    """
                }

                showingMessage = true
            }

        case .failure(let error):

            let nsError = error as NSError

            if nsError.code != NSUserCancelledError {

                statusMessage =
                    "文件选择失败：\(error.localizedDescription)"

                showingMessage = true
            }
        }
    }

    // MARK: - 均衡器

    private var equalizerView: some View {

        NavigationStack {

            VStack(spacing: 25) {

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

                ForEach(0..<5, id: \.self) { index in

                    VStack(spacing: 8) {

                        HStack {

                            Text(frequencies[index])

                            Spacer()

                            Text(
                                "\(Int(eqGains[index])) dB"
                            )
                        }
                        .foregroundColor(.white)

                        Slider(
                            value: $eqGains[index],
                            in: -12...12,
                            step: 1
                        )
                        .tint(.cyan)
                        .onChange(
                            of: eqGains[index]
                        ) { value in

                            audio.setEQGain(
                                Float(value),
                                band: index
                            )
                        }
                    }
                }

                Spacer()
            }
            .padding()
            .navigationTitle("五段均衡器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {

                ToolbarItem(placement: .topBarTrailing) {

                    Button("完成") {
                        showingEQ = false
                    }
                }
            }
        }
    }

    // MARK: - 关于

    private var aboutView: some View {

        NavigationStack {

            VStack(spacing: 18) {

                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 75))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.cyan, .purple],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Text("AVEE PLAYER")
                    .font(.system(size: 25, weight: .black))
                    .foregroundColor(.white)

                Text("版本 1.0")
                    .foregroundColor(.gray)

                Divider()

                Text("开发者")
                    .foregroundColor(.gray)

                Text("PiYao112")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.cyan)

                Text("感谢使用 Avee Player")
                    .font(.system(size: 13))
                    .foregroundColor(.gray)

                Spacer()
            }
            .padding(.top, 45)
            .frame(maxWidth: .infinity)
            .background(
                Color.black.ignoresSafeArea()
            )
            .navigationTitle("关于")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {

                ToolbarItem(placement: .topBarTrailing) {

                    Button("关闭") {
                        showingAbout = false
                    }
                }
            }
        }
    }
}

// MARK: - 音乐库

struct MusicLibraryView: View {

    @EnvironmentObject private var audio: AudioEngineManager

    var body: some View {

        NavigationStack {

            VStack(spacing: 20) {

                Image(systemName: "music.note.list")
                    .font(.system(size: 55))
                    .foregroundColor(.cyan)

                Text("音乐库")
                    .font(.title2)
                    .bold()

                Text(
                    audio.currentURL == nil
                    ? "暂时没有正在播放的音乐"
                    : audio.title
                )
                .foregroundColor(.secondary)

                if audio.currentURL != nil {

                    Button {

                        if audio.isPlaying {
                            audio.pause()
                        } else {
                            audio.play()
                        }

                    } label: {

                        Label(
                            audio.isPlaying ? "暂停" : "播放",
                            systemImage: audio.isPlaying
                            ? "pause.fill"
                            : "play.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                }

                Spacer()
            }
            .padding()
            .navigationTitle("音乐库")
        }
    }
}

// MARK: - 全屏可视化页面

struct VisualizerFullScreenView: View {

    @EnvironmentObject private var audio: AudioEngineManager
    @Environment(\.dismiss) private var dismiss

    @State private var style: VisualizerStyle = .spectrum
    @State private var sensitivity: Double = 1.5
    @State private var visualColor: Color = .cyan
    @State private var showSettings = true

    var body: some View {

        ZStack {

            Color.black
                .ignoresSafeArea()

            VStack(spacing: 20) {

                HStack {

                    VStack(alignment: .leading, spacing: 5) {

                        Text("AVEE VISUALIZER")
                            .font(.system(size: 21, weight: .black))
                            .foregroundColor(.white)

                        Text(style.rawValue)
                            .font(.system(size: 12))
                            .foregroundColor(.gray)
                    }

                    Spacer()

                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 29))
                            .foregroundColor(.white)
                    }
                }
                .padding(.horizontal)

                Spacer()

                Group {

                    switch style {

                    case .spectrum:
                        spectrumView

                    case .circle:
                        circleView

                    case .waveform:
                        waveformView

                    case .particles:
                        particlesView
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 280)
                .padding(.horizontal, 20)

                Spacer()

                if showSettings {

                    VStack(spacing: 15) {

                        Picker(
                            "可视化效果",
                            selection: $style
                        ) {

                            ForEach(
                                VisualizerStyle.allCases
                            ) { item in

                                Text(item.rawValue)
                                    .tag(item)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(.white)

                        ColorPicker(
                            "效果颜色",
                            selection: $visualColor,
                            supportsOpacity: false
                        )
                        .foregroundColor(.white)

                        HStack {

                            Text("灵敏度")
                                .foregroundColor(.white)

                            Slider(
                                value: $sensitivity,
                                in: 0.5...3.0
                            )
                            .tint(visualColor)

                            Text(
                                String(
                                    format: "%.1f",
                                    sensitivity
                                )
                            )
                            .foregroundColor(.white)
                            .frame(width: 35)
                        }
                    }
                    .padding()
                    .background(
                        Color.white.opacity(0.08)
                    )
                    .clipShape(
                        RoundedRectangle(cornerRadius: 18)
                    )
                    .padding(.horizontal)
                }

                HStack(spacing: 35) {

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
                        .font(.system(size: 27))
                        .foregroundColor(.white)
                    }

                    Button {
                        showSettings.toggle()
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 25))
                            .foregroundColor(.white)
                    }

                    Button {
                        audio.stop()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 25))
                            .foregroundColor(.white)
                    }
                }
                .padding(.bottom, 15)
            }
            .padding(.top, 20)
        }
        .preferredColorScheme(.dark)
    }

    // MARK: 音频频谱

    private var spectrumView: some View {

        HStack(alignment: .center, spacing: 5) {

            ForEach(
                Array(audio.levels.enumerated()),
                id: \.offset
            ) { item in

                let level = CGFloat(item.element)

                RoundedRectangle(cornerRadius: 5)
                    .fill(
                        LinearGradient(
                            colors: [
                                visualColor,
                                .purple,
                                .pink
                            ],
                            startPoint: .bottom,
                            endPoint: .top
                        )
                    )
                    .frame(
                        height: max(
                            5,
                            min(
                                260,
                                level * 220 * CGFloat(sensitivity)
                            )
                        )
                    )
            }
        }
        .frame(height: 260)
        .animation(
            .easeOut(duration: 0.12),
            value: audio.levels
        )
    }

    // MARK: 圆形频谱

    private var circleView: some View {

        GeometryReader { geometry in

            let center = CGPoint(
                x: geometry.size.width / 2,
                y: geometry.size.height / 2
            )

            let radius = min(
                geometry.size.width,
                geometry.size.height
            ) * 0.24

            Canvas { context, size in

                let count = max(audio.levels.count, 1)

                for index in 0..<count {

                    let value: CGFloat =
                        index < audio.levels.count
                        ? CGFloat(audio.levels[index])
                        : 0

                    let angle =
                        Double(index) /
                        Double(count) *
                        2 * Double.pi

                    let inner = radius

                    let outer = radius + min(
                        100,
                        value * 100 * CGFloat(sensitivity)
                    )

                    let start = CGPoint(
                        x: center.x +
                        inner * CGFloat(cos(angle)),
                        y: center.y +
                        inner * CGFloat(sin(angle))
                    )

                    let end = CGPoint(
                        x: center.x +
                        outer * CGFloat(cos(angle)),
                        y: center.y +
                        outer * CGFloat(sin(angle))
                    )

                    var path = Path()

                    path.move(to: start)
                    path.addLine(to: end)

                    context.stroke(
                        path,
                        with: .color(visualColor),
                        style: StrokeStyle(
                            lineWidth: 4,
                            lineCap: .round
                        )
                    )
                }

                let circleRect = CGRect(
                    x: center.x - radius,
                    y: center.y - radius,
                    width: radius * 2,
                    height: radius * 2
                )

                context.stroke(
                    Path(ellipseIn: circleRect),
                    with: .color(
                        visualColor.opacity(0.6)
                    ),
                    lineWidth: 2
                )
            }
        }
    }

    // MARK: 音频波形

    private var waveformView: some View {

        GeometryReader { geometry in

            Canvas { context, size in

                let values = audio.levels

                guard values.count > 1 else {
                    return
                }

                var upperPath = Path()

                for index in values.indices {

                    let x = CGFloat(index) /
                        CGFloat(values.count - 1) *
                        size.width

                    let value = min(
                        1,
                        CGFloat(values[index]) *
                        CGFloat(sensitivity)
                    )

                    let y = size.height / 2 -
                        value * size.height * 0.45

                    if index == 0 {

                        upperPath.move(
                            to: CGPoint(x: x, y: y)
                        )

                    } else {

                        upperPath.addLine(
                            to: CGPoint(x: x, y: y)
                        )
                    }
                }

                context.stroke(
                    upperPath,
                    with: .color(visualColor),
                    style: StrokeStyle(
                        lineWidth: 3,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )

                var lowerPath = Path()

                for index in values.indices {

                    let x = CGFloat(index) /
                        CGFloat(values.count - 1) *
                        size.width

                    let value = min(
                        1,
                        CGFloat(values[index]) *
                        CGFloat(sensitivity)
                    )

                    let y = size.height / 2 +
                        value * size.height * 0.45

                    if index == 0 {

                        lowerPath.move(
                            to: CGPoint(x: x, y: y)
                        )

                    } else {

                        lowerPath.addLine(
                            to: CGPoint(x: x, y: y)
                        )
                    }
                }

                context.stroke(
                    lowerPath,
                    with: .color(.purple),
                    lineWidth: 2
                )
            }
        }
        .animation(
            .easeOut(duration: 0.12),
            value: audio.levels
        )
    }

    // MARK: 粒子律动

    private var particlesView: some View {

        GeometryReader { geometry in

            Canvas { context, size in

                let count = audio.levels.count

                guard count > 0 else {
                    return
                }

                for index in 0..<count {

                    let value = CGFloat(
                        audio.levels[index]
                    )

                    let x = CGFloat(
                        (index * 67 + 31) % 100
                    ) / 100 * size.width

                    let y = CGFloat(
                        (index * 43 + 17) % 100
                    ) / 100 * size.height

                    let particleSize = max(
                        3,
                        min(
                            24,
                            value * 35 *
                            CGFloat(sensitivity) + 3
                        )
                    )

                    let rect = CGRect(
                        x: x,
                        y: y,
                        width: particleSize,
                        height: particleSize
                    )

                    context.fill(
                        Path(ellipseIn: rect),
                        with: .color(
                            visualColor.opacity(
                                min(1, 0.35 + value)
                            )
                        )
                    )
                }
            }
        }
        .animation(
            .easeOut(duration: 0.15),
            value: audio.levels
        )
    }
}

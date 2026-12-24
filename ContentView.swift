import SwiftUI
import UniformTypeIdentifiers
import UIKit
import PhotosUI

enum VisualizerStyle: String, CaseIterable, Identifiable {
    case spectrum = "音频频谱"
    case circle = "圆形频谱"
    case waveform = "音频波形"
    case particles = "粒子律动"
    case neonSpectrum = "霓虹频谱"
    case energyRing = "环形能量"
    case glowingWave = "发光波浪"
    case particleBurst = "粒子爆发"
    case threeD = "立体频谱"
    case mirror = "镜像频谱"
    case radial = "放射频谱"
    case tunnel = "音乐隧道"
    case rainbow = "彩虹柱状"
    case liquid = "液态音波"
    case concentric = "同心圆"
    case lissajous = "李萨如曲线"
    case hud = "科幻 HUD"
    case flame = "火焰律动"
    case bubbles = "气泡律动"
    case matrix = "数字矩阵"
    case geometry = "几何律动"
    case galaxy = "星河粒子"
    case ribbons = "光带律动"
    case cyberGrid = "赛博网格"

    var id: String { rawValue }
}

private let vyoraAccent = Color(red: 0.69, green: 0.53, blue: 1.0)

private enum VYORATab: Hashable {
    case player, library, visualizer, equalizer, plugins, settings
}

struct ContentView: View {
    @EnvironmentObject private var audio: AudioEngineManager

    @StateObject private var musicSourceManager = MusicSourceManager()
    @State private var showingOnlineMusic = false

    @AppStorage("VYORA.backgroundPath") private var backgroundPath = ""
    @AppStorage("VYORA.backgroundOpacity") private var backgroundOpacity = 0.42
    @AppStorage("VYORA.backgroundBlur") private var backgroundBlur = 8.0
    @AppStorage("VYORA.theme") private var themeName = "紫夜"
    @AppStorage("VYORA.glassStrength") private var glassStrength = 0.78
    @AppStorage("VYORA.visualizerStyle") private var savedVisualizerStyle = VisualizerStyle.spectrum.rawValue

    @State private var selectedTab: VYORATab = .player
    @State private var backgroundImage: UIImage?
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showingImporter = false
    @State private var showingAbout = false
    @State private var showingMessage = false
    @State private var statusMessage = ""
    @State private var isImporting = false
    @State private var eqGains: [Double] = [0, 0, 0, 0, 0]
    @State private var visualizerStyle: VisualizerStyle = .spectrum
    @State private var visualizerSensitivity: Double = 1.5
    @State private var visualizerColor: Color = .cyan

    private let frequencies = ["60 Hz", "250 Hz", "1 kHz", "4 kHz", "12 kHz"]

    private var themeColors: [Color] {
        switch themeName {
        case "海蓝":
            return [
                Color(red: 0.025, green: 0.10, blue: 0.20),
                Color(red: 0.025, green: 0.22, blue: 0.30),
                .black
            ]
        case "玫瑰":
            return [
                Color(red: 0.20, green: 0.055, blue: 0.16),
                Color(red: 0.20, green: 0.035, blue: 0.12),
                .black
            ]
        case "纯黑":
            return [.black, Color(white: 0.045), .black]
        default:
            return [
                Color(red: 0.10, green: 0.055, blue: 0.23),
                Color(red: 0.035, green: 0.055, blue: 0.16),
                .black
            ]
        }
    }

    var body: some View {
        ZStack {
            backgroundView

            TabView(selection: $selectedTab) {
                playerPage
                    .tabItem {
                        Label("播放", systemImage: "play.circle.fill")
                    }
                    .tag(VYORATab.player)

                MusicLibraryView()
                    .environmentObject(audio)
                    .tabItem {
                        Label("音乐库", systemImage: "music.note.list")
                    }
                    .tag(VYORATab.library)

                visualizerTab
                    .tabItem {
                        Label("可视化", systemImage: "waveform.path")
                    }
                    .tag(VYORATab.visualizer)

                equalizerTab
                    .tabItem {
                        Label("均衡器", systemImage: "slider.horizontal.3")
                    }
                    .tag(VYORATab.equalizer)

                CodaPluginHostView()
                    .tabItem {
                        Label("音乐源", systemImage: "waveform")
                    }
                    .tag(VYORATab.plugins)

                settingsView
                    .tabItem {
                        Label("设置", systemImage: "gearshape.fill")
                    }
                    .tag(VYORATab.settings)
            }
            .tint(vyoraAccent)
        }
        .sheet(isPresented: $showingImporter) {
            AudioDocumentPicker(
                onPick: { urls in
                    showingImporter = false
                    handleImport(urls)
                },
                onCancel: {
                    showingImporter = false
                }
            )
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showingAbout) {
            aboutView
        }
        .sheet(isPresented: $showingOnlineMusic) {
            OnlineMusicView()
                .environmentObject(musicSourceManager)
                .preferredColorScheme(.dark)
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
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(1.3)

                        Text("正在导入音乐…")
                            .font(.headline)

                        Text("请保持 VYORA 在前台")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.65))
                    }
                    .foregroundStyle(.white)
                    .padding(30)
                    .background(
                        .ultraThinMaterial,
                        in: RoundedRectangle(cornerRadius: 24)
                    )
                }
            }
        }
        .onAppear {
            loadBackgroundImage()
            visualizerStyle = VisualizerStyle(rawValue: savedVisualizerStyle) ?? .spectrum
        }
        .onChange(of: backgroundPath) { _ in
            loadBackgroundImage()
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - 液态玻璃主页

    private var playerPage: some View {
        GeometryReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(spacing: 19) {
                    header

                    compactVisualizerCard

                    nowPlayingCard(availableHeight: proxy.size.height)

                    playbackControls

                    volumeCard

                    Button {
                        showingImporter = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 19))

                            Text("导入音乐")
                                .font(.system(size: 16, weight: .bold))

                            Spacer()

                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 13, weight: .bold))
                                .opacity(0.7)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .frame(height: 58)
                        .background {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(.ultraThinMaterial)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [
                                                    .purple.opacity(0.30),
                                                    .blue.opacity(0.12),
                                                    .clear
                                                ],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                }
                                .overlay {
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .stroke(.white.opacity(0.22), lineWidth: 1)
                                }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(isImporting)

                    Button {
                        showingOnlineMusic = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "globe")
                                .font(.system(size: 19))

                            Text("在线音乐")
                                .font(.system(size: 16, weight: .bold))

                            Spacer()

                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 13, weight: .bold))
                                .opacity(0.7)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .frame(height: 58)
                        .background {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(.ultraThinMaterial)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [
                                                    .cyan.opacity(0.22),
                                                    .blue.opacity(0.16),
                                                    .purple.opacity(0.12)
                                                ],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                }
                                .overlay {
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .stroke(.white.opacity(0.20), lineWidth: 1)
                                }
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 28)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var backgroundView: some View {
        ZStack {
            LinearGradient(
                colors: themeColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(.purple.opacity(0.20))
                .frame(width: 280, height: 280)
                .blur(radius: 90)
                .offset(x: 130, y: -260)

            Circle()
                .fill(.cyan.opacity(0.12))
                .frame(width: 260, height: 260)
                .blur(radius: 90)
                .offset(x: -140, y: 180)

            if let image = backgroundImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: backgroundBlur)
                    .opacity(backgroundOpacity)
                    .overlay(Color.black.opacity(0.25))
                    .clipped()
            }

            LinearGradient(
                colors: [
                    .black.opacity(0.08),
                    .black.opacity(0.42),
                    .black.opacity(0.72)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }

    private func glassCard<Content: View>(
        radius: CGFloat = 25,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .padding(16)
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(.white.opacity(0.025 + glassStrength * 0.035))
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [
                                .white.opacity(0.34 * glassStrength),
                                .white.opacity(0.07),
                                .white.opacity(0.17 * glassStrength)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
            .shadow(color: .black.opacity(0.22), radius: 20, y: 9)
    }

    private func loadBackgroundImage() {
        guard !backgroundPath.isEmpty else {
            backgroundImage = nil
            return
        }

        backgroundImage = UIImage(contentsOfFile: backgroundPath)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 9) {
                    Image(systemName: "waveform.path")
                        .font(.system(size: 23, weight: .bold))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.cyan, vyoraAccent, .pink],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )

                    Text("VYORA")
                        .font(.system(size: 29, weight: .black, design: .rounded))
                        .tracking(2.5)
                        .foregroundStyle(.white)
                }

                Text("YOUR MUSIC. YOUR WORLD.")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(2.5)
                    .foregroundStyle(.white.opacity(0.52))
            }

            Spacer()

            Button {
                showingAbout = true
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay {
                        Circle()
                            .stroke(.white.opacity(0.22), lineWidth: 1)
                    }
            }
        }
    }

    private var compactVisualizerCard: some View {
        Button {
            selectedTab = .visualizer
        } label: {
            glassCard(radius: 23) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label(
                            "LIVE VISUALIZER",
                            systemImage: "waveform"
                        )
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.4)
                        .foregroundStyle(.white.opacity(0.78))

                        Spacer()

                        Text("24 EFFECTS")
                            .font(.system(size: 9, weight: .black))
                            .tracking(1)
                            .foregroundStyle(.mint)
                    }

                    HStack(alignment: .center, spacing: 3) {
                        ForEach(Array(audio.levels.enumerated()), id: \.offset) { item in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(
                                    LinearGradient(
                                        colors: [.cyan, vyoraAccent, .pink],
                                        startPoint: .bottom,
                                        endPoint: .top
                                    )
                                )
                                .frame(height: max(4, min(55, 55 * item.element)))
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 58)
                    .animation(.easeOut(duration: 0.12), value: audio.levels)

                    HStack {
                        Text("点击浏览 24 种动态效果")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.52))

                        Spacer()

                        Image(systemName: "arrow.right")
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func nowPlayingCard(availableHeight: CGFloat) -> some View {
        let artworkHeight = min(max(availableHeight * 0.25, 155), 235)

        return glassCard(radius: 30) {
            VStack(spacing: 16) {
                HStack {
                    Text("NOW PLAYING")
                        .font(.system(size: 10, weight: .black))
                        .tracking(2.4)
                        .foregroundStyle(vyoraAccent)

                    Spacer()

                    Circle()
                        .fill(audio.isPlaying ? .mint : .white.opacity(0.35))
                        .frame(width: 7, height: 7)

                    Text(audio.isPlaying ? "PLAYING" : "READY")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(1.2)
                        .foregroundStyle(.white.opacity(0.62))
                }

                ZStack {
                    RoundedRectangle(cornerRadius: 25, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.38, green: 0.24, blue: 0.75),
                                    Color(red: 0.13, green: 0.16, blue: 0.40),
                                    Color(red: 0.06, green: 0.08, blue: 0.20)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )

                    Circle()
                        .fill(.purple.opacity(0.35))
                        .frame(width: 160, height: 160)
                        .blur(radius: 35)

                    Circle()
                        .stroke(.white.opacity(0.13), lineWidth: 1)
                        .padding(24)

                    Circle()
                        .stroke(.white.opacity(0.10), lineWidth: 1)
                        .padding(47)

                    Circle()
                        .stroke(.white.opacity(0.08), lineWidth: 1)
                        .padding(70)

                    VStack(spacing: 12) {
                        Image(systemName: "waveform")
                            .font(.system(size: 58, weight: .ultraLight))
                            .foregroundStyle(.white.opacity(0.92))

                        Image(systemName: "music.note")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(.white.opacity(0.75))
                    }

                    VStack {
                        HStack {
                            Image(systemName: "sparkle")
                            Spacer()
                            Image(systemName: "sparkle")
                        }

                        Spacer()

                        HStack {
                            Image(systemName: "circle.hexagongrid.fill")
                            Spacer()
                            Image(systemName: "circle.hexagongrid.fill")
                        }
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.25))
                    .padding(18)
                }
                .frame(height: artworkHeight)
                .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 25, style: .continuous)
                        .stroke(.white.opacity(0.22), lineWidth: 1)
                }
                .shadow(color: .purple.opacity(0.22), radius: 18, y: 8)

                VStack(spacing: 5) {
                    Text(audio.title)
                        .font(.system(size: 23, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.78)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)

                    Text(audio.isPlaying ? "正在播放" : "准备播放")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.48))
                }

                VStack(spacing: 7) {
                    Slider(
                        value: Binding(
                            get: { audio.currentTime },
                            set: { audio.seek(to: $0) }
                        ),
                        in: 0...max(audio.duration, 0.01)
                    )
                    .tint(vyoraAccent)
                    .disabled(audio.duration <= 0)

                    HStack {
                        Text(audio.formatted(audio.currentTime))

                        Spacer()

                        Text(audio.formatted(audio.duration))
                    }
                    .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.58))
                }
            }
        }
    }

    private var playbackControls: some View {
        HStack(spacing: 0) {
            Spacer()

            Button {
                audio.playPrevious()
            } label: {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(width: 55, height: 58)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay {
                        Circle().stroke(.white.opacity(0.17), lineWidth: 1)
                    }
            }

            Spacer()

            Button {
                audio.stop()
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(.white.opacity(0.72))
                    .frame(width: 48, height: 48)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay {
                        Circle().stroke(.white.opacity(0.15), lineWidth: 1)
                    }
            }

            Spacer()

            Button {
                if audio.isPlaying {
                    audio.pause()
                } else {
                    audio.play()
                }
            } label: {
                Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.white)
                    .offset(x: audio.isPlaying ? 0 : 2)
                    .frame(width: 76, height: 76)
                    .background {
                        Circle()
                            .fill(.ultraThinMaterial)
                            .overlay {
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                Color(red: 0.53, green: 0.37, blue: 1.0).opacity(0.92),
                                                Color(red: 0.72, green: 0.40, blue: 0.92).opacity(0.82),
                                                Color(red: 0.22, green: 0.55, blue: 1.0).opacity(0.70)
                                            ],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                            }
                    }
                    .overlay {
                        Circle()
                            .stroke(.white.opacity(0.48), lineWidth: 1.3)
                    }
                    .shadow(color: .purple.opacity(0.42), radius: 20, y: 8)
            }

            Spacer()

            Button {
                audio.playNext()
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(width: 55, height: 58)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay {
                        Circle().stroke(.white.opacity(0.17), lineWidth: 1)
                    }
            }

            Spacer()
        }
        .padding(.vertical, 2)
        .buttonStyle(.plain)
    }

    private var volumeCard: some View {
        glassCard(radius: 22) {
            VStack(spacing: 9) {
                HStack {
                    Label(
                        "音量",
                        systemImage: "speaker.wave.2.fill"
                    )
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))

                    Spacer()

                    Text("\(Int(audio.volume * 100))%")
                        .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.65))
                }

                Slider(
                    value: Binding(
                        get: { Double(audio.volume) },
                        set: { audio.setVolume(Float($0)) }
                    ),
                    in: 0...1
                )
                .tint(.white.opacity(0.9))
            }
        }
    }

    // MARK: - 可视化

    private var visualizerTab: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    VisualizerCanvas(
                        levels: audio.levels,
                        style: visualizerStyle,
                        sensitivity: visualizerSensitivity,
                        color: visualizerColor
                    )
                    .frame(height: 300)
                    .frame(maxWidth: .infinity)
                    .padding(14)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
                    .overlay {
                        RoundedRectangle(cornerRadius: 24)
                            .stroke(.white.opacity(0.13), lineWidth: 1)
                    }

                    VStack(spacing: 15) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("选择可视化效果")
                                .font(.headline)
                                .foregroundStyle(.white)

                            LazyVGrid(
                                columns: [
                                    GridItem(.flexible()),
                                    GridItem(.flexible())
                                ],
                                spacing: 9
                            ) {
                                ForEach(VisualizerStyle.allCases) { item in
                                    Button {
                                        visualizerStyle = item
                                        savedVisualizerStyle = item.rawValue
                                    } label: {
                                        Text(item.rawValue)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(
                                                visualizerStyle == item
                                                ? .white
                                                : .white.opacity(0.75)
                                            )
                                            .frame(maxWidth: .infinity, minHeight: 43)
                                            .background(
                                                visualizerStyle == item
                                                ? vyoraAccent.opacity(0.55)
                                                : .white.opacity(0.07),
                                                in: RoundedRectangle(cornerRadius: 12)
                                            )
                                            .overlay {
                                                RoundedRectangle(cornerRadius: 12)
                                                    .stroke(
                                                        .white.opacity(visualizerStyle == item ? 0.35 : 0.10),
                                                        lineWidth: 1
                                                    )
                                            }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        ColorPicker(
                            "效果颜色",
                            selection: $visualizerColor,
                            supportsOpacity: false
                        )
                        .foregroundStyle(.white)

                        VStack(spacing: 7) {
                            HStack {
                                Text("灵敏度")
                                    .foregroundStyle(.white)

                                Spacer()

                                Text(String(format: "%.1f", visualizerSensitivity))
                                    .foregroundStyle(.white.opacity(0.7))
                                    .monospacedDigit()
                            }

                            Slider(
                                value: $visualizerSensitivity,
                                in: 0.5...3.0
                            )
                            .tint(visualizerColor)
                        }
                    }
                    .padding(17)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
                    .overlay {
                        RoundedRectangle(cornerRadius: 22)
                            .stroke(.white.opacity(0.12), lineWidth: 1)
                    }
                }
                .padding(16)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .background(Color.black.opacity(0.12))
            .navigationTitle("可视化效果")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: - 均衡器

    private var equalizerTab: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 20) {
                    Toggle(
                        "启用均衡器",
                        isOn: Binding(
                            get: { audio.eqEnabled },
                            set: { audio.setEQEnabled($0) }
                        )
                    )
                    .tint(.purple)
                    .padding(16)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))

                    ForEach(0..<5, id: \.self) { index in
                        VStack(spacing: 10) {
                            HStack {
                                Text(frequencies[index])

                                Spacer()

                                Text("\(Int(eqGains[index])) dB")
                                    .monospacedDigit()
                            }
                            .foregroundStyle(.white)

                            Slider(
                                value: $eqGains[index],
                                in: -12...12,
                                step: 1
                            )
                            .tint(.purple)
                            .onChange(of: eqGains[index]) { value in
                                audio.setEQGain(Float(value), band: index)
                            }
                        }
                        .padding(17)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
                        .overlay {
                            RoundedRectangle(cornerRadius: 18)
                                .stroke(.white.opacity(0.12), lineWidth: 1)
                        }
                    }

                    Text("调整五个频段，打造适合自己的声音。")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(18)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(Color.black.opacity(0.12))
            .navigationTitle("五段均衡器")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: - 导入音乐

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
                    failedFiles.append(
                        "\(url.lastPathComponent)：\(error.localizedDescription)"
                    )
                }
            }

            audio.refreshLibrary()
            isImporting = false

            statusMessage = failedFiles.isEmpty
                ? "成功导入 \(successCount) 首音乐，已保存到 VYORA 音乐库。"
                : """
                  导入完成
                  成功：\(successCount) 首
                  失败：\(failedFiles.count) 首

                  \(failedFiles.joined(separator: "\n"))
                  """

            showingMessage = true
        }
    }

    // MARK: - 设置

    private var settingsView: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    settingsSection("播放模式", icon: "repeat") {
                        Picker("播放模式", selection: $audio.playbackMode) {
                            ForEach(PlaybackMode.allCases) { mode in
                                Label(
                                    mode.rawValue,
                                    systemImage: mode.symbol
                                )
                                .tag(mode)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(.white)

                        Text("顺序播放结束后停止；列表循环会从头继续；随机播放会随机选择下一首。")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.55))
                    }

                    settingsSection("外观主题", icon: "paintpalette") {
                        HStack(spacing: 10) {
                            themeButton("紫夜", colors: [.purple, .indigo, .black])
                            themeButton("海蓝", colors: [.blue, .teal, .black])
                            themeButton("玫瑰", colors: [.pink, .purple, .black])
                            themeButton("纯黑", colors: [.black, .gray, .black])
                        }
                    }

                    settingsSection("自定义背景", icon: "photo") {
                        PhotosPicker(
                            selection: $selectedPhoto,
                            matching: .images
                        ) {
                            Label(
                                "从照片图库选择图片",
                                systemImage: "photo.on.rectangle.angled"
                            )
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(16)
                            .background(
                                vyoraAccent.opacity(0.28),
                                in: RoundedRectangle(cornerRadius: 16)
                            )
                        }
                        .onChange(of: selectedPhoto) { item in
                            guard let item else { return }
                            Task {
                                await saveSelectedPhoto(item)
                            }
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

                        HStack {
                            Text("图片显示强度")
                            Spacer()
                            Text("\(Int(backgroundOpacity * 100))%")
                                .foregroundStyle(.secondary)
                        }

                        Slider(value: $backgroundOpacity, in: 0.05...0.85)
                            .tint(.purple)

                        HStack {
                            Text("背景模糊")
                            Spacer()
                            Text("\(Int(backgroundBlur))")
                                .foregroundStyle(.secondary)
                        }

                        Slider(value: $backgroundBlur, in: 0...24)
                            .tint(.purple)
                    }

                    settingsSection("Liquid Glass", icon: "drop.halffull") {
                        HStack {
                            Text("玻璃质感强度")
                            Spacer()
                            Text("\(Int(glassStrength * 100))%")
                                .foregroundStyle(.secondary)
                        }

                        Slider(value: $glassStrength, in: 0.25...1)
                            .tint(.purple)

                        Text("使用系统材质、透明层和高光描边模拟液态玻璃；兼容 iOS 16 及以上版本。")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.55))
                    }

                    settingsSection("关于", icon: "info.circle") {
                        Button {
                            showingAbout = true
                        } label: {
                            HStack {
                                Text("关于 VYORA")
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .foregroundStyle(.secondary)
                            }
                            .foregroundStyle(.white)
                        }
                    }

                    Button("恢复默认外观") {
                        themeName = "紫夜"
                        backgroundOpacity = 0.42
                        backgroundBlur = 8
                        glassStrength = 0.78
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 5)
                }
                .padding(18)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .background(Color.black.opacity(0.12))
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func settingsSection<Content: View>(
        _ title: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            Label(title, systemImage: icon)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)

            content()
                .foregroundStyle(.white)
        }
        .padding(18)
        .background(
            .ultraThinMaterial,
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(.white.opacity(0.12), lineWidth: 1)
        }
    }

    private func themeButton(_ name: String, colors: [Color]) -> some View {
        Button {
            themeName = name
        } label: {
            VStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 12)
                    .fill(
                        LinearGradient(
                            colors: colors,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(height: 58)
                    .overlay {
                        if themeName == name {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.white)
                                .font(.title3)
                        }
                    }

                Text(name)
                    .font(.caption)
                    .foregroundStyle(.white)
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

            let support = FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            )[0]

            try FileManager.default.createDirectory(
                at: support,
                withIntermediateDirectories: true
            )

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
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.cyan, .purple, .pink],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Text("VYORA")
                    .font(.system(size: 29, weight: .black, design: .rounded))
                    .tracking(3)

                Text("MUSIC PLAYER")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(3)
                    .foregroundStyle(.secondary)

                Text("版本 1.0")
                    .foregroundStyle(.secondary)

                Divider()
                    .padding(.vertical, 8)

                Text("开发者")
                    .foregroundStyle(.secondary)

                Text("PiYao112")
                    .font(.title3.bold())

                Text("YOUR MUSIC. YOUR WORLD.")
                    .font(.caption)
                    .tracking(1.4)
                    .foregroundStyle(.secondary)

                Spacer()
            }
            .padding(.top, 42)
            .frame(maxWidth: .infinity)
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("关于 VYORA")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") {
                        showingAbout = false
                    }
                }
            }
        }
    }
}

// MARK: - 24 Visualizers

struct VisualizerFullScreenView: View {
    @EnvironmentObject private var audio: AudioEngineManager
    @Environment(\.dismiss) private var dismiss

    @AppStorage("VYORA.visualizerStyle")
    private var savedStyle = VisualizerStyle.spectrum.rawValue

    @State private var style: VisualizerStyle = .spectrum
    @State private var sensitivity: Double = 1.5
    @State private var visualColor: Color = .cyan
    @State private var showSettings = true

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.08, green: 0.04, blue: 0.19),
                    .black
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("VYORA VISUALIZER")
                            .font(.system(size: 20, weight: .black))
                            .tracking(1.5)
                            .foregroundStyle(.white)

                        Text(style.rawValue)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.55))
                    }

                    Spacer()

                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 29))
                            .foregroundStyle(.white)
                    }
                }
                .padding(.horizontal)

                Spacer(minLength: 5)

                VisualizerCanvas(
                    levels: audio.levels,
                    style: style,
                    sensitivity: sensitivity,
                    color: visualColor
                )
                .frame(maxWidth: .infinity)
                .frame(height: 300)
                .padding(.horizontal, 16)

                Spacer(minLength: 5)

                if showSettings {
                    VStack(spacing: 13) {
                        Picker("可视化效果", selection: $style) {
                            ForEach(VisualizerStyle.allCases) { item in
                                Text(item.rawValue).tag(item)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(.white)
                        .onChange(of: style) {
                            savedStyle = $0.rawValue
                        }

                        ColorPicker(
                            "效果颜色",
                            selection: $visualColor,
                            supportsOpacity: false
                        )
                        .foregroundStyle(.white)

                        HStack {
                            Text("灵敏度")
                                .foregroundStyle(.white)

                            Slider(
                                value: $sensitivity,
                                in: 0.5...3.0
                            )
                            .tint(visualColor)

                            Text(String(format: "%.1f", sensitivity))
                                .foregroundStyle(.white)
                                .frame(width: 35)
                        }
                    }
                    .padding(16)
                    .background(
                        .ultraThinMaterial,
                        in: RoundedRectangle(cornerRadius: 20)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 20)
                            .stroke(.white.opacity(0.13), lineWidth: 1)
                    }
                    .padding(.horizontal)
                }

                HStack(spacing: 34) {
                    Button {
                        audio.playPrevious()
                    } label: {
                        Image(systemName: "backward.end.fill")
                            .font(.title2)
                            .foregroundStyle(.white)
                    }

                    Button {
                        if audio.isPlaying {
                            audio.pause()
                        } else {
                            audio.play()
                        }
                    } label: {
                        Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 27))
                            .foregroundStyle(.white)
                    }

                    Button {
                        showSettings.toggle()
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.title2)
                            .foregroundStyle(.white)
                    }

                    Button {
                        audio.playNext()
                    } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.title2)
                            .foregroundStyle(.white)
                    }
                }
                .padding(.bottom, 15)
            }
            .padding(.top, 20)
        }
        .onAppear {
            style = VisualizerStyle(rawValue: savedStyle) ?? .spectrum
        }
        .preferredColorScheme(.dark)
    }
}

private struct VisualizerCanvas: View {
    let levels: [CGFloat]
    let style: VisualizerStyle
    let sensitivity: Double
    let color: Color

    var body: some View {
        Canvas { context, size in
            let values = levels.isEmpty
                ? Array(repeating: CGFloat(0.03), count: 32)
                : levels

            let count = values.count
            let midY = size.height / 2
            let scale = CGFloat(sensitivity)

            func value(_ index: Int) -> CGFloat {
                min(1.0, max(0.025, values[index % count] * scale))
            }

            func drawBars(mirrored: Bool, rainbow: Bool, threeD: Bool) {
                let gap: CGFloat = 3
                let barWidth = max(
                    2,
                    (size.width - CGFloat(count - 1) * gap) / CGFloat(count)
                )

                for i in 0..<count {
                    let h = max(
                        4,
                        value(i) * size.height * (mirrored ? 0.42 : 0.82)
                    )

                    let x = CGFloat(i) * (barWidth + gap)

                    let rect = CGRect(
                        x: x,
                        y: mirrored ? midY - h : size.height - h,
                        width: barWidth,
                        height: h
                    )

                    let shade = rainbow
                        ? Color(
                            hue: Double(i) / Double(count),
                            saturation: 0.85,
                            brightness: 1
                        )
                        : color

                    context.fill(
                        Path(roundedRect: rect, cornerRadius: barWidth / 2),
                        with: .color(shade)
                    )

                    if mirrored {
                        let lower = CGRect(
                            x: x,
                            y: midY,
                            width: barWidth,
                            height: h
                        )

                        context.fill(
                            Path(roundedRect: lower, cornerRadius: barWidth / 2),
                            with: .color(shade.opacity(0.48))
                        )
                    }

                    if threeD {
                        var side = Path()
                        side.move(to: CGPoint(x: x + barWidth, y: rect.minY))
                        side.addLine(to: CGPoint(x: x + barWidth + 5, y: rect.minY - 5))
                        side.addLine(to: CGPoint(x: x + barWidth + 5, y: rect.maxY - 5))
                        side.addLine(to: CGPoint(x: x + barWidth, y: rect.maxY))
                        side.closeSubpath()

                        context.fill(side, with: .color(shade.opacity(0.35)))
                    }
                }
            }

            func drawRing(ringCount: Int, radialBars: Bool) {
                let base = min(size.width, size.height) * 0.18

                for ring in 0..<ringCount {
                    let radius = base + CGFloat(ring) * 11

                    var path = Path()
                    path.addEllipse(
                        in: CGRect(
                            x: size.width / 2 - radius,
                            y: size.height / 2 - radius,
                            width: radius * 2,
                            height: radius * 2
                        )
                    )

                    context.stroke(
                        path,
                        with: .color(color.opacity(0.18 + Double(ring) * 0.08)),
                        lineWidth: 1.5
                    )
                }

                for i in 0..<count {
                    let angle = Double(i) / Double(count) * 2 * Double.pi
                    let inner = base
                    let outer = inner + value(i) * (radialBars ? 100 : 65)

                    var path = Path()

                    path.move(
                        to: CGPoint(
                            x: size.width / 2 + cos(angle) * inner,
                            y: size.height / 2 + sin(angle) * inner
                        )
                    )

                    path.addLine(
                        to: CGPoint(
                            x: size.width / 2 + cos(angle) * outer,
                            y: size.height / 2 + sin(angle) * outer
                        )
                    )

                    context.stroke(
                        path,
                        with: .color(color),
                        style: StrokeStyle(
                            lineWidth: radialBars ? 3 : 2,
                            lineCap: .round
                        )
                    )
                }
            }

            func drawWave(
                amplitude: CGFloat,
                phase: CGFloat,
                width: CGFloat,
                mirrored: Bool = false
            ) {
                var path = Path()

                for i in 0..<count {
                    let x = CGFloat(i) / CGFloat(max(1, count - 1)) * size.width

                    let y = midY
                        + sin(CGFloat(i) * 0.32 + phase)
                        * value(i)
                        * amplitude
                        * (mirrored ? 0.65 : 1)

                    if i == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }

                context.stroke(
                    path,
                    with: .color(color),
                    style: StrokeStyle(
                        lineWidth: width,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
            }

            switch style {
            case .spectrum, .neonSpectrum:
                drawBars(mirrored: false, rainbow: false, threeD: false)

            case .circle, .energyRing:
                drawRing(ringCount: style == .circle ? 1 : 4, radialBars: true)

            case .waveform:
                drawWave(
                    amplitude: size.height * 0.44,
                    phase: 0,
                    width: 3
                )
                drawWave(
                    amplitude: size.height * 0.32,
                    phase: 1.4,
                    width: 1.5,
                    mirrored: true
                )

            case .particles, .particleBurst:
                for i in 0..<count {
                    let angle = Double(i) * 2 * Double.pi / Double(count)

                    let distance = style == .particleBurst
                        ? 20 + value(i) * 125
                        : CGFloat((i * 47) % 100) / 100 * size.height

                    let x = size.width / 2 + cos(angle) * distance
                    let y = size.height / 2 + sin(angle) * distance
                    let d = 3 + value(i) * (style == .particleBurst ? 15 : 20)

                    context.fill(
                        Path(ellipseIn: CGRect(x: x, y: y, width: d, height: d)),
                        with: .color(
                            color.opacity(0.45 + Double(value(i)) * 0.5)
                        )
                    )
                }

            case .glowingWave, .liquid, .ribbons:
                drawWave(
                    amplitude: size.height * (style == .liquid ? 0.36 : 0.45),
                    phase: style == .ribbons ? 1.7 : 0,
                    width: style == .ribbons ? 7 : 4
                )

                drawWave(
                    amplitude: size.height * 0.25,
                    phase: 2.2,
                    width: 2,
                    mirrored: true
                )

            case .threeD:
                drawBars(mirrored: false, rainbow: false, threeD: true)

            case .mirror:
                drawBars(mirrored: true, rainbow: false, threeD: false)

            case .radial:
                drawRing(ringCount: 2, radialBars: true)

            case .tunnel:
                for ring in 0..<9 {
                    let radius = CGFloat(ring + 1)
                        * min(size.width, size.height) * 0.055
                        + CGFloat(value(ring * 3)) * 10

                    var path = Path()

                    path.addEllipse(
                        in: CGRect(
                            x: size.width / 2 - radius,
                            y: size.height / 2 - radius,
                            width: radius * 2,
                            height: radius * 2
                        )
                    )

                    context.stroke(
                        path,
                        with: .color(color.opacity(1 - Double(ring) * 0.09)),
                        lineWidth: 2
                    )
                }

            case .rainbow:
                drawBars(mirrored: false, rainbow: true, threeD: false)

            case .concentric:
                drawRing(ringCount: 9, radialBars: false)

            case .lissajous:
                var path = Path()

                for i in 0..<240 {
                    let t = Double(i) / 240 * 2 * Double.pi
                    let index = i % count

                    let x = size.width / 2
                        + sin(t * 3) * size.width * 0.34
                        * (0.65 + Double(value(index)) * 0.35)

                    let y = size.height / 2
                        + sin(t * 4 + 0.7) * size.height * 0.36
                        * (0.65 + Double(value(index)) * 0.35)

                    if i == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }

                context.stroke(
                    path,
                    with: .color(color),
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                )

            case .hud:
                let rect = CGRect(
                    x: 12,
                    y: 12,
                    width: size.width - 24,
                    height: size.height - 24
                )

                context.stroke(
                    Path(roundedRect: rect, cornerRadius: 15),
                    with: .color(color.opacity(0.55)),
                    lineWidth: 1
                )

                drawBars(mirrored: true, rainbow: false, threeD: false)

                for i in 0..<4 {
                    let x = CGFloat(i) * size.width / 4

                    var path = Path()
                    path.move(to: CGPoint(x: x, y: 18))
                    path.addLine(to: CGPoint(x: x, y: 29))

                    context.stroke(path, with: .color(color), lineWidth: 2)
                }

            case .flame:
                for i in 0..<count {
                    let x = CGFloat(i) / CGFloat(count) * size.width
                    let h = value(i) * size.height * 0.8

                    var path = Path()
                    path.move(to: CGPoint(x: x, y: size.height))

                    path.addQuadCurve(
                        to: CGPoint(x: x + 3, y: size.height - h),
                        control: CGPoint(x: x - 12, y: size.height - h * 0.55)
                    )

                    path.addQuadCurve(
                        to: CGPoint(x: x + 8, y: size.height),
                        control: CGPoint(x: x + 18, y: size.height - h * 0.4)
                    )

                    path.closeSubpath()

                    context.fill(
                        path,
                        with: .color(
                            Color.orange.opacity(0.35 + Double(value(i)) * 0.65)
                        )
                    )
                }

            case .bubbles:
                for i in 0..<count {
                    let d = 8 + value(i) * 42

                    let x = CGFloat((i * 71) % 100) / 100 * (size.width - d)
                    let y = CGFloat((i * 37) % 100) / 100 * (size.height - d)

                    let rect = CGRect(x: x, y: y, width: d, height: d)

                    context.stroke(
                        Path(ellipseIn: rect),
                        with: .color(
                            color.opacity(0.35 + Double(value(i)) * 0.6)
                        ),
                        lineWidth: 2
                    )
                }

            case .matrix:
                for i in 0..<count {
                    let x = CGFloat(i) * size.width / CGFloat(count)

                    for row in 0..<8 {
                        let h: CGFloat = 5
                        let y = size.height - CGFloat(row + 1) * 12

                        if CGFloat(row) / 8 < value(i) {
                            context.fill(
                                Path(
                                    roundedRect: CGRect(
                                        x: x,
                                        y: y,
                                        width: 5,
                                        height: h
                                    ),
                                    cornerRadius: 2
                                ),
                                with: .color(
                                    color.opacity(1 - Double(row) * 0.09)
                                )
                            )
                        }
                    }
                }

            case .geometry:
                for i in 0..<count {
                    let radius = 12 + value(i) * 48

                    let center = CGPoint(
                        x: CGFloat(i % 8) * size.width / 7,
                        y: CGFloat(i / 8) * size.height / 3 + 25
                    )

                    var path = Path()

                    for side in 0..<6 {
                        let angle = Double(side) * Double.pi / 3

                        let point = CGPoint(
                            x: center.x + cos(angle) * radius,
                            y: center.y + sin(angle) * radius
                        )

                        if side == 0 {
                            path.move(to: point)
                        } else {
                            path.addLine(to: point)
                        }
                    }

                    path.closeSubpath()

                    context.stroke(
                        path,
                        with: .color(color.opacity(0.75)),
                        lineWidth: 1.5
                    )
                }

            case .galaxy:
                for i in 0..<count {
                    let angle = Double(i) * 0.55
                    let radius = CGFloat(i) * 2.7 + value(i) * 35

                    let x = size.width / 2 + cos(angle) * radius
                    let y = size.height / 2 + sin(angle) * radius
                    let d = 2 + value(i) * 7

                    context.fill(
                        Path(ellipseIn: CGRect(x: x, y: y, width: d, height: d)),
                        with: .color(
                            color.opacity(0.35 + Double(value(i)) * 0.6)
                        )
                    )
                }

            case .cyberGrid:
                for row in 0..<10 {
                    var path = Path()
                    let y = CGFloat(row) * size.height / 9

                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y))

                    context.stroke(
                        path,
                        with: .color(color.opacity(0.22)),
                        lineWidth: 1
                    )
                }

                for col in 0..<16 {
                    var path = Path()
                    let x = CGFloat(col) * size.width / 15

                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: size.height))

                    context.stroke(
                        path,
                        with: .color(color.opacity(0.18)),
                        lineWidth: 1
                    )
                }

                drawWave(
                    amplitude: size.height * 0.4,
                    phase: 0,
                    width: 3
                )
            }
        }
        .animation(.easeOut(duration: 0.12), value: levels)
    }
}

// MARK: - Native document picker

struct AudioDocumentPicker: UIViewControllerRepresentable {
    let onPick: ([URL]) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: [.audio],
            asCopy: true
        )

        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator

        return picker
    }

    func updateUIViewController(
        _ uiViewController: UIDocumentPickerViewController,
        context: Context
    ) { }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onPick: ([URL]) -> Void
        private let onCancel: () -> Void

        init(
            onPick: @escaping ([URL]) -> Void,
            onCancel: @escaping () -> Void
        ) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(
            _ controller: UIDocumentPickerViewController,
            didPickDocumentsAt urls: [URL]
        ) {
            onPick(urls)
        }

        func documentPickerWasCancelled(
            _ controller: UIDocumentPickerViewController
        ) {
            onCancel()
        }
    }
}

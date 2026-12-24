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

private struct VYORAGitHubRelease: Decodable {
    let tag_name: String
    let html_url: String
    let name: String?
    let body: String?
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
    @Namespace private var tabGlassAnimation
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

    @State private var isCheckingForUpdates = false
    @State private var latestReleaseVersion: String?
    @State private var latestReleaseURL: URL?
    @State private var updateMessage = "尚未检查更新"

    private let frequencies = ["60 Hz", "250 Hz", "1 kHz", "4 kHz", "12 kHz"]
    private let repositoryURL = URL(string: "https://github.com/PiYao112/VYORA")!

    private var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    private var themeColors: [Color] {
        switch themeName {
        case "海蓝":
            return [Color(red: 0.025, green: 0.10, blue: 0.20),
                    Color(red: 0.025, green: 0.22, blue: 0.30), .black]
        case "玫瑰":
            return [Color(red: 0.20, green: 0.055, blue: 0.16),
                    Color(red: 0.20, green: 0.035, blue: 0.12), .black]
        case "纯黑":
            return [.black, Color(white: 0.045), .black]
        default:
            return [Color(red: 0.10, green: 0.055, blue: 0.23),
                    Color(red: 0.035, green: 0.055, blue: 0.16), .black]
        }
    }

    var body: some View {
        ZStack {
            backgroundView

            selectedPage
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    floatingTabBar
                }
                .animation(.spring(response: 0.34, dampingFraction: 0.82), value: selectedTab)
        }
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
                        ProgressView().tint(.white).scaleEffect(1.3)
                        Text("正在导入音乐…").font(.headline)
                        Text("请保持 VYORA 在前台")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.65))
                    }
                    .foregroundStyle(.white)
                    .padding(30)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
                }
            }
        }
        .onAppear {
            loadBackgroundImage()
            visualizerStyle = VisualizerStyle(rawValue: savedVisualizerStyle) ?? .spectrum
        }
        .onChange(of: backgroundPath) { _ in loadBackgroundImage() }
        .preferredColorScheme(.dark)
    }

    // MARK: - 播放主页

    @ViewBuilder
    private var selectedPage: some View {
        switch selectedTab {
        case .player:
            playerPage
        case .library:
            MusicLibraryView().environmentObject(audio)
        case .visualizer:
            visualizerTab
        case .equalizer:
            equalizerTab
        case .plugins:
            CodaPluginHostView()
        case .settings:
            settingsView
        }
    }

    // 六项 Liquid Glass 导航：系统材质、分层透明与中性白色高光描边。
    // iOS 26+ 使用原生玻璃效果；iOS 16–25 使用 Ultra Thin Material 兼容呈现。
    @ViewBuilder
    private var floatingTabBar: some View {
        GeometryReader { geo in
            Group {
                if #available(iOS 26.0, *) {
                    GlassEffectContainer(spacing: 10) {
                        tabButtons
                    }
                    .padding(7)
                    .background {
                        Capsule()
                            .fill(.clear)
                            .glassEffect(.regular.interactive(), in: Capsule())
                    }
                    .overlay {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    stops: [
                                        .init(color: .white.opacity(0.13), location: 0),
                                        .init(color: .white.opacity(0.045), location: 0.48),
                                        .init(color: .clear, location: 1)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .allowsHitTesting(false)
                    }
                    .overlay {
                        Capsule()
                            .stroke(
                                LinearGradient(
                                    colors: [
                                        .white.opacity(0.68),
                                        .white.opacity(0.24),
                                        .white.opacity(0.10),
                                        .white.opacity(0.34)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.85
                            )
                            .allowsHitTesting(false)
                    }
                    .overlay(alignment: .top) {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [.white.opacity(0.72), .white.opacity(0.20), .clear],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(height: 1.15)
                            .padding(.horizontal, 27)
                            .padding(.top, 1)
                            .allowsHitTesting(false)
                    }
                } else {
                    tabButtons
                        .padding(7)
                        .background {
                            ZStack {
                                Capsule().fill(.ultraThinMaterial)
                                Capsule().fill(
                                    LinearGradient(
                                        stops: [
                                            .init(color: .white.opacity(0.16), location: 0),
                                            .init(color: .white.opacity(0.055), location: 0.52),
                                            .init(color: .black.opacity(0.10), location: 1)
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                            }
                        }
                        .overlay {
                            Capsule()
                                .stroke(
                                    LinearGradient(
                                        colors: [.white.opacity(0.64), .white.opacity(0.22), .white.opacity(0.12)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 0.9
                                )
                                .allowsHitTesting(false)
                        }
                        .overlay(alignment: .top) {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [.white.opacity(0.70), .white.opacity(0.18), .clear],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(height: 1.2)
                                .padding(.horizontal, 27)
                                .padding(.top, 1)
                                .allowsHitTesting(false)
                        }
                }
            }
            .contentShape(Capsule())
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        let width = max(geo.size.width - 14, 1)
                        let index = min(max(Int((value.location.x - 7) / (width / 6)), 0), 5)
                        let tabs: [VYORATab] = [
                            .player, .library, .visualizer, .equalizer, .plugins, .settings
                        ]
                        if selectedTab != tabs[index] {
                            withAnimation(.interactiveSpring(response: 0.34, dampingFraction: 0.82)) {
                                selectedTab = tabs[index]
                            }
                        }
                    }
            )
            .shadow(color: .black.opacity(0.24), radius: 18, y: 8)
        }
        .frame(height: 66)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
    }

    private var tabButtons: some View {
        HStack(spacing: 1) {
            tabBarItem(.player, "播放", "play.circle.fill")
            tabBarItem(.library, "曲库", "music.note.list")
            tabBarItem(.visualizer, "视觉", "waveform.path")
            tabBarItem(.equalizer, "音效", "slider.horizontal.3")
            tabBarItem(.plugins, "音源", "dot.radiowaves.left.and.right")
            tabBarItem(.settings, "设置", "gearshape.fill")
        }
        .frame(maxWidth: .infinity)
    }

    private func tabBarItem(_ tab: VYORATab, _ title: String, _ icon: String) -> some View {
        let selected = selectedTab == tab

        return Button {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                selectedTab = tab
            }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: selected ? .semibold : .regular))
                Text(title)
                    .font(.system(size: 10, weight: selected ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            // 沿用之前五项导航的文字配色：选中纯白，未选中半透明白。
            .foregroundStyle(selected ? Color.white : Color.white.opacity(0.55))
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background {
                if selected {
                    if #available(iOS 26.0, *) {
                        Capsule()
                            .fill(.clear)
                            .glassEffect(.regular.interactive(), in: Capsule())
                            .overlay {
                                Capsule().stroke(.white.opacity(0.42), lineWidth: 0.75)
                            }
                            .glassEffectID("selected-tab", in: tabGlassAnimation)
                    } else {
                        Capsule()
                            .fill(.ultraThinMaterial)
                            .overlay {
                                Capsule().fill(
                                    LinearGradient(
                                        colors: [.white.opacity(0.22), .white.opacity(0.08), .clear],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                            }
                            .overlay {
                                Capsule().stroke(.white.opacity(0.54), lineWidth: 0.85)
                            }
                            .matchedGeometryEffect(id: "selected-tab-fallback", in: tabGlassAnimation)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private var playerPage: some View {
        GeometryReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(spacing: 19) {
                    playerHeader
                    nowPlayingCard(availableHeight: proxy.size.height)
                    playbackControls
                    quickActionsPanel
                    volumeCard
                    compactVisualizerCard
                }
                .padding(.horizontal, 18)
                .padding(.top, 13)
                .padding(.bottom, 24)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var playerHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: 25, weight: .bold))
                        .foregroundStyle(LinearGradient(colors: [.cyan, vyoraAccent, .pink], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Text("VYORA")
                        .font(.system(size: 28, weight: .black, design: .rounded))
                        .tracking(2.4)
                        .foregroundStyle(.white)
                }
                Text("YOUR MUSIC · YOUR UNIVERSE")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(2.1)
                    .foregroundStyle(.white.opacity(0.48))
            }
            Spacer()
            Button { showingAbout = true } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 45, height: 45)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay { Circle().stroke(.white.opacity(0.22), lineWidth: 1) }
            }
            .buttonStyle(.plain)
        }
    }

    private var quickActionsPanel: some View {
        HStack(spacing: 10) {
            quickAction(title: "导入音乐", subtitle: "本地文件", icon: "plus", tint: .purple) {
                showingImporter = true
            }
            quickAction(title: "在线音乐", subtitle: "音乐源", icon: "globe", tint: .cyan) {
                showingOnlineMusic = true
            }
            quickAction(title: "我的曲库", subtitle: "全部歌曲", icon: "music.note.list", tint: .pink) {
                selectedTab = .library
            }
        }
    }

    private func quickAction(title: String, subtitle: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(tint)
                    .frame(width: 34, height: 34)
                    .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 11))
                Text(title).font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                Text(subtitle).font(.system(size: 9, weight: .medium)).foregroundStyle(.white.opacity(0.48))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 19).stroke(.white.opacity(0.15), lineWidth: 1) }
        }
        .buttonStyle(.plain)
        .disabled(isImporting && title == "导入音乐")
    }

    private func actionButton(
        title: String,
        icon: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 19))
                Text(title).font(.system(size: 16, weight: .bold))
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
                                    colors: [tint.opacity(0.25), .blue.opacity(0.10), .clear],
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

    private var backgroundView: some View {
        ZStack {
            LinearGradient(colors: themeColors, startPoint: .topLeading, endPoint: .bottomTrailing)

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
                colors: [.black.opacity(0.08), .black.opacity(0.42), .black.opacity(0.72)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }

    // 通用液态玻璃卡片：多层材质、彩色折射、边缘高光与内侧亮边。
    // 全部使用 iOS 16 可用的 SwiftUI API。
    private func glassCard<Content: View>(
        radius: CGFloat = 25,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        return content()
            .padding(16)
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)

                    shape.fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(0.16 * glassStrength), location: 0),
                                .init(color: vyoraAccent.opacity(0.075 * glassStrength), location: 0.32),
                                .init(color: Color.blue.opacity(0.045 * glassStrength), location: 0.70),
                                .init(color: Color.black.opacity(0.10), location: 1)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                    // 柔和的局部光斑，模拟环境光在玻璃表面的折射。
                    GeometryReader { proxy in
                        Ellipse()
                            .fill(
                                RadialGradient(
                                    colors: [
                                        Color.white.opacity(0.15 * glassStrength),
                                        vyoraAccent.opacity(0.055 * glassStrength),
                                        .clear
                                    ],
                                    center: .center,
                                    startRadius: 2,
                                    endRadius: max(proxy.size.width, proxy.size.height) * 0.72
                                )
                            )
                            .frame(width: proxy.size.width * 1.15, height: proxy.size.height * 0.9)
                            .offset(x: -proxy.size.width * 0.12, y: -proxy.size.height * 0.34)
                    }
                    .clipShape(shape)
                    .allowsHitTesting(false)
                }
            }
            .overlay {
                shape.stroke(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0.68 * glassStrength), location: 0),
                            .init(color: .white.opacity(0.17), location: 0.28),
                            .init(color: vyoraAccent.opacity(0.24 * glassStrength), location: 0.72),
                            .init(color: .white.opacity(0.10), location: 1)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
                .allowsHitTesting(false)
            }
            .overlay(alignment: .top) {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [
                                .white.opacity(0.52 * glassStrength),
                                .white.opacity(0.12),
                                .clear
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(height: 1.3)
                    .padding(.horizontal, radius * 0.8)
                    .padding(.top, 1)
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.24), radius: 20, y: 9)
            .shadow(color: vyoraAccent.opacity(0.075 * glassStrength), radius: 16, y: 1)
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
                            LinearGradient(colors: [.cyan, vyoraAccent, .pink],
                                           startPoint: .leading, endPoint: .trailing)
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
                    .overlay { Circle().stroke(.white.opacity(0.22), lineWidth: 1) }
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
                        Label("LIVE VISUALIZER", systemImage: "waveform")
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
                                    LinearGradient(colors: [.cyan, vyoraAccent, .pink],
                                                   startPoint: .bottom, endPoint: .top)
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
                        Image(systemName: "arrow.right").foregroundStyle(.white.opacity(0.7))
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func nowPlayingCard(availableHeight: CGFloat) -> some View {
        let discSize = min(max(availableHeight * 0.34, 190), 258)

        return VStack(spacing: 17) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("NOW PLAYING")
                        .font(.system(size: 10, weight: .black))
                        .tracking(2.4)
                        .foregroundStyle(vyoraAccent)
                    Text("沉浸式聆听空间")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.48))
                }
                Spacer()
                HStack(spacing: 6) {
                    Circle().fill(audio.isPlaying ? .mint : .white.opacity(0.35)).frame(width: 7, height: 7)
                    Text(audio.isPlaying ? "LIVE" : "READY")
                        .font(.system(size: 9, weight: .black)).tracking(1.3)
                        .foregroundStyle(.white.opacity(0.7))
                }
                .padding(.horizontal, 11).padding(.vertical, 8)
                .background(.white.opacity(0.07), in: Capsule())
            }

            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [vyoraAccent.opacity(0.42), .blue.opacity(0.18), .clear], center: .center, startRadius: 35, endRadius: discSize * 0.72))
                    .frame(width: discSize * 1.42, height: discSize * 1.42)
                    .blur(radius: 13)
                vinylDisc(size: discSize)
                    .rotationEffect(.degrees(audio.isPlaying ? 360 : 0))
                    .animation(audio.isPlaying ? .linear(duration: 18).repeatForever(autoreverses: false) : .easeOut(duration: 0.35), value: audio.isPlaying)
                Circle()
                    .stroke(LinearGradient(colors: [.white.opacity(0.7), .cyan.opacity(0.18), .purple.opacity(0.5)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                    .frame(width: discSize + 12, height: discSize + 12)
            }
            .frame(maxWidth: .infinity)
            .frame(height: discSize + 20)
            .padding(.vertical, 1)

            VStack(spacing: 6) {
                Text(audio.title.isEmpty ? "还没有播放歌曲" : audio.title)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.78)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                Text(audio.isPlaying ? "正在播放 · VYORA PLAYER" : "选择一首音乐，开启你的声音宇宙")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.48))
                    .lineLimit(1)
            }

            VStack(spacing: 7) {
                Slider(value: Binding(get: { audio.currentTime }, set: { audio.seek(to: $0) }), in: 0...max(audio.duration, 0.01))
                    .tint(vyoraAccent)
                    .disabled(audio.duration <= 0)
                HStack {
                    Text(audio.formatted(audio.currentTime))
                    Spacer()
                    Text(audio.formatted(audio.duration))
                }
                .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white.opacity(0.55))
            }
        }
        .padding(.horizontal, 19)
        .padding(.vertical, 19)
        .background {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .fill(LinearGradient(colors: [vyoraAccent.opacity(0.14), .blue.opacity(0.055), .clear], startPoint: .topLeading, endPoint: .bottomTrailing))
                }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .stroke(LinearGradient(colors: [.white.opacity(0.34), .white.opacity(0.07), vyoraAccent.opacity(0.28)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        }
        .shadow(color: .purple.opacity(0.13), radius: 25, y: 12)
    }

    private func vinylDisc(size: CGFloat) -> some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Color(white: 0.20), Color(white: 0.035), Color(white: 0.13), .black], startPoint: .topLeading, endPoint: .bottomTrailing))
            ForEach(0..<11, id: \.self) { index in
                Circle()
                    .stroke(.white.opacity(index.isMultiple(of: 2) ? 0.105 : 0.045), lineWidth: 0.8)
                    .padding(CGFloat(index) * size * 0.034 + size * 0.035)
            }
            Circle().fill(RadialGradient(colors: [.white.opacity(0.13), .clear], center: .topLeading, startRadius: 2, endRadius: size * 0.75))
            Circle()
                .fill(LinearGradient(colors: [Color(red: 0.60, green: 0.38, blue: 1), Color(red: 0.16, green: 0.54, blue: 0.95), Color(red: 0.92, green: 0.36, blue: 0.77)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: size * 0.37, height: size * 0.37)
                .overlay {
                    VStack(spacing: 3) {
                        Image(systemName: "waveform")
                            .font(.system(size: size * 0.105, weight: .bold))
                        Text("VYORA")
                            .font(.system(size: size * 0.045, weight: .black, design: .rounded))
                            .tracking(1.2)
                    }
                    .foregroundStyle(.white.opacity(0.94))
                }
                .overlay { Circle().stroke(.white.opacity(0.42), lineWidth: 1) }
            Circle().fill(.white.opacity(0.9)).frame(width: 5, height: 5)
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay { Circle().stroke(.white.opacity(0.2), lineWidth: 1) }
        .shadow(color: .black.opacity(0.45), radius: 22, y: 12)
    }

    // 一体式悬浮液态玻璃播放控制栏
    private var playbackControls: some View {
        HStack(spacing: 0) {
            controlButton("backward.end.fill", size: 18) {
                audio.playPrevious()
            }
            Spacer(minLength: 8)
            controlButton("stop.fill", size: 15) {
                audio.stop()
            }
            Spacer(minLength: 8)

            Button {
                if audio.isPlaying { audio.pause() } else { audio.play() }
            } label: {
                Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 27, weight: .bold))
                    .foregroundStyle(.white)
                    .offset(x: audio.isPlaying ? 0 : 2)
                    .frame(width: 66, height: 66)
                    .background {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.58, green: 0.40, blue: 1),
                                        Color(red: 0.75, green: 0.38, blue: 0.91),
                                        Color(red: 0.20, green: 0.56, blue: 1)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay { Circle().fill(.ultraThinMaterial.opacity(0.12)) }
                    }
                    .overlay { Circle().stroke(.white.opacity(0.55), lineWidth: 1.3) }
                    .shadow(color: .purple.opacity(0.48), radius: 18, y: 7)
            }
            .buttonStyle(.plain)

            Spacer(minLength: 8)
            controlButton("forward.end.fill", size: 18) {
                audio.playNext()
            }
        }
        .padding(.horizontal, 19)
        .padding(.vertical, 10)
        .background {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [.white.opacity(0.09), .clear, .purple.opacity(0.10)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
                .overlay { Capsule().stroke(.white.opacity(0.24), lineWidth: 1) }
                .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
        }
        .buttonStyle(.plain)
    }

    private func controlButton(
        _ symbol: String,
        size: CGFloat,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white.opacity(0.88))
                .frame(width: 46, height: 46)
                .background(.white.opacity(0.055), in: Circle())
                .overlay { Circle().stroke(.white.opacity(0.14), lineWidth: 1) }
        }
        .buttonStyle(.plain)
    }

    private var volumeCard: some View {
        glassCard(radius: 22) {
            VStack(spacing: 9) {
                HStack {
                    Label("音量", systemImage: "speaker.wave.2.fill")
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
                                columns: [GridItem(.flexible()), GridItem(.flexible())],
                                spacing: 9
                            ) {
                                ForEach(VisualizerStyle.allCases) { item in
                                    Button {
                                        visualizerStyle = item
                                        savedVisualizerStyle = item.rawValue
                                    } label: {
                                        Text(item.rawValue)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(visualizerStyle == item ? .white : .white.opacity(0.75))
                                            .frame(maxWidth: .infinity, minHeight: 43)
                                            .background(
                                                visualizerStyle == item ? vyoraAccent.opacity(0.55) : .white.opacity(0.07),
                                                in: RoundedRectangle(cornerRadius: 12)
                                            )
                                            .overlay {
                                                RoundedRectangle(cornerRadius: 12)
                                                    .stroke(.white.opacity(visualizerStyle == item ? 0.35 : 0.10), lineWidth: 1)
                                            }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        ColorPicker("效果颜色", selection: $visualizerColor, supportsOpacity: false)
                            .foregroundStyle(.white)

                        VStack(spacing: 7) {
                            HStack {
                                Text("灵敏度").foregroundStyle(.white)
                                Spacer()
                                Text(String(format: "%.1f", visualizerSensitivity))
                                    .foregroundStyle(.white.opacity(0.7))
                                    .monospacedDigit()
                            }
                            Slider(value: $visualizerSensitivity, in: 0.5...3.0)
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
                                Text("\(Int(eqGains[index])) dB").monospacedDigit()
                            }
                            .foregroundStyle(.white)

                            Slider(value: $eqGains[index], in: -12...12, step: 1)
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
                    failedFiles.append("\(url.lastPathComponent)：\(error.localizedDescription)")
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
                                Label(mode.rawValue, systemImage: mode.symbol).tag(mode)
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
                        PhotosPicker(selection: $selectedPhoto, matching: .images) {
                            Label("从照片图库选择图片", systemImage: "photo.on.rectangle.angled")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(16)
                                .background(vyoraAccent.opacity(0.28), in: RoundedRectangle(cornerRadius: 16))
                        }
                        .onChange(of: selectedPhoto) { item in
                            guard let item else { return }
                            Task { await saveSelectedPhoto(item) }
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

                    settingsSection("Liquid Glass", icon: "drop.halffull") {
                        HStack {
                            Text("玻璃质感强度")
                            Spacer()
                            Text("\(Int(glassStrength * 100))%").foregroundStyle(.secondary)
                        }
                        Slider(value: $glassStrength, in: 0.25...1).tint(.purple)
                        Text("使用系统材质、透明层和高光描边呈现液态玻璃效果。")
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
                                Image(systemName: "chevron.right").foregroundStyle(.secondary)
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
            content().foregroundStyle(.white)
        }
        .padding(18)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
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

    // MARK: - 关于与 GitHub 更新

    private var aboutView: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: 76))
                        .foregroundStyle(
                            LinearGradient(colors: [.cyan, .purple, .pink],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
                        )

                    Text("VYORA")
                        .font(.system(size: 29, weight: .black, design: .rounded))
                        .tracking(3)

                    Text("MUSIC PLAYER")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(3)
                        .foregroundStyle(.secondary)

                    Text("版本 \(currentVersion)").foregroundStyle(.secondary)

                    Divider().padding(.vertical, 8)

                    Text("开发者").foregroundStyle(.secondary)
                    Text("PiYao112").font(.title3.bold())
                    Text("YOUR MUSIC. YOUR WORLD.")
                        .font(.caption)
                        .tracking(1.4)
                        .foregroundStyle(.secondary)

                    Button {
                        UIApplication.shared.open(repositoryURL)
                    } label: {
                        Label("GitHub 项目主页", systemImage: "link")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(14)
                            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)

                    VStack(spacing: 10) {
                        HStack {
                            Image(systemName: "arrow.down.circle")
                            Text("检查最新版本")
                                .font(.system(size: 15, weight: .semibold))
                            Spacer()
                            if isCheckingForUpdates {
                                ProgressView().tint(.white)
                            }
                        }

                        Text(updateMessage)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.65))
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Button {
                            Task { await checkForUpdates() }
                        } label: {
                            Text(isCheckingForUpdates ? "正在检查…" : "立即检查更新")
                                .font(.system(size: 14, weight: .bold))
                                .frame(maxWidth: .infinity)
                                .padding(13)
                                .background(vyoraAccent.opacity(0.38), in: RoundedRectangle(cornerRadius: 13))
                        }
                        .disabled(isCheckingForUpdates)

                        if let url = latestReleaseURL {
                            Button {
                                UIApplication.shared.open(url)
                            } label: {
                                Label("打开最新版本下载页面（\(latestReleaseVersion ?? "")）",
                                      systemImage: "arrow.up.right.square")
                                    .font(.system(size: 13, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(12)
                                    .background(.green.opacity(0.18), in: RoundedRectangle(cornerRadius: 13))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
                    .overlay {
                        RoundedRectangle(cornerRadius: 20)
                            .stroke(.white.opacity(0.13), lineWidth: 1)
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 22)
                .padding(.top, 30)
                .padding(.bottom, 30)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("关于 VYORA")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { showingAbout = false }
                }
            }
        }
    }

    @MainActor
    private func checkForUpdates() async {
        guard !isCheckingForUpdates else { return }
        isCheckingForUpdates = true
        latestReleaseURL = nil
        latestReleaseVersion = nil
        updateMessage = "正在连接 GitHub…"

        defer { isCheckingForUpdates = false }

        guard let apiURL = URL(string: "https://api.github.com/repos/PiYao112/VYORA/releases/latest") else {
            updateMessage = "更新地址无效。"
            return
        }

        do {
            var request = URLRequest(url: apiURL)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("VYORA-iOS", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)

            guard let http = response as? HTTPURLResponse else {
                updateMessage = "GitHub 返回了无法识别的响应。"
                return
            }

            if http.statusCode == 404 {
                updateMessage = "仓库目前还没有发布正式 Release。"
                return
            }

            guard (200...299).contains(http.statusCode) else {
                updateMessage = "GitHub 请求失败（HTTP \(http.statusCode)），请稍后重试。"
                return
            }

            let release = try JSONDecoder().decode(VYORAGitHubRelease.self, from: data)
            guard let releaseURL = URL(string: release.html_url) else {
                updateMessage = "已取得版本信息，但下载页面地址无效。"
                return
            }

            let remoteVersion = release.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            latestReleaseVersion = remoteVersion
            latestReleaseURL = releaseURL

            if isVersion(remoteVersion, newerThan: currentVersion) {
                updateMessage = "发现新版本 \(remoteVersion)，当前版本为 \(currentVersion)。"
            } else {
                updateMessage = "当前版本 \(currentVersion) 已是最新 Release（\(remoteVersion)）。"
            }
        } catch {
            updateMessage = "检查失败：\(error.localizedDescription)"
        }
    }

    private func isVersion(_ lhs: String, newerThan rhs: String) -> Bool {
        let left = lhs.split(separator: ".").map { Int($0) ?? 0 }
        let right = rhs.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(left.count, right.count) {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a != b { return a > b }
        }
        return false
    }
}

// MARK: - 24 种动态音频可视化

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
                colors: [Color(red: 0.08, green: 0.04, blue: 0.19), .black],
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
                    Button { dismiss() } label: {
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
                        .onChange(of: style) { savedStyle = $0.rawValue }

                        ColorPicker("效果颜色", selection: $visualColor, supportsOpacity: false)
                            .foregroundStyle(.white)

                        HStack {
                            Text("灵敏度").foregroundStyle(.white)
                            Slider(value: $sensitivity, in: 0.5...3.0).tint(visualColor)
                            Text(String(format: "%.1f", sensitivity))
                                .foregroundStyle(.white)
                                .frame(width: 35)
                        }
                    }
                    .padding(16)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
                    .overlay {
                        RoundedRectangle(cornerRadius: 20)
                            .stroke(.white.opacity(0.13), lineWidth: 1)
                    }
                    .padding(.horizontal)
                }

                HStack(spacing: 34) {
                    Button { audio.playPrevious() } label: {
                        Image(systemName: "backward.end.fill").font(.title2).foregroundStyle(.white)
                    }
                    Button {
                        if audio.isPlaying { audio.pause() } else { audio.play() }
                    } label: {
                        Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 27)).foregroundStyle(.white)
                    }
                    Button { showSettings.toggle() } label: {
                        Image(systemName: "slider.horizontal.3").font(.title2).foregroundStyle(.white)
                    }
                    Button { audio.playNext() } label: {
                        Image(systemName: "forward.end.fill").font(.title2).foregroundStyle(.white)
                    }
                }
                .padding(.bottom, 15)
            }
            .padding(.top, 20)
        }
        .onAppear { style = VisualizerStyle(rawValue: savedStyle) ?? .spectrum }
        .preferredColorScheme(.dark)
    }
}

private struct VisualizerCanvas: View {
    let levels: [CGFloat]
    let style: VisualizerStyle
    let sensitivity: Double
    let color: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { timeline in
            let phase = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let values = levels.isEmpty ? Array(repeating: CGFloat(0.03), count: 32) : levels
                let count = max(values.count, 1)
                let mid = CGPoint(x: size.width / 2, y: size.height / 2)
                let scale = CGFloat(sensitivity)

                func v(_ index: Int) -> CGFloat {
                    min(1, max(0.025, values[index % count] * scale))
                }

                func stroke(_ path: Path, _ shade: Color, _ width: CGFloat = 2) {
                    context.stroke(path, with: .color(shade), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                }

                func bars(mirror: Bool = false, rainbow: Bool = false, depth: Bool = false) {
                    let gap: CGFloat = 3
                    let bw = max(2, (size.width - CGFloat(count - 1) * gap) / CGFloat(count))
                    for i in 0..<count {
                        let h = max(4, v(i) * size.height * (mirror ? 0.40 : 0.82))
                        let x = CGFloat(i) * (bw + gap)
                        let rect = CGRect(x: x, y: mirror ? mid.y - h : size.height - h, width: bw, height: h)
                        let shade = rainbow
                            ? Color(hue: Double(i) / Double(count), saturation: 0.88, brightness: 1)
                            : color
                        context.fill(Path(roundedRect: rect, cornerRadius: bw / 2), with: .color(shade))
                        if mirror {
                            let lower = CGRect(x: x, y: mid.y, width: bw, height: h)
                            context.fill(Path(roundedRect: lower, cornerRadius: bw / 2), with: .color(shade.opacity(0.42)))
                        }
                        if depth {
                            var side = Path()
                            side.move(to: CGPoint(x: rect.maxX, y: rect.minY))
                            side.addLine(to: CGPoint(x: rect.maxX + 5, y: rect.minY - 5))
                            side.addLine(to: CGPoint(x: rect.maxX + 5, y: rect.maxY - 5))
                            side.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                            side.closeSubpath()
                            context.fill(side, with: .color(shade.opacity(0.35)))
                        }
                    }
                }

                func wave(amplitude: CGFloat, offset: Double, width: CGFloat, glow: Bool = false) {
                    var path = Path()
                    for i in 0..<count {
                        let x = CGFloat(i) / CGFloat(max(count - 1, 1)) * size.width
                        let y = mid.y
                            + sin(Double(i) * 0.31 + phase * 2.0 + offset) * Double(v(i)) * Double(amplitude)
                            + cos(Double(i) * 0.12 - phase * 0.8) * 5
                        let point = CGPoint(x: x, y: y)
                        if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    if glow {
                        context.addFilter(.blur(radius: 8))
                        stroke(path, color.opacity(0.35), width + 5)
                        context.addFilter(.blur(radius: 0))
                    }
                    stroke(path, color, width)
                }

                func rings(_ ringCount: Int, radial: Bool) {
                    let base = min(size.width, size.height) * 0.17
                    for ring in 0..<ringCount {
                        let pulse = CGFloat(sin(phase * 1.6 + Double(ring) * 0.55)) * 3
                        let r = base + CGFloat(ring) * 11 + pulse
                        let rect = CGRect(x: mid.x - r, y: mid.y - r, width: r * 2, height: r * 2)
                        stroke(Path(ellipseIn: rect), color.opacity(0.20 + Double(ring) * 0.065), 1.4)
                    }
                    for i in 0..<count {
                        let angle = Double(i) / Double(count) * 2 * .pi + phase * 0.12
                        let inner = base
                        let outer = inner + v(i) * (radial ? 105 : 65)
                        var p = Path()
                        p.move(to: CGPoint(x: mid.x + cos(angle) * inner, y: mid.y + sin(angle) * inner))
                        p.addLine(to: CGPoint(x: mid.x + cos(angle) * outer, y: mid.y + sin(angle) * outer))
                        stroke(p, color.opacity(0.9), radial ? 2.8 : 1.8)
                    }
                }

                switch style {
                case .spectrum:
                    bars()
                case .circle:
                    rings(2, radial: true)
                case .waveform:
                    wave(amplitude: size.height * 0.43, offset: 0, width: 3)
                    wave(amplitude: size.height * 0.25, offset: 2, width: 1.5)
                case .particles:
                    for i in 0..<count {
                        let a = Double(i) * 2 * .pi / Double(count) + phase * 0.25
                        let r = CGFloat((i * 47) % 100) / 100 * size.height * 0.43 + v(i) * 22
                        let d = 3 + v(i) * 12
                        let p = CGPoint(x: mid.x + cos(a) * r, y: mid.y + sin(a) * r)
                        context.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: d, height: d)), with: .color(color.opacity(0.45 + Double(v(i)) * 0.5)))
                    }
                case .neonSpectrum:
                    bars()
                    context.addFilter(.blur(radius: 7))
                    bars()
                case .energyRing:
                    rings(5, radial: true)
                case .glowingWave:
                    wave(amplitude: size.height * 0.43, offset: 0, width: 3.5, glow: true)
                    wave(amplitude: size.height * 0.28, offset: 1.8, width: 1.5)
                case .particleBurst:
                    for i in 0..<count {
                        let a = Double(i) * 2 * .pi / Double(count) + phase * 0.3
                        let r = 18 + v(i) * 125 + CGFloat(sin(phase * 2 + Double(i))) * 5
                        let d = 3 + v(i) * 13
                        let p = CGPoint(x: mid.x + cos(a) * r, y: mid.y + sin(a) * r)
                        context.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: d, height: d)), with: .color(color.opacity(0.8)))
                    }
                case .threeD:
                    bars(depth: true)
                case .mirror:
                    bars(mirror: true)
                case .radial:
                    rings(2, radial: true)
                case .tunnel:
                    for ring in 0..<10 {
                        let z = (Double(ring) + phase.truncatingRemainder(dividingBy: 2)) / 10
                        let r = CGFloat(18 + z * 180)
                        let rect = CGRect(x: mid.x - r, y: mid.y - r, width: r * 2, height: r * 2)
                        stroke(Path(ellipseIn: rect), color.opacity(1 - z * 0.75), 1.5 + CGFloat(1 - z))
                    }
                case .rainbow:
                    bars(rainbow: true)
                case .liquid:
                    wave(amplitude: size.height * 0.38, offset: 0, width: 5, glow: true)
                    wave(amplitude: size.height * 0.25, offset: 2.3, width: 2)
                case .concentric:
                    rings(10, radial: false)
                case .lissajous:
                    var p = Path()
                    for i in 0..<260 {
                        let t = Double(i) / 260 * 2 * .pi
                        let x = mid.x + sin(t * 3 + phase * 0.25) * size.width * 0.34 * (0.7 + Double(v(i)) * 0.3)
                        let y = mid.y + sin(t * 4 + 0.7 + phase * 0.2) * size.height * 0.35 * (0.7 + Double(v(i)) * 0.3)
                        if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
                    }
                    stroke(p, color, 2.5)
                case .hud:
                    let rect = CGRect(x: 12, y: 12, width: size.width - 24, height: size.height - 24)
                    stroke(Path(roundedRect: rect, cornerRadius: 15), color.opacity(0.55), 1)
                    bars(mirror: true)
                    for i in 0..<5 {
                        let x = CGFloat(i) * size.width / 4
                        var p = Path()
                        p.move(to: CGPoint(x: x, y: 18))
                        p.addLine(to: CGPoint(x: x, y: 31 + CGFloat(sin(phase + Double(i))) * 4))
                        stroke(p, color, 2)
                    }
                case .flame:
                    for i in 0..<count {
                        let x = CGFloat(i) / CGFloat(count) * size.width
                        let h = v(i) * size.height * 0.78
                        let flicker = CGFloat(sin(phase * 7 + Double(i) * 1.7)) * 8
                        var p = Path()
                        p.move(to: CGPoint(x: x, y: size.height))
                        p.addQuadCurve(to: CGPoint(x: x + 3, y: size.height - h), control: CGPoint(x: x - 12, y: size.height - h * 0.55 + flicker))
                        p.addQuadCurve(to: CGPoint(x: x + 8, y: size.height), control: CGPoint(x: x + 18, y: size.height - h * 0.4))
                        p.closeSubpath()
                        context.fill(p, with: .color(Color.orange.opacity(0.35 + Double(v(i)) * 0.65)))
                    }
                case .bubbles:
                    for i in 0..<count {
                        let d = 8 + v(i) * 35
                        let x = CGFloat((i * 71) % 100) / 100 * (size.width - d)
                        let travel = CGFloat((phase * (8 + Double(i % 5)) + Double(i * 37)).truncatingRemainder(dividingBy: Double(size.height + 60)))
                        let y = size.height - travel
                        let rect = CGRect(x: x, y: y, width: d, height: d)
                        stroke(Path(ellipseIn: rect), color.opacity(0.35 + Double(v(i)) * 0.6), 1.7)
                    }
                case .matrix:
                    for i in 0..<count {
                        let x = CGFloat(i) * size.width / CGFloat(count)
                        for row in 0..<9 where CGFloat(row) / 9 < v(i) {
                            let y = size.height - CGFloat(row + 1) * 12
                            let rect = CGRect(x: x, y: y, width: 5, height: 5)
                            context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(color.opacity(1 - Double(row) * 0.085)))
                        }
                    }
                case .geometry:
                    for i in 0..<count {
                        let r = 10 + v(i) * 38
                        let center = CGPoint(x: CGFloat(i % 8) * size.width / 7, y: CGFloat(i / 8) * size.height / 3 + 25)
                        var p = Path()
                        for side in 0..<6 {
                            let a = Double(side) * .pi / 3 + phase * 0.15
                            let point = CGPoint(x: center.x + cos(a) * r, y: center.y + sin(a) * r)
                            if side == 0 { p.move(to: point) } else { p.addLine(to: point) }
                        }
                        p.closeSubpath()
                        stroke(p, color.opacity(0.75), 1.4)
                    }
                case .galaxy:
                    for i in 0..<count * 2 {
                        let a = Double(i) * 0.32 + phase * 0.22
                        let r = CGFloat(i) * 1.25 + v(i % count) * 25
                        let d = 2 + v(i % count) * 5
                        let x = mid.x + cos(a) * r
                        let y = mid.y + sin(a) * r
                        context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: d, height: d)), with: .color(color.opacity(0.4 + Double(v(i % count)) * 0.6)))
                    }
                case .ribbons:
                    for line in 0..<5 {
                        wave(amplitude: size.height * (0.13 + CGFloat(line) * 0.055),
                             offset: Double(line) * 0.8, width: 2.2)
                    }
                case .cyberGrid:
                    for row in 0..<10 {
                        let y = CGFloat(row) * size.height / 9
                        var p = Path()
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: size.width, y: y))
                        stroke(p, color.opacity(0.22), 1)
                    }
                    for col in 0..<16 {
                        let x = CGFloat(col) * size.width / 15
                        var p = Path()
                        p.move(to: CGPoint(x: x, y: 0))
                        p.addLine(to: CGPoint(x: x, y: size.height))
                        stroke(p, color.opacity(0.18), 1)
                    }
                    wave(amplitude: size.height * 0.38, offset: 0, width: 3, glow: true)
                }
            }
            .drawingGroup()
        }
    }
}

// MARK: - 原生文件导入器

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

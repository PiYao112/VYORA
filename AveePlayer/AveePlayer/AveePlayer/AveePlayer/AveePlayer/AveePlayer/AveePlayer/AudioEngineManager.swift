
import Foundation
import Combine
import AVFoundation
import Accelerate

@MainActor
final class AudioEngineManager: ObservableObject {
    @Published private(set) var currentURL: URL?
    @Published private(set) var title = "尚未选择音乐"
    @Published private(set) var isPlaying = false
    @Published private(set) var duration: Double = 0
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var levels: [CGFloat] = Array(repeating: 0.04, count: 32)

    @Published var volume: Float = 0.85 {
        didSet {
            engine.mainMixerNode.outputVolume = min(max(volume, 0), 1)
        }
    }

    @Published var eqEnabled = false

    let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let eq = AVAudioUnitEQ(numberOfBands: 5)

    private var audioFile: AVAudioFile?
    private var displayTimer: Timer?
    private var scheduledStart: AVAudioFramePosition = 0

    init() {
        configureSession()
        configureEngine()
    }

    private func configureSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(
                .playback,
                mode: .default,
                options: [.allowAirPlay, .allowBluetoothA2DP]
            )
            try session.setActive(true)
        } catch {
            print("Audio session error: \(error)")
        }
    }

    private func configureEngine() {
        engine.attach(player)
        engine.attach(eq)

        let frequencies: [Float] = [60, 250, 1000, 4000, 12000]

        for (index, band) in eq.bands.enumerated() {
            band.filterType = .parametric
            band.frequency = frequencies[index]
            band.bandwidth = 1.0
            band.gain = 0
            band.bypass = false
        }

        engine.connect(player, to: eq, format: nil)
        engine.connect(eq, to: engine.mainMixerNode, format: nil)
        engine.mainMixerNode.outputVolume = volume
    }

    // 导入外部音乐：兼容 iPhone 文件 App 和 iCloud 文件
    func importAudio(_ url: URL) throws {
        let hasAccess = url.startAccessingSecurityScopedResource()

        defer {
            if hasAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let fileManager = FileManager.default

        let documents = fileManager.urls(
            for: .documentDirectory,
            in: .userDomainMask
        )[0]

        let importDirectory = documents.appendingPathComponent(
            "ImportedAudio",
            isDirectory: true
        )

        try fileManager.createDirectory(
            at: importDirectory,
            withIntermediateDirectories: true
        )

        let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension

        let destination = importDirectory.appendingPathComponent(
            UUID().uuidString + "." + ext
        )

        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var copyError: Error?

        coordinator.coordinate(
            readingItemAt: url,
            options: [],
            error: &coordinationError
        ) { coordinatedURL in
            do {
                try fileManager.copyItem(
                    at: coordinatedURL,
                    to: destination
                )
            } catch {
                copyError = error
            }
        }

        if let coordinationError {
            throw coordinationError
        }

        if let copyError {
            throw copyError
        }

        do {
            try load(destination)
            title = url.deletingPathExtension().lastPathComponent
        } catch {
            try? fileManager.removeItem(at: destination)
            throw error
        }
    }

    // 内置歌曲
    func loadBuiltInSong() throws {
        guard let url = Bundle.main.url(
            forResource: "海阔天空",
            withExtension: "mp3"
        ) else {
            throw NSError(
                domain: "AveePlayer",
                code: 1002,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "找不到内置歌曲，请确认海阔天空.mp3已加入App资源"
                ]
            )
        }

        try load(url)
    }

    // 加载音频
    func load(_ url: URL) throws {
        stop()

        let file = try AVAudioFile(forReading: url)

        guard file.processingFormat.sampleRate > 0 else {
            throw NSError(
                domain: "AveePlayer",
                code: 1001,
                userInfo: [
                    NSLocalizedDescriptionKey: "无法读取音频文件格式"
                ]
            )
        }

        audioFile = file
        currentURL = url
        title = url.deletingPathExtension().lastPathComponent
        duration = Double(file.length) / file.processingFormat.sampleRate
        currentTime = 0
        scheduledStart = 0

        installMeterTap()
    }

    // 音频频谱
    private func installMeterTap() {
        let mixer = engine.mainMixerNode
        mixer.removeTap(onBus: 0)

        let format = mixer.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { return }

        mixer.installTap(
            onBus: 0,
            bufferSize: 1024,
            format: format
        ) { [weak self] buffer, _ in
            guard let channel = buffer.floatChannelData?[0] else {
                return
            }

            let count = Int(buffer.frameLength)
            guard count > 0 else { return }

            var rms: Float = 0
            vDSP_rmsqv(channel, 1, &rms, vDSP_Length(count))

            let peak = min(max(CGFloat(rms) * 5.5, 0.025), 1.0)

            Task { @MainActor in
                guard let self else { return }

                self.levels = self.levels.enumerated().map {
                    index, _ in

                    let wave = CGFloat(
                        (
                            sin(
                                Double(index) * 0.63
                                + Double(self.currentTime) * 8
                            ) + 1
                        ) / 2
                    )

                    return min(
                        1,
                        max(0.025, peak * (0.35 + wave * 0.65))
                    )
                }
            }
        }
    }

    // 播放
    func play() {
        guard let file = audioFile else { return }

        do {
            if !engine.isRunning {
                try engine.start()
            }

            if !player.isPlaying {
                let start = min(scheduledStart, file.length)
                let framesLeft = AVAudioFrameCount(
                    max(0, file.length - start)
                )

                guard framesLeft > 0 else {
                    stop()
                    return
                }

                player.scheduleSegment(
                    file,
                    startingFrame: start,
                    frameCount: framesLeft,
                    at: nil
                ) { [weak self] in
                    Task { @MainActor in
                        guard let self else { return }
                        self.isPlaying = false
                        self.currentTime = self.duration
                        self.displayTimer?.invalidate()
                    }
                }

                player.play()
            }

            isPlaying = true
            startTimer()
        } catch {
            print("Playback error: \(error)")
        }
    }

    // 暂停
    func pause() {
        player.pause()
        isPlaying = false
        displayTimer?.invalidate()
    }

    // 停止
    func stop() {
        player.stop()
        isPlaying = false
        displayTimer?.invalidate()
        scheduledStart = 0
        currentTime = 0
    }

    // 进度调整
    func seek(to seconds: Double) {
        guard let file = audioFile else { return }

        let wasPlaying = isPlaying
        player.stop()

        let safeSeconds = min(max(seconds, 0), duration)
        let frame = AVAudioFramePosition(
            safeSeconds * file.processingFormat.sampleRate
        )

        scheduledStart = min(frame, file.length)
        currentTime = safeSeconds
        isPlaying = false

        if wasPlaying {
            play()
        }
    }

    // 音量
    func setVolume(_ value: Float) {
        volume = min(max(value, 0), 1)
    }

    // 均衡器
    func setEQGain(_ gain: Float, band: Int) {
        guard eq.bands.indices.contains(band) else { return }
        eq.bands[band].gain = gain
    }

    func setEQEnabled(_ enabled: Bool) {
        eqEnabled = enabled
        eq.bypass = !enabled
    }

    // 播放进度计时
    private func startTimer() {
        displayTimer?.invalidate()

        displayTimer = Timer.scheduledTimer(
            withTimeInterval: 0.25,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isPlaying else { return }

                self.currentTime = min(
                    self.duration,
                    self.currentTime + 0.25
                )

                if self.currentTime >= self.duration {
                    self.isPlaying = false
                    self.displayTimer?.invalidate()
                }
            }
        }
    }

    // 时间格式
    func formatted(_ value: Double) -> String {
        guard value.isFinite else { return "00:00" }

        let seconds = max(0, Int(value))
        return String(
            format: "%02d:%02d",
            seconds / 60,
            seconds % 60
        )
    }
}


import Foundation
import SwiftUI
import AVFoundation

// MARK: - 协调复制外部文件
// 在后台线程执行，避免大型音乐文件复制时阻塞界面。

private func copyCoordinatedFile(
    from sourceURL: URL,
    to destinationURL: URL
) throws {

    let fileManager = FileManager.default
    let coordinator = NSFileCoordinator()

    var coordinationError: NSError?
    var copyError: Error?

    coordinator.coordinate(
        readingItemAt: sourceURL,
        options: [],
        error: &coordinationError
    ) { readableURL in

        do {
            try fileManager.copyItem(
                at: readableURL,
                to: destinationURL
            )
        } catch {
            copyError = error
        }
    }

    if let error = coordinationError {
        throw error
    }

    if let error = copyError {
        throw error
    }

    guard fileManager.fileExists(
        atPath: destinationURL.path
    ) else {
        throw NSError(
            domain: "AveePlayer",
            code: 1001,
            userInfo: [
                NSLocalizedDescriptionKey:
                    "音乐文件没有成功复制到 App 沙盒"
            ]
        )
    }
}

@MainActor
final class AudioEngineManager: ObservableObject {

    // MARK: - 音乐状态

    @Published private(set) var currentURL: URL?
    @Published private(set) var title = "尚未选择音乐"
    @Published private(set) var isPlaying = false
    @Published private(set) var duration: Double = 0
    @Published private(set) var currentTime: Double = 0

    @Published var volume: Float = 1.0

    @Published private(set) var levels: [CGFloat] =
        Array(repeating: 0.05, count: 32)

    // MARK: - 均衡器状态

    @Published private(set) var eqEnabled = false

    private let frequencies: [Float] = [
        60, 250, 1000, 4000, 12000
    ]

    private var eqGains: [Float] = [0, 0, 0, 0, 0]

    // MARK: - 音频引擎

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let eqNode = AVAudioUnitEQ(numberOfBands: 5)

    private var audioFile: AVAudioFile?
    private var isScheduled = false

    private var playbackStartDate: Date?
    private var playbackStartOffset: Double = 0

    private var progressTask: Task<Void, Never>?

    // MARK: - 初始化

    init() {

        engine.attach(playerNode)
        engine.attach(eqNode)

        engine.connect(
            playerNode,
            to: eqNode,
            format: nil
        )

        engine.connect(
            eqNode,
            to: engine.mainMixerNode,
            format: nil
        )

        configureEqualizer()
        configureAudioSession()

        engine.mainMixerNode.installTap(
            onBus: 0,
            bufferSize: 1024,
            format: nil
        ) { [weak self] buffer, _ in

            guard let channelData = buffer.floatChannelData else {
                return
            }

            let frameCount = Int(buffer.frameLength)
            let channelCount = Int(buffer.format.channelCount)

            guard frameCount > 0, channelCount > 0 else {
                return
            }

            var bars: [CGFloat] = []

            for index in 0..<32 {

                let start = index * frameCount / 32
                let end = max(
                    start + 1,
                    (index + 1) * frameCount / 32
                )

                var energy: Double = 0
                var count = 0

                for frame in start..<min(end, frameCount) {

                    for channel in 0..<channelCount {

                        let sample = Double(
                            channelData[channel][frame]
                        )

                        energy += sample * sample
                        count += 1
                    }
                }

                let rms = count > 0
                    ? sqrt(energy / Double(count))
                    : 0

                let level = min(
                    1.0,
                    max(0.03, rms * 5.0)
                )

                bars.append(CGFloat(level))
            }

            Task { @MainActor [weak self] in
                self?.levels = bars
            }
        }

        playerNode.volume = volume

        do {
            try engine.start()
        } catch {
            print("Audio Engine Start Error: \(error.localizedDescription)")
        }

        startProgressTimer()
    }

    deinit {
        progressTask?.cancel()
    }

    // MARK: - 音频会话

    private func configureAudioSession() {

        let session = AVAudioSession.sharedInstance()

        do {
            try session.setCategory(
                .playback,
                mode: .default,
                options: []
            )

            try session.setActive(true)

        } catch {
            print("Audio Session Error: \(error.localizedDescription)")
        }
    }

    // MARK: - 启动引擎

    private func ensureEngineRunning() throws {

        if !engine.isRunning {
            try engine.start()
        }
    }

    // MARK: - 等待云盘下载

    private func waitForICloudDownload(_ url: URL) async throws {

        let keys: Set<URLResourceKey> = [
            .isUbiquitousItemKey,
            .ubiquitousItemDownloadingStatusKey
        ]

        let values = try url.resourceValues(forKeys: keys)

        guard values.isUbiquitousItem == true else {
            return
        }

        try FileManager.default.startDownloadingUbiquitousItem(
            at: url
        )

        for _ in 0..<120 {

            try Task.checkCancellation()

            let currentValues = try url.resourceValues(
                forKeys: keys
            )

            if currentValues.ubiquitousItemDownloadingStatus == .current {
                return
            }

            try await Task.sleep(
                nanoseconds: 500_000_000
            )
        }

        throw NSError(
            domain: "AveePlayer",
            code: 1004,
            userInfo: [
                NSLocalizedDescriptionKey:
                    "云盘音乐下载超时，请先在文件 App 中下载音乐后重试"
            ]
        )
    }

    // MARK: - 音乐导入

    func importAudio(_ url: URL) async throws {

        let fileManager = FileManager.default

        // 获取外部文件访问权限
        let hasAccess = url.startAccessingSecurityScopedResource()

        defer {
            if hasAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }

        // 等待 iCloud 文件下载
        try await waitForICloudDownload(url)

        // 创建 App 沙盒音乐目录
        let documentsURL = fileManager.urls(
            for: .documentDirectory,
            in: .userDomainMask
        )[0]

        let musicFolder = documentsURL.appendingPathComponent(
            "ImportedMusic",
            isDirectory: true
        )

        try fileManager.createDirectory(
            at: musicFolder,
            withIntermediateDirectories: true
        )

        let ext = url.pathExtension.isEmpty
            ? "audio"
            : url.pathExtension

        let destinationURL = musicFolder.appendingPathComponent(
            UUID().uuidString + "." + ext
        )

        do {

            // 后台执行协调复制
            // 安全作用域在复制完成之前保持有效

            let sourceURL = url
            let targetURL = destinationURL

            try await Task.detached(
                priority: .userInitiated
            ) {
                try copyCoordinatedFile(
                    from: sourceURL,
                    to: targetURL
                )
            }.value

            // 验证音频文件
            let newAudioFile = try AVAudioFile(
                forReading: destinationURL
            )

            guard newAudioFile.length > 0 else {
                throw NSError(
                    domain: "AveePlayer",
                    code: 1002,
                    userInfo: [
                        NSLocalizedDescriptionKey: "音乐文件为空"
                    ]
                )
            }

            let sampleRate =
                newAudioFile.processingFormat.sampleRate

            guard sampleRate > 0 else {
                throw NSError(
                    domain: "AveePlayer",
                    code: 1003,
                    userInfo: [
                        NSLocalizedDescriptionKey: "音乐采样率无效"
                    ]
                )
            }

            // 停止旧音乐
            playerNode.stop()

            isPlaying = false
            isScheduled = false

            playbackStartDate = nil
            playbackStartOffset = 0
            currentTime = 0

            // 加载新音乐
            audioFile = newAudioFile
            currentURL = destinationURL

            title = url.deletingPathExtension().lastPathComponent

            duration = Double(newAudioFile.length) / sampleRate

            // 启动音频引擎
            try ensureEngineRunning()

            // 准备播放
            scheduleCurrentAudio(from: 0)

        } catch {

            try? fileManager.removeItem(at: destinationURL)

            throw error
        }
    }

    // MARK: - 安排播放

    private func scheduleCurrentAudio(from time: Double) {

        guard let file = audioFile else {
            return
        }

        let sampleRate = file.processingFormat.sampleRate

        guard sampleRate > 0 else {
            return
        }

        let startFrame = AVAudioFramePosition(
            max(0, time) * sampleRate
        )

        let remainingFrames = file.length - startFrame

        guard remainingFrames > 0 else {
            return
        }

        let frameCount = AVAudioFrameCount(
            min(
                remainingFrames,
                Int64(UInt32.max)
            )
        )

        playerNode.stop()

        playerNode.scheduleSegment(
            file,
            startingFrame: startFrame,
            frameCount: frameCount,
            at: nil
        )

        isScheduled = true
    }

    // MARK: - 播放

    func play() {

        guard audioFile != nil else {
            return
        }

        do {
            try ensureEngineRunning()
        } catch {
            print("Engine Start Error: \(error.localizedDescription)")
            return
        }

        if isPlaying {
            return
        }

        if currentTime >= duration {
            currentTime = 0
            playbackStartOffset = 0
            isScheduled = false
        }

        if !isScheduled {
            scheduleCurrentAudio(from: currentTime)
        }

        guard isScheduled else {
            return
        }

        playbackStartOffset = currentTime
        playbackStartDate = Date()

        playerNode.play()

        isPlaying = true
    }

    // MARK: - 暂停

    func pause() {

        guard isPlaying else {
            return
        }

        refreshCurrentTime()

        playerNode.pause()

        playbackStartOffset = currentTime
        playbackStartDate = nil

        isPlaying = false
    }

    // MARK: - 停止

    func stop() {

        playerNode.stop()

        isPlaying = false
        isScheduled = false

        playbackStartDate = nil
        playbackStartOffset = 0

        currentTime = 0

        levels = Array(
            repeating: 0.05,
            count: 32
        )
    }

    // MARK: - 拖动进度

    func seek(to time: Double) {

        guard audioFile != nil else {
            return
        }

        let wasPlaying = isPlaying

        let safeTime = min(
            max(time, 0),
            duration
        )

        playerNode.stop()

        currentTime = safeTime
        playbackStartOffset = safeTime

        playbackStartDate = nil

        isScheduled = false
        isPlaying = false

        if safeTime >= duration {
            return
        }

        scheduleCurrentAudio(from: safeTime)

        if wasPlaying {
            play()
        }
    }

    // MARK: - 当前播放时间

    private func refreshCurrentTime() {

        guard
            isPlaying,
            let startDate = playbackStartDate
        else {
            return
        }

        let elapsed = Date().timeIntervalSince(startDate)

        currentTime = min(
            duration,
            playbackStartOffset + elapsed
        )

        if currentTime >= duration {

            playerNode.stop()

            isPlaying = false
            isScheduled = false

            playbackStartDate = nil
            playbackStartOffset = 0

            currentTime = duration
        }
    }

    // MARK: - 进度定时更新

    private func startProgressTimer() {

        progressTask?.cancel()

        progressTask = Task { @MainActor [weak self] in

            while !Task.isCancelled {

                try? await Task.sleep(
                    nanoseconds: 100_000_000
                )

                guard let self else {
                    break
                }

                self.refreshCurrentTime()
            }
        }
    }

    // MARK: - 音量

    func setVolume(_ value: Float) {

        let safeVolume = min(
            max(value, 0),
            1
        )

        volume = safeVolume
        playerNode.volume = safeVolume
    }

    // MARK: - 均衡器初始化

    private func configureEqualizer() {

        for index in 0..<5 {

            let band = eqNode.bands[index]

            band.filterType = .parametric
            band.frequency = frequencies[index]
            band.bandwidth = 1.0
            band.gain = 0
            band.bypass = false
        }

        eqNode.bypass = true
    }

    // MARK: - 启用均衡器

    func setEQEnabled(_ enabled: Bool) {

        eqEnabled = enabled
        eqNode.bypass = !enabled
    }

    // MARK: - 设置均衡器频段

    func setEQGain(
        _ gain: Float,
        band index: Int
    ) {

        guard (0..<5).contains(index) else {
            return
        }

        let safeGain = min(
            max(gain, -12),
            12
        )

        eqGains[index] = safeGain
        eqNode.bands[index].gain = safeGain
    }

    // MARK: - 时间格式化

    func formatted(_ time: Double) -> String {

        let safeTime = max(0, time)
        let totalSeconds = Int(safeTime)

        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60

        return String(
            format: "%d:%02d",
            minutes,
            seconds
        )
    }
}

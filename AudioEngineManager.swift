import Foundation
import SwiftUI
import AVFoundation
import MediaPlayer
// MARK: - 音乐模型
struct MusicTrack: Identifiable, Hashable {
    let id: String
    let title: String
    let fileURL: URL
    let duration: Double
    init(fileURL: URL, duration: Double) {
        id = fileURL.lastPathComponent
        title = fileURL.deletingPathExtension().lastPathComponent
        self.fileURL = fileURL
        self.duration = duration
    }
}
enum PlaybackMode: String, CaseIterable, Identifiable {
    case sequential = "顺序播放"
    case shuffle = "随机播放"
    case repeatOne = "单曲循环"
    case repeatAll = "列表循环"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .sequential: return "arrow.right"
        case .shuffle: return "shuffle"
        case .repeatOne: return "repeat.1"
        case .repeatAll: return "repeat"
        }
    }
}
// MARK: - 文件复制
private func copyCoordinatedFile(
    from sourceURL: URL,
    to destinationURL: URL
) throws {
    let coordinator = NSFileCoordinator()
    var coordinationError: NSError?
    var copyError: Error?
    coordinator.coordinate(
        readingItemAt: sourceURL,
        options: [],
        error: &coordinationError
    ) { readableURL in
        do {
            try FileManager.default.copyItem(
                at: readableURL,
                to: destinationURL
            )
        } catch {
            copyError = error
        }
    }
    if let error = coordinationError { throw error }
    if let error = copyError { throw error }
    guard FileManager.default.fileExists(atPath: destinationURL.path) else {
        throw NSError(
            domain: "VYORA",
            code: 1001,
            userInfo: [
                NSLocalizedDescriptionKey: "音乐文件没有成功复制到 App 沙盒"
            ]
        )
    }
}
// MARK: - 播放器
@MainActor
final class AudioEngineManager: ObservableObject {
    // MARK: Published 播放状态
    @Published private(set) var currentURL: URL?
    @Published private(set) var title = "尚未选择音乐"
    @Published private(set) var isPlaying = false
    @Published private(set) var duration: Double = 0
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var importedTracks: [MusicTrack] = []
    @Published var volume: Float = 1.0 {
        didSet {
            applyVolume()
        }
    }
    @Published private(set) var levels: [CGFloat] =
        Array(repeating: 0.03, count: 32)
    @Published private(set) var eqEnabled = false
    @Published var playbackMode: PlaybackMode =
        PlaybackMode(
            rawValue: UserDefaults.standard.string(
                forKey: "VYORA.playbackMode"
            ) ?? ""
        ) ?? .sequential {
        didSet {
            UserDefaults.standard.set(
                playbackMode.rawValue,
                forKey: "VYORA.playbackMode"
            )
        }
    }
    // MARK: 播放来源
    private enum PlaybackSource {
        case none
        case local
        case remote
    }
    private var playbackSource: PlaybackSource = .none
    // MARK: 本地音频引擎
    private let frequencies: [Float] = [
        60, 250, 1000, 4000, 12000
    ]
    private var eqGains: [Float] = [0, 0, 0, 0, 0]
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let eqNode = AVAudioUnitEQ(numberOfBands: 5)
    private var audioFile: AVAudioFile?
    private var isScheduled = false
    private var playbackStartDate: Date?
    private var playbackStartOffset: Double = 0
    // MARK: 网络音频播放器
    private var remotePlayer: AVPlayer?
    private var remoteTimeObserver: Any?
    private var remoteEndObserver: NSObjectProtocol?
    private var remoteURL: URL?
    // MARK: 任务和状态
    private var progressTask: Task<Void, Never>?
    private var completionGeneration = 0
    private var isHandlingCompletion = false
    private var musicFolderURL: URL {
        FileManager.default.urls(
            for: .documentDirectory,
            in: .userDomainMask
        )[0].appendingPathComponent(
            "ImportedMusic",
            isDirectory: true
        )
    }
    // MARK: 初始化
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
        installSpectrumMonitor()
        playerNode.volume = volume
        do {
            try engine.start()
        } catch {
            print(
                "VYORA Audio Engine Start Error: \(error.localizedDescription)"
            )
        }
        refreshLibrary()
        if let savedName = UserDefaults.standard.string(
            forKey: "VYORA.lastTrack"
        ),
           let savedTrack = importedTracks.first(
            where: { $0.id == savedName }
           ) {
            try? loadTrack(savedTrack)
        }
        startProgressTimer()
    }
    deinit {
        progressTask?.cancel()
        if let observer = remoteTimeObserver,
           let player = remotePlayer {
            player.removeTimeObserver(observer)
        }
        if let observer = remoteEndObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }
    // MARK: - 频谱监测
    private func installSpectrumMonitor() {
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
                var energy = 0.0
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
                bars.append(
                    CGFloat(
                        min(1.0, max(0.025, rms * 5.0))
                    )
                )
            }
            Task { @MainActor [weak self] in
                self?.levels = bars
            }
        }
    }
    // MARK: - 音乐库
    func refreshLibrary() {
        do {
            try FileManager.default.createDirectory(
                at: musicFolderURL,
                withIntermediateDirectories: true
            )
            let urls = try FileManager.default.contentsOfDirectory(
                at: musicFolderURL,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            )
            importedTracks = urls.compactMap { url in
                guard let file = try? AVAudioFile(forReading: url) else {
                    return nil
                }
                let rate = file.processingFormat.sampleRate
                guard rate > 0, file.length > 0 else {
                    return nil
                }
                return MusicTrack(
                    fileURL: url,
                    duration: Double(file.length) / rate
                )
            }.sorted {
                $0.title.localizedCaseInsensitiveCompare($1.title)
                    == .orderedAscending
            }
        } catch {
            print(
                "VYORA Library Error: \(error.localizedDescription)"
            )
        }
    }
    // MARK: - 导入音乐
    func importAudio(_ url: URL) async throws {
        let fileManager = FileManager.default
        let hasSecurityAccess =
            url.startAccessingSecurityScopedResource()
        defer {
            if hasSecurityAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }
        try await waitForICloudDownload(url)
        try fileManager.createDirectory(
            at: musicFolderURL,
            withIntermediateDirectories: true
        )
        guard fileManager.fileExists(atPath: url.path) else {
            throw NSError(
                domain: "VYORA",
                code: 1006,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "找不到所选音乐文件，请重新选择"
                ]
            )
        }
        let fileExtension = url.pathExtension.isEmpty
            ? "audio"
            : url.pathExtension
        let destinationURL = musicFolderURL
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(fileExtension)
        do {
            do {
                try copyCoordinatedFile(
                    from: url,
                    to: destinationURL
                )
            } catch {
                try? fileManager.removeItem(at: destinationURL)
                do {
                    try fileManager.copyItem(
                        at: url,
                        to: destinationURL
                    )
                } catch {
                    throw NSError(
                        domain: "VYORA",
                        code: 1007,
                        userInfo: [
                            NSLocalizedDescriptionKey:
                                "复制音乐文件失败：\(error.localizedDescription)"
                        ]
                    )
                }
            }
            let importedFile: AVAudioFile
            do {
                importedFile = try AVAudioFile(
                    forReading: destinationURL
                )
            } catch {
                throw NSError(
                    domain: "VYORA",
                    code: 1008,
                    userInfo: [
                        NSLocalizedDescriptionKey:
                            "文件已复制，但 iOS 无法读取该音频格式：\(error.localizedDescription)"
                    ]
                )
            }
            let sampleRate =
                importedFile.processingFormat.sampleRate
            guard importedFile.length > 0, sampleRate > 0 else {
                throw NSError(
                    domain: "VYORA",
                    code: 1002,
                    userInfo: [
                        NSLocalizedDescriptionKey:
                            "音频文件为空或格式无法播放"
                    ]
                )
            }
            refreshLibrary()
            guard let track = importedTracks.first(where: {
                $0.fileURL.standardizedFileURL ==
                    destinationURL.standardizedFileURL
            }) else {
                throw NSError(
                    domain: "VYORA",
                    code: 1003,
                    userInfo: [
                        NSLocalizedDescriptionKey:
                            "歌曲复制成功，但加入音乐库失败"
                    ]
                )
            }
            try loadTrack(track)
        } catch {
            try? fileManager.removeItem(at: destinationURL)
            refreshLibrary()
            throw error
        }
    }
    // MARK: - 加载本地音乐
    func loadTrack(_ track: MusicTrack) throws {
        let file = try AVAudioFile(forReading: track.fileURL)
        let rate = file.processingFormat.sampleRate
        guard rate > 0, file.length > 0 else {
            throw NSError(
                domain: "VYORA",
                code: 1004,
                userInfo: [
                    NSLocalizedDescriptionKey: "无法读取这首音乐"
                ]
            )
        }
        stopRemotePlayback()
        completionGeneration += 1
        isHandlingCompletion = false
        playerNode.stop()
        isPlaying = false
        isScheduled = false
        playbackStartDate = nil
        playbackStartOffset = 0
        currentTime = 0
        audioFile = file
        playbackSource = .local
        remoteURL = nil
        currentURL = track.fileURL
        title = track.title
        duration = Double(file.length) / rate
        UserDefaults.standard.set(
            track.id,
            forKey: "VYORA.lastTrack"
        )
        try ensureEngineRunning()
        scheduleCurrentAudio(from: 0)
        updateNowPlayingInfo()
    }
    func playTrack(_ track: MusicTrack) {
        do {
            try loadTrack(track)
            play()
        } catch {
            print(
                "VYORA Load Track Error: \(error.localizedDescription)"
            )
        }
    }
    // MARK: - 网络音乐入口
    /// QQ 音乐等插件可以通过这个方法把网络歌曲交给 VYORA 主播放器。
    ///
    /// url: 歌曲可播放的 HTTP/HTTPS 音频地址
    /// title: 歌曲名称
    /// duration: 歌曲时长；未知时传 0
    func playRemote(
        url: URL,
        title: String,
        duration: Double = 0
    ) {
        guard
            let scheme = url.scheme?.lowercased(),
            scheme == "http" || scheme == "https"
        else {
            print("VYORA Remote Error: 无效的网络音乐地址")
            return
        }
        completionGeneration += 1
        isHandlingCompletion = false
        playerNode.stop()
        isPlaying = false
        isScheduled = false
        playbackStartDate = nil
        playbackStartOffset = 0
        audioFile = nil
        currentTime = 0
        playbackSource = .remote
        remoteURL = url
        currentURL = url
        self.title = title
        self.duration = max(0, duration)
        stopRemotePlayback()
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        remotePlayer = player
        player.volume = volume
        configureRemoteCompletion(item: item)
        configureRemoteTimeObserver(player: player)
        updateNowPlayingInfo()
        player.play()
        isPlaying = true
        startProgressTimer()
    }
    // MARK: - 网络播放器进度观察
    private func configureRemoteTimeObserver(
        player: AVPlayer
    ) {
        if let observer = remoteTimeObserver {
            player.removeTimeObserver(observer)
            remoteTimeObserver = nil
        }
        let interval = CMTime(
            seconds: 0.25,
            preferredTimescale: 600
        )
        remoteTimeObserver = player.addPeriodicTimeObserver(
            forInterval: interval,
            queue: .main
        ) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let seconds = CMTimeGetSeconds(time)
                if seconds.isFinite {
                    self.currentTime = max(0, seconds)
                }
                if let item = player.currentItem {
                    let itemDuration =
                        CMTimeGetSeconds(item.duration)
                    if itemDuration.isFinite && itemDuration > 0 {
                        self.duration = itemDuration
                    }
                }
                self.updateNowPlayingInfo()
            }
        }
    }
    // MARK: - 网络歌曲播放完成
    private func configureRemoteCompletion(
        item: AVPlayerItem
    ) {
        if let observer = remoteEndObserver {
            NotificationCenter.default.removeObserver(observer)
            remoteEndObserver = nil
        }
        remoteEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard self.playbackSource == .remote else {
                    return
                }
                if self.playbackMode == .repeatOne,
                   let url = self.remoteURL {
                    self.playRemote(
                        url: url,
                        title: self.title,
                        duration: self.duration
                    )
                } else {
                    self.isPlaying = false
                    self.currentTime = self.duration
                    self.updateNowPlayingInfo()
                }
            }
        }
    }
    private func stopRemotePlayback() {
        if let observer = remoteTimeObserver,
           let player = remotePlayer {
            player.removeTimeObserver(observer)
        }
        remoteTimeObserver = nil
        if let observer = remoteEndObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        remoteEndObserver = nil
        remotePlayer?.pause()
        remotePlayer?.replaceCurrentItem(with: nil)
        remotePlayer = nil
    }
    // MARK: - 上一首
    func playPrevious() {
        guard !importedTracks.isEmpty else { return }
        let index = importedTracks.firstIndex(
            where: { $0.fileURL == currentURL }
        ) ?? 0
        let previousIndex = index > 0
            ? index - 1
            : importedTracks.count - 1
        playTrack(importedTracks[previousIndex])
    }
    // MARK: - 下一首
    func playNext() {
        guard !importedTracks.isEmpty else { return }
        let index = importedTracks.firstIndex(
            where: { $0.fileURL == currentURL }
        ) ?? -1
        let nextIndex: Int
        if playbackMode == .shuffle && importedTracks.count > 1 {
            var candidate = Int.random(
                in: 0..<importedTracks.count
            )
            while candidate == index {
                candidate = Int.random(
                    in: 0..<importedTracks.count
                )
            }
            nextIndex = candidate
        } else {
            nextIndex = (index + 1) % importedTracks.count
        }
        playTrack(importedTracks[nextIndex])
    }
    // MARK: - 本地歌曲播放完成
    private func handlePlaybackCompletion(
        generation: Int
    ) {
        guard
            generation == completionGeneration,
            isPlaying,
            !isHandlingCompletion
        else {
            return
        }
        isHandlingCompletion = true
        isPlaying = false
        isScheduled = false
        playbackStartDate = nil
        playbackStartOffset = 0
        currentTime = duration
        guard !importedTracks.isEmpty else {
            isHandlingCompletion = false
            return
        }
        let currentIndex = importedTracks.firstIndex(
            where: { $0.fileURL == currentURL }
        ) ?? -1
        switch playbackMode {
        case .repeatOne:
            if let track = importedTracks.first(
                where: { $0.fileURL == currentURL }
            ) {
                playTrack(track)
            } else {
                isHandlingCompletion = false
            }
        case .sequential:
            let next = currentIndex + 1
            if importedTracks.indices.contains(next) {
                playTrack(importedTracks[next])
            } else {
                isHandlingCompletion = false
                currentTime = duration
            }
        case .shuffle:
            if importedTracks.count > 1 {
                var next = Int.random(
                    in: 0..<importedTracks.count
                )
                while next == currentIndex {
                    next = Int.random(
                        in: 0..<importedTracks.count
                    )
                }
                playTrack(importedTracks[next])
            } else if let track = importedTracks.first {
                playTrack(track)
            } else {
                isHandlingCompletion = false
            }
        case .repeatAll:
            let next =
                (currentIndex + 1) % importedTracks.count
            playTrack(importedTracks[next])
        }
    }
    // MARK: - 删除音乐
    func deleteTrack(_ track: MusicTrack) {
        if currentURL == track.fileURL {
            stop()
            currentURL = nil
            audioFile = nil
            title = "尚未选择音乐"
            duration = 0
            UserDefaults.standard.removeObject(
                forKey: "VYORA.lastTrack"
            )
        }
        do {
            try FileManager.default.removeItem(at: track.fileURL)
            refreshLibrary()
        } catch {
            print(
                "VYORA Delete Track Error: \(error.localizedDescription)"
            )
        }
    }
    // MARK: - iCloud 下载
    private func waitForICloudDownload(
        _ url: URL
    ) async throws {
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
            domain: "VYORA",
            code: 1005,
            userInfo: [
                NSLocalizedDescriptionKey:
                    "云盘音乐下载超时，请先在文件 App 中下载音乐后重试"
            ]
        )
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
            print(
                "VYORA Audio Session Error: \(error.localizedDescription)"
            )
        }
    }
    // MARK: - 本地引擎
    private func ensureEngineRunning() throws {
        if !engine.isRunning {
            try engine.start()
        }
    }
    private func scheduleCurrentAudio(from time: Double) {
        guard let file = audioFile else { return }
        let sampleRate = file.processingFormat.sampleRate
        guard sampleRate > 0 else { return }
        let startFrame = AVAudioFramePosition(
            max(0, time) * sampleRate
        )
        let remainingFrames = file.length - startFrame
        guard remainingFrames > 0 else { return }
        let frameCount = AVAudioFrameCount(
            min(remainingFrames, Int64(UInt32.max))
        )
        completionGeneration += 1
        let generation = completionGeneration
        playerNode.stop()
        playerNode.scheduleSegment(
            file,
            startingFrame: startFrame,
            frameCount: frameCount,
            at: nil,
            completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handlePlaybackCompletion(
                    generation: generation
                )
            }
        }
        isScheduled = true
    }
    // MARK: - 播放
    func play() {
        switch playbackSource {
        case .remote:
            guard let remotePlayer else { return }
            remotePlayer.play()
            isPlaying = true
            updateNowPlayingInfo()
            return
        case .local:
            guard audioFile != nil else { return }
        case .none:
            return
        }
        do {
            try ensureEngineRunning()
        } catch {
            print(
                "VYORA Engine Start Error: \(error.localizedDescription)"
            )
            return
        }
        guard !isPlaying else { return }
        if currentTime >= duration {
            currentTime = 0
            playbackStartOffset = 0
            isScheduled = false
        }
        if !isScheduled {
            scheduleCurrentAudio(from: currentTime)
        }
        guard isScheduled else { return }
        isHandlingCompletion = false
        playbackStartOffset = currentTime
        playbackStartDate = Date()
        playerNode.play()
        isPlaying = true
        updateNowPlayingInfo()
    }
    // MARK: - 暂停
    func pause() {
        guard isPlaying else { return }
        if playbackSource == .remote {
            remotePlayer?.pause()
            isPlaying = false
            updateNowPlayingInfo()
            return
        }
        refreshCurrentTime()
        playerNode.pause()
        playbackStartOffset = currentTime
        playbackStartDate = nil
        isPlaying = false
        updateNowPlayingInfo()
    }
    // MARK: - 停止
    func stop() {
        completionGeneration += 1
        playerNode.stop()
        stopRemotePlayback()
        isPlaying = false
        isScheduled = false
        playbackStartDate = nil
        playbackStartOffset = 0
        currentTime = 0
        isHandlingCompletion = false
        playbackSource = .none
        remoteURL = nil
        levels = Array(
            repeating: 0.025,
            count: 32
        )
        updateNowPlayingInfo()
    }
    // MARK: - 进度跳转
    func seek(to time: Double) {
        let safeTime = max(0, min(time, duration))
        if playbackSource == .remote {
            guard let player = remotePlayer else { return }
            let wasPlaying = isPlaying
            let target = CMTime(
                seconds: safeTime,
                preferredTimescale: 600
            )
            player.seek(
                to: target,
                toleranceBefore: .zero,
                toleranceAfter: .zero
            ) { [weak self] finished in
                Task { @MainActor [weak self] in
                    guard let self, finished else { return }
                    self.currentTime = safeTime
                    if wasPlaying {
                        player.play()
                        self.isPlaying = true
                    }
                    self.updateNowPlayingInfo()
                }
            }
            return
        }
        guard audioFile != nil else { return }
        let wasPlaying = isPlaying
        completionGeneration += 1
        playerNode.stop()
        currentTime = safeTime
        playbackStartOffset = safeTime
        playbackStartDate = nil
        isScheduled = false
        isPlaying = false
        isHandlingCompletion = false
        if safeTime >= duration {
            return
        }
        scheduleCurrentAudio(from: safeTime)
        if wasPlaying {
            play()
        }
    }
    // MARK: - 进度刷新
    private func refreshCurrentTime() {
        if playbackSource == .remote {
            guard let player = remotePlayer else { return }
            let seconds = CMTimeGetSeconds(
                player.currentTime()
            )
            if seconds.isFinite {
                currentTime = max(0, seconds)
            }
            if let item = player.currentItem {
                let itemDuration = CMTimeGetSeconds(
                    item.duration
                )
                if itemDuration.isFinite && itemDuration > 0 {
                    duration = itemDuration
                }
            }
            return
        }
        guard
            playbackSource == .local,
            isPlaying,
            let startDate = playbackStartDate
        else {
            return
        }
        currentTime = min(
            duration,
            playbackStartOffset +
                Date().timeIntervalSince(startDate)
        )
    }
    private func startProgressTimer() {
        progressTask?.cancel()
        progressTask = Task {
            @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(
                    nanoseconds: 100_000_000
                )
                guard let self else { break }
                self.refreshCurrentTime()
            }
        }
    }
    // MARK: - 音量
    func setVolume(_ value: Float) {
        volume = min(max(value, 0), 1)
        applyVolume()
    }
    private func applyVolume() {
        playerNode.volume = volume
        remotePlayer?.volume = volume
    }
    // MARK: - 均衡器
    private func configureEqualizer() {
        for index in 0..<5 {
            let band = eqNode.bands[index]
            band.filterType = .parametric
            band.frequency = frequencies[index]
            band.bandwidth = 1
            band.gain = 0
            band.bypass = false
        }
        eqNode.bypass = true
    }
    func setEQEnabled(_ enabled: Bool) {
        eqEnabled = enabled
        eqNode.bypass = !enabled
    }
    func setEQGain(
        _ gain: Float,
        band index: Int
    ) {
        guard (0..<5).contains(index) else { return }
        let safeGain = min(max(gain, -12), 12)
        eqGains[index] = safeGain
        eqNode.bands[index].gain = safeGain
    }
    // MARK: - 锁屏与控制中心信息
    private func updateNowPlayingInfo() {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate:
                isPlaying ? 1.0 : 0.0
        ]
        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
    // MARK: - 时间格式
    func formatted(_ time: Double) -> String {
        let seconds = Int(max(0, time))
        return String(
            format: "%d:%02d",
            seconds / 60,
            seconds % 60
        )
    }
}

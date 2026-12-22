import Foundation
import SwiftUI
import AVFoundation
import MediaPlayer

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

private func copyCoordinatedFile(from sourceURL: URL, to destinationURL: URL) throws {
    let coordinator = NSFileCoordinator()
    var coordinationError: NSError?
    var copyError: Error?

    coordinator.coordinate(readingItemAt: sourceURL, options: [], error: &coordinationError) { readableURL in
        do {
            try FileManager.default.copyItem(at: readableURL, to: destinationURL)
        } catch {
            copyError = error
        }
    }

    if let error = coordinationError { throw error }
    if let error = copyError { throw error }

    guard FileManager.default.fileExists(atPath: destinationURL.path) else {
        throw NSError(domain: "VYORA", code: 1001,
                      userInfo: [NSLocalizedDescriptionKey: "音乐文件没有成功复制到 App 沙盒"])
    }
}

@MainActor
final class AudioEngineManager: ObservableObject {
    @Published private(set) var currentURL: URL?
    @Published private(set) var title = "尚未选择音乐"
    @Published private(set) var isPlaying = false
    @Published private(set) var duration: Double = 0
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var importedTracks: [MusicTrack] = []
    @Published var volume: Float = 1.0
    @Published private(set) var levels: [CGFloat] = Array(repeating: 0.03, count: 32)
    @Published private(set) var eqEnabled = false
    @Published var playbackMode: PlaybackMode = PlaybackMode(rawValue: UserDefaults.standard.string(forKey: "VYORA.playbackMode") ?? "") ?? .sequential {
        didSet { UserDefaults.standard.set(playbackMode.rawValue, forKey: "VYORA.playbackMode") }
    }

    private let frequencies: [Float] = [60, 250, 1000, 4000, 12000]
    private var eqGains: [Float] = [0, 0, 0, 0, 0]
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let eqNode = AVAudioUnitEQ(numberOfBands: 5)
    private var audioFile: AVAudioFile?
    private var isScheduled = false
    private var playbackStartDate: Date?
    private var playbackStartOffset: Double = 0
    private var progressTask: Task<Void, Never>?
    private var completionGeneration = 0
    private var isHandlingCompletion = false
    private var shouldResumeAfterInterruption = false
    private var lastNowPlayingUpdate = Date.distantPast

    private var musicFolderURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ImportedMusic", isDirectory: true)
    }

    init() {
        engine.attach(playerNode)
        engine.attach(eqNode)
        engine.connect(playerNode, to: eqNode, format: nil)
        engine.connect(eqNode, to: engine.mainMixerNode, format: nil)
        configureEqualizer()
        configureAudioSession()
        configureLockScreenControls()
        observeAudioInterruptions()

        engine.mainMixerNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
            guard let channelData = buffer.floatChannelData else { return }
            let frameCount = Int(buffer.frameLength)
            let channelCount = Int(buffer.format.channelCount)
            guard frameCount > 0, channelCount > 0 else { return }

            var bars: [CGFloat] = []
            for index in 0..<32 {
                let start = index * frameCount / 32
                let end = max(start + 1, (index + 1) * frameCount / 32)
                var energy = 0.0
                var count = 0
                for frame in start..<min(end, frameCount) {
                    for channel in 0..<channelCount {
                        let sample = Double(channelData[channel][frame])
                        energy += sample * sample
                        count += 1
                    }
                }
                let rms = count > 0 ? sqrt(energy / Double(count)) : 0
                bars.append(CGFloat(min(1.0, max(0.025, rms * 5.0))))
            }
            Task { @MainActor [weak self] in self?.levels = bars }
        }

        playerNode.volume = volume
        do { try engine.start() }
        catch { print("VYORA Audio Engine Start Error: \(error.localizedDescription)") }

        refreshLibrary()
        if let savedName = UserDefaults.standard.string(forKey: "VYORA.lastTrack"),
           let savedTrack = importedTracks.first(where: { $0.id == savedName }) {
            try? loadTrack(savedTrack)
        }
        startProgressTimer()
    }

    deinit { progressTask?.cancel() }

    // MARK: Music Library
    func refreshLibrary() {
        do {
            try FileManager.default.createDirectory(at: musicFolderURL, withIntermediateDirectories: true)
            let urls = try FileManager.default.contentsOfDirectory(
                at: musicFolderURL,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            )
            importedTracks = urls.compactMap { url in
                guard let file = try? AVAudioFile(forReading: url) else { return nil }
                let rate = file.processingFormat.sampleRate
                guard rate > 0, file.length > 0 else { return nil }
                return MusicTrack(fileURL: url, duration: Double(file.length) / rate)
            }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        } catch {
            print("VYORA Library Error: \(error.localizedDescription)")
        }
    }

    // MARK: Import Audio
    func importAudio(_ url: URL) async throws {
        let fileManager = FileManager.default
        let hasSecurityAccess = url.startAccessingSecurityScopedResource()
        defer { if hasSecurityAccess { url.stopAccessingSecurityScopedResource() } }

        try await waitForICloudDownload(url)
        try fileManager.createDirectory(at: musicFolderURL, withIntermediateDirectories: true)

        guard fileManager.fileExists(atPath: url.path) else {
            throw NSError(domain: "VYORA", code: 1006,
                          userInfo: [NSLocalizedDescriptionKey: "找不到所选音乐文件，请重新选择"])
        }

        let fileExtension = url.pathExtension.isEmpty ? "audio" : url.pathExtension
        let destinationURL = musicFolderURL.appendingPathComponent(UUID().uuidString).appendingPathExtension(fileExtension)

        do {
            do {
                try copyCoordinatedFile(from: url, to: destinationURL)
            } catch {
                try? fileManager.removeItem(at: destinationURL)
                do {
                    try fileManager.copyItem(at: url, to: destinationURL)
                } catch {
                    throw NSError(domain: "VYORA", code: 1007,
                                  userInfo: [NSLocalizedDescriptionKey: "复制音乐文件失败：\(error.localizedDescription)"])
                }
            }

            let importedFile: AVAudioFile
            do { importedFile = try AVAudioFile(forReading: destinationURL) }
            catch {
                throw NSError(domain: "VYORA", code: 1008,
                              userInfo: [NSLocalizedDescriptionKey: "文件已复制，但 iOS 无法读取该音频格式：\(error.localizedDescription)"])
            }

            let sampleRate = importedFile.processingFormat.sampleRate
            guard importedFile.length > 0, sampleRate > 0 else {
                throw NSError(domain: "VYORA", code: 1002,
                              userInfo: [NSLocalizedDescriptionKey: "音频文件为空或格式无法播放"])
            }

            refreshLibrary()
            guard let track = importedTracks.first(where: {
                $0.fileURL.standardizedFileURL == destinationURL.standardizedFileURL
            }) else {
                throw NSError(domain: "VYORA", code: 1003,
                              userInfo: [NSLocalizedDescriptionKey: "歌曲复制成功，但加入音乐库失败"])
            }
            try loadTrack(track)
        } catch {
            try? fileManager.removeItem(at: destinationURL)
            refreshLibrary()
            throw error
        }
    }

    // MARK: Playback
    func loadTrack(_ track: MusicTrack) throws {
        let file = try AVAudioFile(forReading: track.fileURL)
        let rate = file.processingFormat.sampleRate
        guard rate > 0, file.length > 0 else {
            throw NSError(domain: "VYORA", code: 1004,
                          userInfo: [NSLocalizedDescriptionKey: "无法读取这首音乐"])
        }

        completionGeneration += 1
        isHandlingCompletion = false
        playerNode.stop()
        isPlaying = false
        isScheduled = false
        playbackStartDate = nil
        playbackStartOffset = 0
        currentTime = 0
        audioFile = file
        currentURL = track.fileURL
        title = track.title
        duration = Double(file.length) / rate
        UserDefaults.standard.set(track.id, forKey: "VYORA.lastTrack")
        updateNowPlayingInfo()

        try ensureEngineRunning()
        scheduleCurrentAudio(from: 0)
    }

    func playTrack(_ track: MusicTrack) {
        do { try loadTrack(track); play() }
        catch { print("VYORA Load Track Error: \(error.localizedDescription)") }
    }

    func playPrevious() {
        guard !importedTracks.isEmpty else { return }
        let index = importedTracks.firstIndex(where: { $0.fileURL == currentURL }) ?? 0
        let previousIndex = index > 0 ? index - 1 : importedTracks.count - 1
        playTrack(importedTracks[previousIndex])
    }

    func playNext() {
        guard !importedTracks.isEmpty else { return }
        let index = importedTracks.firstIndex(where: { $0.fileURL == currentURL }) ?? -1
        let nextIndex: Int
        if playbackMode == .shuffle && importedTracks.count > 1 {
            var candidate = Int.random(in: 0..<importedTracks.count)
            while candidate == index { candidate = Int.random(in: 0..<importedTracks.count) }
            nextIndex = candidate
        } else {
            nextIndex = (index + 1) % importedTracks.count
        }
        playTrack(importedTracks[nextIndex])
    }

    private func handlePlaybackCompletion(generation: Int) {
        guard generation == completionGeneration, isPlaying, !isHandlingCompletion else { return }
        isHandlingCompletion = true
        isPlaying = false
        isScheduled = false
        playbackStartDate = nil
        playbackStartOffset = 0
        currentTime = duration

        guard !importedTracks.isEmpty else { isHandlingCompletion = false; return }
        let currentIndex = importedTracks.firstIndex(where: { $0.fileURL == currentURL }) ?? -1

        switch playbackMode {
        case .repeatOne:
            if let track = importedTracks.first(where: { $0.fileURL == currentURL }) {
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
                var next = Int.random(in: 0..<importedTracks.count)
                while next == currentIndex { next = Int.random(in: 0..<importedTracks.count) }
                playTrack(importedTracks[next])
            } else if let track = importedTracks.first {
                playTrack(track)
            } else {
                isHandlingCompletion = false
            }
        case .repeatAll:
            let next = (currentIndex + 1) % importedTracks.count
            playTrack(importedTracks[next])
        }
    }

    func deleteTrack(_ track: MusicTrack) {
        if currentURL == track.fileURL {
            stop()
            currentURL = nil
            audioFile = nil
            title = "尚未选择音乐"
            duration = 0
            UserDefaults.standard.removeObject(forKey: "VYORA.lastTrack")
        }
        do { try FileManager.default.removeItem(at: track.fileURL); refreshLibrary() }
        catch { print("VYORA Delete Track Error: \(error.localizedDescription)") }
    }

    // MARK: iCloud
    private func waitForICloudDownload(_ url: URL) async throws {
        let keys: Set<URLResourceKey> = [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]
        let values = try url.resourceValues(forKeys: keys)
        guard values.isUbiquitousItem == true else { return }
        try FileManager.default.startDownloadingUbiquitousItem(at: url)
        for _ in 0..<120 {
            try Task.checkCancellation()
            let currentValues = try url.resourceValues(forKeys: keys)
            if currentValues.ubiquitousItemDownloadingStatus == .current { return }
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        throw NSError(domain: "VYORA", code: 1005,
                      userInfo: [NSLocalizedDescriptionKey: "云盘音乐下载超时，请先在文件 App 中下载音乐后重试"])
    }

    // MARK: Audio Engine
    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do { try session.setCategory(.playback, mode: .default, options: []); try session.setActive(true) }
        catch { print("VYORA Audio Session Error: \(error.localizedDescription)") }
    }

    // MARK: Lock Screen / Remote Controls
    private func configureLockScreenControls() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.changePlaybackPositionCommand.isEnabled = true

        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.play() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isPlaying ? self.pause() : self.play()
            }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playNext() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playPrevious() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: event.positionTime) }
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        lastNowPlayingUpdate = Date()
        guard currentURL != nil else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0
        ]

        if let url = currentURL {
            let asset = AVURLAsset(url: url)
            for item in asset.commonMetadata {
                guard let key = item.commonKey?.rawValue else { continue }
                if key == AVMetadataKey.commonKeyArtist.rawValue, let artist = item.stringValue {
                    info[MPMediaItemPropertyArtist] = artist
                } else if key == AVMetadataKey.commonKeyAlbumName.rawValue, let album = item.stringValue {
                    info[MPMediaItemPropertyAlbumTitle] = album
                } else if key == AVMetadataKey.commonKeyArtwork.rawValue, let data = item.dataValue,
                          let image = UIImage(data: data) {
                    info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                }
            }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func observeAudioInterruptions() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let rawValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: rawValue) else { return }
            Task { @MainActor in
                guard let self else { return }
                switch type {
                case .began:
                    self.shouldResumeAfterInterruption = self.isPlaying
                    if self.isPlaying { self.pause() }
                case .ended:
                    let optionsRaw = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                    let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
                    if self.shouldResumeAfterInterruption && options.contains(.shouldResume) {
                        try? self.ensureEngineRunning()
                        self.play()
                    }
                    self.shouldResumeAfterInterruption = false
                @unknown default:
                    self.shouldResumeAfterInterruption = false
                }
            }
        }
    }

    private func ensureEngineRunning() throws {
        if !engine.isRunning { try engine.start() }
    }

    private func scheduleCurrentAudio(from time: Double) {
        guard let file = audioFile else { return }
        let sampleRate = file.processingFormat.sampleRate
        guard sampleRate > 0 else { return }
        let startFrame = AVAudioFramePosition(max(0, time) * sampleRate)
        let remainingFrames = file.length - startFrame
        guard remainingFrames > 0 else { return }
        let frameCount = AVAudioFrameCount(min(remainingFrames, Int64(UInt32.max)))

        completionGeneration += 1
        let generation = completionGeneration
        playerNode.stop()
        playerNode.scheduleSegment(file, startingFrame: startFrame, frameCount: frameCount, at: nil,
                                   completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handlePlaybackCompletion(generation: generation)
            }
        }
        isScheduled = true
    }

    func play() {
        guard audioFile != nil else { return }
        do { try ensureEngineRunning() }
        catch { print("VYORA Engine Start Error: \(error.localizedDescription)"); return }
        guard !isPlaying else { return }

        if currentTime >= duration {
            currentTime = 0
            playbackStartOffset = 0
            isScheduled = false
        }
        if !isScheduled { scheduleCurrentAudio(from: currentTime) }
        guard isScheduled else { return }

        isHandlingCompletion = false
        playbackStartOffset = currentTime
        playbackStartDate = Date()
        playerNode.play()
        isPlaying = true
        updateNowPlayingInfo()
    }

    func pause() {
        guard isPlaying else { return }
        refreshCurrentTime()
        playerNode.pause()
        playbackStartOffset = currentTime
        playbackStartDate = nil
        isPlaying = false
        updateNowPlayingInfo()
    }

    func stop() {
        completionGeneration += 1
        playerNode.stop()
        isPlaying = false
        isScheduled = false
        playbackStartDate = nil
        playbackStartOffset = 0
        currentTime = 0
        isHandlingCompletion = false
        levels = Array(repeating: 0.025, count: 32)
        updateNowPlayingInfo()
    }

    func seek(to time: Double) {
        guard audioFile != nil else { return }
        let wasPlaying = isPlaying
        let safeTime = min(max(time, 0), duration)
        completionGeneration += 1
        playerNode.stop()
        currentTime = safeTime
        playbackStartOffset = safeTime
        playbackStartDate = nil
        isScheduled = false
        isPlaying = false
        isHandlingCompletion = false
        if safeTime >= duration { return }
        scheduleCurrentAudio(from: safeTime)
        if wasPlaying { play() } else { updateNowPlayingInfo() }
    }

    private func refreshCurrentTime() {
        guard isPlaying, let startDate = playbackStartDate else { return }
        currentTime = min(duration, playbackStartOffset + Date().timeIntervalSince(startDate))
        // Completion is handled by AVAudioPlayerNode's data-played-back callback.
    }

    private func startProgressTimer() {
        progressTask?.cancel()
        progressTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 100_000_000)
                guard let self else { break }
                self.refreshCurrentTime()
                if self.isPlaying && Date().timeIntervalSince(self.lastNowPlayingUpdate) >= 1 {
                    self.updateNowPlayingInfo()
                }
            }
        }
    }

    // MARK: Volume
    func setVolume(_ value: Float) {
        volume = min(max(value, 0), 1)
        playerNode.volume = volume
    }

    // MARK: Equalizer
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

    func setEQGain(_ gain: Float, band index: Int) {
        guard (0..<5).contains(index) else { return }
        let safeGain = min(max(gain, -12), 12)
        eqGains[index] = safeGain
        eqNode.bands[index].gain = safeGain
    }

    func formatted(_ time: Double) -> String {
        let seconds = Int(max(0, time))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

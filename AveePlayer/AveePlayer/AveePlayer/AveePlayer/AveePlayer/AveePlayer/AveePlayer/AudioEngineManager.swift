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
    @Published var volume: Float = 0.85
    @Published var eqEnabled = false

    let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let eq = AVAudioUnitEQ(numberOfBands: 5)
    private var audioFile: AVAudioFile?
    private var displayTimer: Timer?
    private var scheduledStart: AVAudioFramePosition = 0
    private var isConfigured = false

    init() {
        configureSession()
        configureEngine()
    }

    private func configureSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.allowAirPlay, .allowBluetoothA2DP])
            try session.setActive(true)
        } catch {
            print("Audio session error: \(error)")
        }
    }

    private func configureEngine() {
        engine.attach(player)
        engine.attach(eq)
        for (index, band) in eq.bands.enumerated() {
            band.filterType = .parametric
            band.frequency = [60, 250, 1000, 4000, 12000][index]
            band.bandwidth = 1.0
            band.gain = 0
            band.bypass = false
        }
        engine.connect(player, to: eq, format: nil)
        engine.connect(eq, to: engine.mainMixerNode, format: nil)
        isConfigured = true
    }

    func importAudio(_ url: URL) throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }

        let ext = url.pathExtension.isEmpty ? "audio" : url.pathExtension
        let destination = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(UUID().uuidString + "." + ext)
        try FileManager.default.copyItem(at: url, to: destination)
        try load(destination)
    }

    func load(_ url: URL) throws {
        stop()
        let file = try AVAudioFile(forReading: url)
        audioFile = file
        currentURL = url
        title = url.deletingPathExtension().lastPathComponent
        duration = Double(file.length) / file.processingFormat.sampleRate
        currentTime = 0
        scheduledStart = 0
        installMeterTap()
    }

    private func installMeterTap() {
        let mixer = engine.mainMixerNode
        mixer.removeTap(onBus: 0)
        let format = mixer.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { return }
        mixer.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let channel = buffer.floatChannelData?[0] else { return }
            let count = Int(buffer.frameLength)
            guard count > 0 else { return }
            var rms: Float = 0
            vDSP_rmsqv(channel, 1, &rms, vDSP_Length(count))
            let peak = min(max(CGFloat(rms) * 5.5, 0.025), 1.0)
            Task { @MainActor in
                guard let self else { return }
                self.levels = self.levels.enumerated().map { index, _ in
                    let wave = CGFloat((sin(Double(index) * 0.63 + Double(self.currentTime) * 8) + 1) / 2)
                    return min(1, max(0.025, peak * (0.35 + wave * 0.65)))
                }
            }
        }
    }

    func play() {
        guard let file = audioFile else { return }
        do {
            if !engine.isRunning { try engine.start() }
            if !player.isPlaying {
                let start = min(scheduledStart, file.length)
                let framesLeft = AVAudioFrameCount(max(0, file.length - start))
                player.scheduleSegment(file, startingFrame: start, frameCount: framesLeft, at: nil) { [weak self] in
                    Task { @MainActor in self?.isPlaying = false }
                }
                player.play()
            }
            isPlaying = true
            startTimer()
        } catch {
            print("Playback error: \(error)")
        }
    }

    func pause() {
        player.pause()
        isPlaying = false
        displayTimer?.invalidate()
    }

    func stop() {
        player.stop()
        isPlaying = false
        displayTimer?.invalidate()
        scheduledStart = 0
        currentTime = 0
    }

    func seek(to seconds: Double) {
        guard let file = audioFile else { return }
        let wasPlaying = isPlaying
        player.stop()
        let frame = AVAudioFramePosition(max(0, min(seconds, duration)) * file.processingFormat.sampleRate)
        scheduledStart = min(frame, file.length)
        currentTime = seconds
        isPlaying = false
        if wasPlaying { play() }
    }

    func setEQGain(_ gain: Float, band: Int) {
        guard eq.bands.indices.contains(band) else { return }
        eq.bands[band].gain = gain
    }

    func setEQEnabled(_ enabled: Bool) {
        eqEnabled = enabled
        eq.bypass = !enabled
    }

    private func startTimer() {
        displayTimer?.invalidate()
        displayTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isPlaying else { return }
                self.currentTime = min(self.duration, self.currentTime + 0.25)
                if self.currentTime >= self.duration {
                    self.isPlaying = false
                    self.displayTimer?.invalidate()
                }
            }
        }
    }

    func formatted(_ value: Double) -> String {
        guard value.isFinite else { return "00:00" }
        let seconds = max(0, Int(value))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

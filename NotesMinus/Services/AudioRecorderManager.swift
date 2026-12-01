import Foundation
import AVFoundation

@MainActor
final class AudioRecorderManager: NSObject, ObservableObject, AVAudioRecorderDelegate, AVAudioPlayerDelegate {
    @Published var isRecording = false
    @Published var isPlaying = false
    @Published var playingRecordingID: UUID?
    @Published var currentTime: TimeInterval = 0
    @Published var playbackRate: Float = 1.0
    @Published var errorMessage: String?

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var activeRecordingURL: URL?
    private var activeRecordingStart: Date?
    private var timer: Timer?

    var onRecordingCompleted: ((URL, TimeInterval) -> Void)?

    func toggleRecording(outputURL: URL) {
        if isRecording {
            stopRecording()
        } else {
            startRecording(to: outputURL)
        }
    }

    func startRecording(to url: URL) {
        stopPlayback()
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            try session.setActive(true)

            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]
            let rec = try AVAudioRecorder(url: url, settings: settings)
            rec.delegate = self
            rec.record()
            recorder = rec
            activeRecordingURL = url
            activeRecordingStart = Date()
            currentTime = 0
            isRecording = true
            startTimer()
        } catch {
            errorMessage = "Could not start recording: \(error.localizedDescription)"
        }
    }

    func stopRecording() {
        guard isRecording else { return }
        let duration = recorder?.currentTime ?? Date().timeIntervalSince(activeRecordingStart ?? Date())
        let url = activeRecordingURL
        recorder?.stop()
        recorder = nil
        isRecording = false
        stopTimer()
        if let url {
            onRecordingCompleted?(url, max(0.5, duration))
        }
        activeRecordingURL = nil
        currentTime = 0
    }

    func togglePlayback(recording: AudioRecordingItem, url: URL) {
        if isPlaying && playingRecordingID == recording.id {
            pausePlayback()
            return
        }
        if playingRecordingID == recording.id, let player {
            player.rate = playbackRate
            player.play()
            isPlaying = true
            startTimer()
            return
        }
        startPlayback(recording: recording, url: url)
    }

    func startPlayback(recording: AudioRecordingItem, url: URL) {
        stopRecording()
        stopPlayback()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)

            let p = try AVAudioPlayer(contentsOf: url)
            p.delegate = self
            p.enableRate = true
            p.rate = playbackRate
            p.prepareToPlay()
            p.play()
            player = p
            playingRecordingID = recording.id
            currentTime = 0
            isPlaying = true
            startTimer()
        } catch {
            errorMessage = "Could not play audio: \(error.localizedDescription)"
        }
    }

    func pausePlayback() {
        player?.pause()
        isPlaying = false
        stopTimer()
    }

    func stopPlayback() {
        player?.stop()
        player = nil
        isPlaying = false
        playingRecordingID = nil
        currentTime = 0
        stopTimer()
    }

    func setRate(_ rate: Float) {
        playbackRate = rate
        player?.rate = rate
    }

    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.isRecording {
                    self.currentTime = self.recorder?.currentTime ?? 0
                } else if self.isPlaying {
                    self.currentTime = self.player?.currentTime ?? 0
                }
            }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.isPlaying = false
            self.playingRecordingID = nil
            self.currentTime = 0
            self.stopTimer()
        }
    }
}

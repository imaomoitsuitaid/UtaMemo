import AVFoundation
import Observation
import UIKit

@MainActor @Observable
final class Recorder {
    private(set) var songID: String?
    private(set) var elapsed: Double = 0
    private(set) var levels: [Double] = []
    var permissionDenied = false
    var isRecording: Bool { songID != nil }

    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var takeID = ""
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var starting = false
    @ObservationIgnored private let store: SongStore
    static let mixKey = "mixWithOthers"

    init(store: SongStore) {
        self.store = store
        let center = NotificationCenter.default
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            // 電話などが来たら、そこまでを保存して終わる
            guard note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue else { return }
            MainActor.assumeIsolated { self?.stop() }
        }
        center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
    }

    func start(in song: String) async {
        guard !isRecording, !starting else { return }
        starting = true
        defer { starting = false }
        guard await AVAudioApplication.requestRecordPermission() else { permissionDenied = true; return }
        let id = SongStore.newID()
        do {
            let session = AVAudioSession.sharedInstance()
            // イヤホンが無線でも、音のいいiPhone本体のマイクで録る
            var options: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .allowBluetoothA2DP]
            if UserDefaults.standard.object(forKey: Self.mixKey) as? Bool ?? true { options.insert(.mixWithOthers) }
            try session.setCategory(.playAndRecord, mode: .default, options: options)
            try session.setActive(true)
            let r = try AVAudioRecorder(url: store.folder(song).appending(path: id + ".caf"), settings: AudioFiles.recording)
            r.isMeteringEnabled = true
            store.recordingTakeID = id
            guard r.record() else { throw CocoaError(.fileWriteUnknown) }
            recorder = r
        } catch {
            store.recordingTakeID = nil
            try? FileManager.default.removeItem(at: store.folder(song).appending(path: id + ".caf"))
            store.report("録音を始められませんでした", error)
            return
        }
        takeID = id
        songID = song
        elapsed = 0
        levels = []
        UIApplication.shared.isIdleTimerDisabled = true
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let t = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        guard let recorder else { return }
        if recorder.isRecording { elapsed = recorder.currentTime }
        recorder.updateMeters()
        let db = Double(recorder.averagePower(forChannel: 0))
        levels.append(min(1, max(0.04, (db + 50) / 50)))
        if levels.count > 40 { levels.removeFirst() }
    }

    func stop() {
        guard let recorder, let song = songID else { return }
        timer?.invalidate()
        timer = nil
        recorder.stop()
        self.recorder = nil
        songID = nil
        store.recordingTakeID = nil
        UIApplication.shared.isIdleTimerDisabled = false
        let file = store.folder(song).appending(path: takeID + ".caf")
        let length = AudioFiles.duration(file)
        if length > 0 {
            store.addTake(id: takeID, duration: length, to: song)
        } else {
            try? FileManager.default.removeItem(at: file)
            store.errorMessage = "音が入っていなかったので、この録音は保存していません。"
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

@MainActor @Observable
final class Player {
    private(set) var takeID: String?
    private(set) var isPlaying = false
    private(set) var duration: Double = 0
    var time: Double = 0
    var loop = false { didSet { player?.numberOfLoops = loop ? -1 : 0 } }

    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private let store: SongStore

    init(store: SongStore) {
        self.store = store
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue else { return }
            MainActor.assumeIsolated { self?.pause() }
        }
    }

    func toggle(_ take: Take, in songID: String) {
        if takeID == take.id, player != nil { isPlaying ? pause() : resume(); return }
        stop()
        do {
            let p = try AVAudioPlayer(contentsOf: store.url(take, in: songID))
            p.numberOfLoops = loop ? -1 : 0
            player = p
            duration = p.duration
            takeID = take.id
            time = 0
            resume()
        } catch { store.report("この録音を再生できませんでした", error) }
    }

    private func resume() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch { store.report("再生できませんでした", error); return }
        guard player?.play() == true else { return }
        isPlaying = true
        timer?.invalidate()
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        guard let player else { return }
        if player.isPlaying { time = player.currentTime } else { pause(); time = 0; player.currentTime = 0 }
    }

    func seek(_ to: Double) { player?.currentTime = to; time = to }

    func pause() {
        player?.pause()
        timer?.invalidate()
        timer = nil
        if isPlaying { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        isPlaying = false
    }

    func stop() { pause(); player = nil; takeID = nil; time = 0 }
}

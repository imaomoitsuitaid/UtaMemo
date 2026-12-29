import AVFoundation
import XCTest
@testable import UtaMemo

@MainActor
final class SongStoreTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: root) }

    private func tone(_ url: URL, seconds: Double = 2) throws {
        let file = try AVAudioFile(forWriting: url, settings: AudioFiles.recording, commonFormat: .pcmFormatFloat32, interleaved: false)
        let n = AVAudioFrameCount(48_000 * seconds)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: n)!
        buffer.frameLength = n
        for i in 0..<Int(n) { buffer.floatChannelData![0][i] = 0.3 * sin(Float(i) * 2 * .pi * 440 / 48_000) }
        try file.write(from: buffer)
    }

    private func waitForM4A(_ store: SongStore, _ song: String) async throws -> Take {
        for _ in 0..<100 {
            if let t = store.song(song)?.meta.takes.first, t.file.hasSuffix(".m4a") { return t }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("m4aにならなかった")
        throw CancellationError()
    }

    func testTextSurvivesRelaunch() throws {
        let store = SongStore(root: root)
        let id = try XCTUnwrap(store.createSong())
        store.setTitle("題", for: id)
        store.setLyrics("一行目\n二行目 😀", for: id)
        let again = try XCTUnwrap(SongStore(root: root).song(id))
        XCTAssertEqual(again.meta.title, "題")
        XCTAssertEqual(again.lyrics, "一行目\n二行目 😀")
        XCTAssertEqual(store.visible(matching: "二行").map(\.id), [id])
        XCTAssertTrue(store.visible(matching: "無い言葉").isEmpty)
    }

    func testTakeIsCompressedAndKept() async throws {
        let store = SongStore(root: root)
        let id = try XCTUnwrap(store.createSong())
        try tone(store.folder(id).appending(path: "a.caf"))
        store.addTake(id: "a", duration: 2, to: id)
        let take = try await waitForM4A(store, id)
        XCTAssertEqual(AudioFiles.duration(store.url(take, in: id)), 2, accuracy: 0.1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.folder(id).appending(path: "a.caf").path))
        let wav = root.appending(path: "out.wav")
        try autoreleasepool { try AudioFiles.convert(from: store.url(take, in: id), to: wav, settings: AudioFiles.wav) }
        XCTAssertEqual(AudioFiles.duration(wav), 2, accuracy: 0.1)
    }

    func testOrphanRecordingIsRecovered() async throws {
        let store = SongStore(root: root)
        let id = try XCTUnwrap(store.createSong())
        try tone(store.folder(id).appending(path: "lost.caf"))
        let again = SongStore(root: root)
        XCTAssertEqual(again.song(id)?.liveTakes.map(\.name), ["復元した録音"])
        _ = try await waitForM4A(again, id)
        XCTAssertEqual(SongStore(root: root).song(id)?.meta.takes.count, 1)
    }

    func testBrokenMetaKeepsLyricsAndAudio() throws {
        let store = SongStore(root: root)
        let id = try XCTUnwrap(store.createSong())
        store.setLyrics("残る", for: id)
        try tone(store.folder(id).appending(path: "a.m4a.wav"))
        try Data("{".utf8).write(to: store.folder(id).appending(path: "song.json"))
        let again = try XCTUnwrap(SongStore(root: root).song(id))
        XCTAssertEqual(again.lyrics, "残る")
        XCTAssertEqual(again.liveTakes.count, 1)
    }

    func testTrashRestoreErase() throws {
        let store = SongStore(root: root)
        let id = try XCTUnwrap(store.createSong())
        store.setLyrics("x", for: id)
        store.trashSong(id)
        XCTAssertTrue(store.visible(matching: "").isEmpty)
        XCTAssertNotNil(SongStore(root: root).song(id)?.meta.deletedAt)
        store.restoreSong(id)
        XCTAssertEqual(store.visible(matching: "").count, 1)
        store.eraseSong(id)
        XCTAssertTrue(SongStore(root: root).songs.isEmpty)
    }

    func testBackupZipAndImport() throws {
        let store = SongStore(root: root)
        let id = try XCTUnwrap(store.createSong())
        store.setLyrics("元", for: id)
        let zip = try AudioFiles.zip(root, name: "b.zip")
        XCTAssertGreaterThan(try Data(contentsOf: zip).count, 100)

        let other = root.appendingPathExtension("other")
        defer { try? FileManager.default.removeItem(at: other) }
        let target = SongStore(root: other)
        XCTAssertEqual(try target.importSongs(from: root), 1)
        XCTAssertEqual(target.song(id)?.lyrics, "元")
        target.setLyrics("変えた", for: id)
        XCTAssertEqual(try target.importSongs(from: root), 0)
        XCTAssertEqual(target.song(id)?.lyrics, "変えた")
    }

    func testEmptySongIsDiscarded() throws {
        let store = SongStore(root: root)
        let id = try XCTUnwrap(store.createSong())
        store.discardIfEmpty(id)
        XCTAssertNil(store.song(id))
    }
}

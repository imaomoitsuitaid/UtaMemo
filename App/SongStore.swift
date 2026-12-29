import AVFoundation
import Observation

struct Take: Codable, Identifiable, Equatable {
    var id: String            // ファイル名の拡張子を除いた部分
    var name: String
    var createdAt: Date
    var duration: Double
    var file: String
    var deletedAt: Date?
}

/// song.json の中身。歌詞は lyrics.txt に分けて、アプリがなくても読めるようにする。
struct SongMeta: Codable, Equatable {
    var title = ""
    var createdAt = Date()
    var updatedAt = Date()
    var deletedAt: Date?
    var takes: [Take] = []
}

struct Song: Identifiable, Equatable {
    var id: String            // フォルダ名
    var meta: SongMeta
    var lyrics: String

    var displayTitle: String {
        let title = meta.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { return title }
        return lyrics.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? "無題"
    }
    var liveTakes: [Take] { meta.takes.filter { $0.deletedAt == nil } }
}

/// 曲1つがフォルダ1つ。変更はその場でファイルに書く。
@MainActor @Observable
final class SongStore {
    private(set) var songs: [Song] = []
    var errorMessage: String?
    /// 録音中のファイル。読み直しで「取り残された録音」と間違えないように除く。
    @ObservationIgnored var recordingTakeID: String?

    let root: URL
    private let fm = FileManager.default
    nonisolated static let audioExtensions: Set<String> = ["caf", "m4a", "wav"]

    init(root: URL = .documentsDirectory) {
        self.root = root
        reload()
    }

    // MARK: 読み込み

    func reload() {
        do {
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            songs = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)
                .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
                .compactMap(load)
        } catch { report("曲を読み込めませんでした", error) }
        for song in songs {
            for take in song.meta.takes where take.file.hasSuffix(".caf") { compress(take.id, in: song.id) }
        }
    }

    private func load(_ dir: URL) -> Song? {
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.creationDateKey]) else { return nil }
        let audio = files.filter { Self.audioExtensions.contains($0.pathExtension) }
        let metaURL = dir.appending(path: "song.json"), lyricsURL = dir.appending(path: "lyrics.txt")
        let hasMeta = fm.fileExists(atPath: metaURL.path)
        guard hasMeta || fm.fileExists(atPath: lyricsURL.path) || !audio.isEmpty else { return nil }

        var meta = SongMeta()
        if hasMeta {
            if let saved = try? Self.decoder.decode(SongMeta.self, from: Data(contentsOf: metaURL)) {
                meta = saved
            } else {
                // 壊れた情報ファイルは上書きせずに残しておく
                try? fm.moveItem(at: metaURL, to: dir.appending(path: "song-broken-\(Self.newID()).json"))
            }
        }
        // 途中で落ちた録音など、一覧に載っていない音声を拾う
        var changed = false
        for url in audio.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let id = url.deletingPathExtension().lastPathComponent
            if id == recordingTakeID { continue }
            if let i = meta.takes.firstIndex(where: { $0.id == id }) {
                if !fm.fileExists(atPath: dir.appending(path: meta.takes[i].file).path) {
                    meta.takes[i].file = url.lastPathComponent
                    changed = true
                }
                continue
            }
            let created = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
            meta.takes.append(Take(id: id, name: "復元した録音", createdAt: created,
                                   duration: AudioFiles.duration(url), file: url.lastPathComponent))
            changed = true
        }
        let song = Song(id: dir.lastPathComponent, meta: meta, lyrics: (try? String(contentsOf: lyricsURL, encoding: .utf8)) ?? "")
        if changed || !hasMeta { writeMeta(song) }
        return song
    }

    // MARK: 参照

    func song(_ id: String) -> Song? { songs.first { $0.id == id } }
    func folder(_ songID: String) -> URL { root.appending(path: songID, directoryHint: .isDirectory) }
    func url(_ take: Take, in songID: String) -> URL { folder(songID).appending(path: take.file) }

    func visible(matching query: String) -> [Song] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return songs
            .filter { $0.meta.deletedAt == nil }
            .filter { s in
                q.isEmpty || s.meta.title.localizedStandardContains(q) || s.lyrics.localizedStandardContains(q)
                    || s.liveTakes.contains { $0.name.localizedStandardContains(q) }
            }
            .sorted { $0.meta.updatedAt > $1.meta.updatedAt }
    }

    // MARK: 曲

    func createSong() -> String? {
        let song = Song(id: Self.newID(), meta: SongMeta(), lyrics: "")
        do {
            try fm.createDirectory(at: folder(song.id), withIntermediateDirectories: true)
        } catch { report("曲を作れませんでした", error); return nil }
        guard writeMeta(song) else { return nil }
        songs.append(song)
        return song.id
    }

    func setTitle(_ title: String, for id: String) {
        guard song(id)?.meta.title != title else { return }
        edit(id) { $0.meta.title = title; $0.meta.updatedAt = Date() }
    }

    func setLyrics(_ text: String, for id: String) {
        guard let old = song(id), old.lyrics != text else { return }
        do {
            try Data(text.utf8).write(to: folder(id).appending(path: "lyrics.txt"), options: .atomic)
        } catch { report("歌詞を保存できませんでした", error) }
        edit(id) { $0.lyrics = text; $0.meta.updatedAt = Date() }
    }

    func trashSong(_ id: String) { edit(id) { $0.meta.deletedAt = Date() } }
    func restoreSong(_ id: String) { edit(id) { $0.meta.deletedAt = nil } }

    func eraseSong(_ id: String) {
        do {
            try fm.removeItem(at: folder(id))
            songs.removeAll { $0.id == id }
        } catch { report("消せませんでした", error) }
    }

    /// 何も書かず、録音もしなかった曲は一覧に残さない。
    func discardIfEmpty(_ id: String) {
        guard recordingTakeID == nil, let s = song(id),
              s.meta.title.isEmpty, s.lyrics.isEmpty, s.meta.takes.isEmpty else { return }
        eraseSong(id)
    }

    // MARK: 録音

    func addTake(id: String, duration: Double, to songID: String) {
        edit(songID) { song in
            let used = Set(song.meta.takes.map(\.name))
            var n = song.meta.takes.count + 1
            while used.contains("テイク \(n)") { n += 1 }
            song.meta.takes.append(Take(id: id, name: "テイク \(n)", createdAt: Date(), duration: duration, file: id + ".caf"))
            song.meta.updatedAt = Date()
        }
        compress(id, in: songID)
    }

    func renameTake(_ id: String, in songID: String, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { editTake(id, in: songID) { $0.name = name } }
    }
    func trashTake(_ id: String, in songID: String) { editTake(id, in: songID) { $0.deletedAt = Date() } }
    func restoreTake(_ id: String, in songID: String) { editTake(id, in: songID) { $0.deletedAt = nil } }

    func eraseTake(_ id: String, in songID: String) {
        guard let take = song(songID)?.meta.takes.first(where: { $0.id == id }) else { return }
        do {
            let file = url(take, in: songID)
            if fm.fileExists(atPath: file.path) { try fm.removeItem(at: file) }
            edit(songID) { $0.meta.takes.removeAll { $0.id == id } }
        } catch { report("消せませんでした", error) }
    }

    /// 録音は落ちても残る形式（caf）で録り、あとで小さい m4a にする。m4a を確かめてから元を消す。
    private func compress(_ id: String, in songID: String) {
        let dir = folder(songID)
        let caf = dir.appending(path: id + ".caf"), m4a = dir.appending(path: id + ".m4a")
        Task {
            guard await Task.detached(operation: { AudioFiles.makeM4A(from: caf, to: m4a) }).value else { return }
            guard song(songID)?.meta.takes.contains(where: { $0.id == id }) == true else {
                try? fm.removeItem(at: m4a)   // 変換中に消された
                return
            }
            if editTake(id, in: songID, { $0.file = id + ".m4a" }) { try? fm.removeItem(at: caf) }
        }
    }

    // MARK: 書き出しと取り込み

    /// 選んだフォルダから、まだ無い曲だけをコピーする。戻り値は増えた曲の数。
    func importSongs(from picked: URL) throws -> Int {
        let scoped = picked.startAccessingSecurityScopedResource()
        defer { if scoped { picked.stopAccessingSecurityScopedResource() } }
        func isSong(_ url: URL) -> Bool { fm.fileExists(atPath: url.appending(path: "song.json").path) }
        // 曲のフォルダそのもの、その親、さらに1つ上（zipを開いた時の入れ子）のどれを選んでもよい
        var candidates = [picked]
        for _ in 0..<2 where !candidates.contains(where: isSong) {
            candidates = try candidates.flatMap {
                try fm.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil, options: .skipsHiddenFiles).filter(\.hasDirectoryPath)
            }
        }
        var added = 0
        for source in candidates where isSong(source) {
            let destination = folder(source.lastPathComponent)
            if fm.fileExists(atPath: destination.path) { continue }
            try fm.copyItem(at: source, to: destination)
            added += 1
        }
        reload()
        return added
    }

    // MARK: 保存

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .millisecondsSince1970
        return e
    }()
    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .millisecondsSince1970
        return d
    }()

    static func newID() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: Date()) + "-" + UUID().uuidString.prefix(4)
    }

    @discardableResult
    private func edit(_ id: String, _ change: (inout Song) -> Void) -> Bool {
        guard let i = songs.firstIndex(where: { $0.id == id }) else { return false }
        change(&songs[i])
        return writeMeta(songs[i])
    }

    @discardableResult
    private func editTake(_ id: String, in songID: String, _ change: (inout Take) -> Void) -> Bool {
        edit(songID) { song in
            if let i = song.meta.takes.firstIndex(where: { $0.id == id }) { change(&song.meta.takes[i]) }
        }
    }

    @discardableResult
    private func writeMeta(_ song: Song) -> Bool {
        do {
            try Self.encoder.encode(song.meta).write(to: folder(song.id).appending(path: "song.json"), options: .atomic)
            return true
        } catch { report("保存できませんでした", error); return false }
    }

    func report(_ what: String, _ error: Error) { errorMessage = "\(what)。\(error.localizedDescription)" }
}

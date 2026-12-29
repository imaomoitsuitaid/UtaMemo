import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(SongStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Recorder.mixKey) private var mix = true
    @State private var share: ShareItems?
    @State private var importing = false
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button(busy ? "まとめています…" : "全部バックアップする") { backup() }.disabled(busy)
                    Button("バックアップから戻す") { importing = true }
                } footer: {
                    Text("歌詞と録音は、このiPhoneの中だけにあります。アプリを消すと一緒に消えるので、ときどきバックアップを「ファイル」やパソコンに送ってください。戻す時は、zipを「ファイル」で開いてできたフォルダを選びます。もうある曲は変わりません。")
                }
                Section {
                    Toggle("ほかのアプリの音を止めずに録る", isOn: $mix)
                } footer: {
                    Text("曲を流しながら歌えます。イヤホンを使わないと、流した音も録音に入ります。")
                }
                Section { NavigationLink("削除したもの") { TrashView() } }
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("閉じる") { dismiss() } }
            .sheet(item: $share) { ShareSheet(items: $0) }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.folder]) { result in
                do {
                    let count = try store.importSongs(from: result.get())
                    message = count == 0 ? "新しく戻す曲はありませんでした。" : "\(count)曲を戻しました。"
                } catch { message = "戻せませんでした。\(error.localizedDescription)" }
            }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") {} }
        }
    }

    private func backup() {
        busy = true
        let root = store.root
        let day = Date().formatted(.iso8601.year().month().day())
        Task {
            defer { busy = false }
            do {
                share = ShareItems(urls: [try await Task.detached { try AudioFiles.zip(root, name: "うたメモ \(day).zip") }.value])
            } catch { message = "バックアップを作れませんでした。\(error.localizedDescription)" }
        }
    }
}

struct TrashView: View {
    @Environment(SongStore.self) private var store
    @State private var erase: (() -> Void)?

    var body: some View {
        let songs = store.songs.filter { $0.meta.deletedAt != nil }
        let withTakes = store.songs.filter { s in s.meta.deletedAt == nil && s.meta.takes.contains { $0.deletedAt != nil } }
        List {
            ForEach(songs) { song in
                row(song.displayTitle, "録音 \(song.meta.takes.count)") { store.restoreSong(song.id) } erase: { store.eraseSong(song.id) }
            }
            ForEach(withTakes) { song in
                ForEach(song.meta.takes.filter { $0.deletedAt != nil }) { take in
                    row(take.name, "\(song.displayTitle)、\(clock(take.duration))") { store.restoreTake(take.id, in: song.id) } erase: { store.eraseTake(take.id, in: song.id) }
                }
            }
        }
        .overlay {
            if songs.isEmpty && withTakes.isEmpty {
                ContentUnavailableView("削除したものはありません", systemImage: "trash")
            }
        }
        .navigationTitle("削除したもの")
        .confirmationDialog("完全に消すと、もう戻せません。", isPresented: Binding(get: { erase != nil }, set: { if !$0 { erase = nil } }), titleVisibility: .visible) {
            Button("完全に消す", role: .destructive) { erase?() }
            Button("キャンセル", role: .cancel) {}
        }
    }

    private func row(_ title: String, _ detail: String, restore: @escaping () -> Void, erase action: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(title).lineLimit(1)
                Text(detail).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Button("戻す", action: restore).buttonStyle(.bordered)
        }
        .swipeActions { Button("完全に消す", role: .destructive) { erase = action } }
    }
}

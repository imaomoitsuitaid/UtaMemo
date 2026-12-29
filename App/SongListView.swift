import SwiftUI

struct SongListView: View {
    @Environment(SongStore.self) private var store
    @Environment(Recorder.self) private var recorder
    @State private var path: [String] = []
    @State private var query = ""
    @State private var showSettings = false

    var body: some View {
        @Bindable var store = store
        @Bindable var recorder = recorder
        let songs = store.visible(matching: query)
        NavigationStack(path: $path) {
            List {
                ForEach(songs) { song in
                    NavigationLink(value: song.id) { SongRow(song: song) }
                        .swipeActions {
                            Button("削除", systemImage: "trash", role: .destructive) {
                                if recorder.songID == song.id { recorder.stop() }
                                store.trashSong(song.id)
                            }
                        }
                }
            }
            .listStyle(.plain)
            .overlay {
                if songs.isEmpty {
                    if query.isEmpty {
                        ContentUnavailableView("まだ何もありません", systemImage: "music.mic",
                                               description: Text("下のボタンで、歌うか書くかしてください。"))
                    } else {
                        ContentUnavailableView.search(text: query)
                    }
                }
            }
            .navigationTitle("うたメモ")
            .searchable(text: $query, prompt: "歌詞やタイトルを検索")
            .toolbar {
                Button("設定", systemImage: "gearshape") { showSettings = true }
                    .accessibilityIdentifier("settings")
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 12) {
                    Button { if let id = store.createSong() { path.append(id) } } label: {
                        Label("書く", systemImage: "square.and.pencil").frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("write")
                    if recorder.isRecording {
                        Button { if let id = recorder.songID { path = [id] } } label: {
                            Label("録音中 \(clock(recorder.elapsed))", systemImage: "waveform").frame(maxWidth: .infinity, minHeight: 36)
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        Button {
                            guard let id = store.createSong() else { return }
                            path.append(id)
                            Task { await recorder.start(in: id) }
                        } label: {
                            Label("すぐ録る", systemImage: "mic.fill").frame(maxWidth: .infinity, minHeight: 36)
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("quickRecord")
                    }
                }
                .font(.headline)
                .padding(.horizontal)
                .padding(.vertical, 10)
                .background(.bar)
            }
            .navigationDestination(for: String.self) { SongView(songID: $0) }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .alert("うまくいきませんでした", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK") {}
        } message: { Text(store.errorMessage ?? "") }
        .alert("マイクが使えません", isPresented: $recorder.permissionDenied) {
            Button("設定を開く") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
            Button("閉じる", role: .cancel) {}
        } message: { Text("iPhoneの設定で、うたメモにマイクを許可してください。") }
    }
}

private struct SongRow: View {
    let song: Song

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(song.displayTitle).font(.headline).lineLimit(1)
            if !song.meta.title.isEmpty, !song.lyrics.isEmpty {
                Text(song.lyrics.replacingOccurrences(of: "\n", with: " ")).lineLimit(2).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Text(song.meta.updatedAt, format: .dateTime.month().day().hour().minute())
                if !song.liveTakes.isEmpty { Label("\(song.liveTakes.count)", systemImage: "waveform") }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

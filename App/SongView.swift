import SwiftUI

struct SongView: View {
    let songID: String
    @Environment(SongStore.self) private var store
    @Environment(Recorder.self) private var recorder
    @Environment(Player.self) private var player
    @State private var title = ""
    @State private var lyrics = ""
    @State private var loaded = false
    @State private var showTakes = true
    @State private var renaming: Take?
    @State private var newName = ""
    @State private var share: ShareItems?
    @FocusState private var writing: Bool

    private var takes: [Take] { (store.song(songID)?.liveTakes ?? []).reversed() }

    var body: some View {
        VStack(spacing: 0) {
            TextField("タイトル", text: $title)
                .font(.title2.bold())
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .submitLabel(.done)
                .accessibilityIdentifier("title")
            TextEditor(text: $lyrics)
                .font(.system(size: 19))
                .lineSpacing(7)
                .focused($writing)
                .scrollDismissesKeyboard(.interactively)
                .padding(.horizontal, 15)
                .overlay(alignment: .topLeading) {
                    if lyrics.isEmpty {
                        Text("歌詞").font(.system(size: 19)).foregroundStyle(.tertiary)
                            .padding(.horizontal, 20).padding(.vertical, 8).allowsHitTesting(false)
                    }
                }
                .accessibilityIdentifier("lyrics")
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { panel }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if writing { Button("完了") { writing = false } }
            Menu("共有", systemImage: "square.and.arrow.up") {
                Button("歌詞をコピー", systemImage: "doc.on.doc") { UIPasteboard.general.string = lyrics }
                Button("歌詞と録音をまとめて送る", systemImage: "square.and.arrow.up.on.square") { shareSong() }
            }
        }
        .onAppear {
            guard !loaded, let song = store.song(songID) else { return }
            title = song.meta.title
            lyrics = song.lyrics
            loaded = true
        }
        .onChange(of: title) { if loaded { store.setTitle(title, for: songID) } }
        .onChange(of: lyrics) { if loaded { store.setLyrics(lyrics, for: songID) } }
        .onDisappear { player.stop(); store.discardIfEmpty(songID) }
        .alert("録音の名前", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("名前", text: $newName)
            Button("変更") { if let take = renaming { store.renameTake(take.id, in: songID, to: newName) } }
            Button("キャンセル", role: .cancel) {}
        }
        .sheet(item: $share) { ShareSheet(items: $0) }
    }

    // MARK: 下の録音欄

    private var panel: some View {
        VStack(spacing: 0) {
            Divider()
            if !takes.isEmpty {
                Button { withAnimation { showTakes.toggle() } } label: {
                    HStack {
                        Text("録音 \(takes.count)").font(.subheadline.bold())
                        Spacer()
                        Image(systemName: showTakes && !writing ? "chevron.down" : "chevron.up")
                    }
                    .padding(.horizontal, 20)
                    .frame(minHeight: 40)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(writing)
                if showTakes && !writing {
                    ScrollView {
                        LazyVStack(spacing: 0) { ForEach(takes) { row($0) } }
                    }
                    .frame(height: min(CGFloat(takes.count) * 56 + (player.takeID == nil ? 0 : 48), 240))
                }
            }
            recordBar
        }
        .background(.bar)
    }

    private func row(_ take: Take) -> some View {
        let active = player.takeID == take.id
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { player.toggle(take, in: songID) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: active && player.isPlaying ? "pause.fill" : "play.fill")
                            .foregroundStyle(.tint).frame(width: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(take.name).lineLimit(1)
                            Text(take.createdAt, format: .dateTime.month().day().hour().minute())
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(clock(take.duration)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 56)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(recorder.isRecording)
                .accessibilityIdentifier("take")
                Menu {
                    Button("名前を変える", systemImage: "pencil") { newName = take.name; renaming = take }
                    Button("送る（m4a）", systemImage: "square.and.arrow.up") { shareTake(take, wav: false) }
                    Button("WAVにして送る", systemImage: "waveform") { shareTake(take, wav: true) }
                    Button("削除", systemImage: "trash", role: .destructive) {
                        if active { player.stop() }
                        store.trashTake(take.id, in: songID)
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("\(take.name)の操作")
            }
            if active {
                @Bindable var player = player
                HStack(spacing: 10) {
                    Text(clock(player.time)).font(.footnote.monospacedDigit())
                    Slider(value: Binding(get: { player.time }, set: { player.seek($0) }), in: 0...max(player.duration, 0.1))
                        .accessibilityLabel("再生位置")
                    Toggle("くり返す", systemImage: "repeat", isOn: $player.loop).toggleStyle(.button).labelStyle(.iconOnly)
                }
                .frame(height: 48)
            }
        }
        .padding(.horizontal, 20)
    }

    private var recordBar: some View {
        let here = recorder.songID == songID
        return HStack(spacing: 16) {
            if here {
                Text(clock(recorder.elapsed)).font(.title3.monospacedDigit().bold()).frame(width: 64, alignment: .leading)
                    .accessibilityIdentifier("elapsed")
            }
            Button {
                if recorder.isRecording { recorder.stop() } else {
                    player.stop()
                    Task { await recorder.start(in: songID) }
                }
            } label: {
                ZStack {
                    Circle().strokeBorder(.primary.opacity(0.35), lineWidth: 3).frame(width: 64, height: 64)
                    RoundedRectangle(cornerRadius: recorder.isRecording ? 6 : 26).fill(.tint)
                        .frame(width: recorder.isRecording ? 26 : 52, height: recorder.isRecording ? 26 : 52)
                }
                .animation(.snappy(duration: 0.2), value: recorder.isRecording)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(recorder.isRecording ? "録音を止める" : "録音する")
            .accessibilityIdentifier("record")
            if here {
                HStack(spacing: 2) {
                    ForEach(Array(recorder.levels.suffix(20).enumerated()), id: \.offset) { _, level in
                        Capsule().fill(.tint).frame(width: 2, height: 4 + 28 * level)
                    }
                }
                .frame(width: 80, height: 34, alignment: .trailing)
                .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    // MARK: 送る

    private func shareTake(_ take: Take, wav: Bool) {
        guard let song = store.song(songID) else { return }
        let source = store.url(take, in: songID)
        let name = AudioFiles.safeName("\(song.displayTitle) \(take.name)")
        Task {
            do {
                share = ShareItems(urls: [try await Task.detached { try exportTake(source, name: name, wav: wav) }.value])
            } catch { store.report("書き出せませんでした", error) }
        }
    }

    private func shareSong() {
        guard let song = store.song(songID) else { return }
        let base = AudioFiles.safeName(song.displayTitle), text = lyrics
        let sources = song.liveTakes.map { (store.url($0, in: songID), AudioFiles.safeName("\(base) \($0.name)")) }
        Task {
            do {
                share = ShareItems(urls: try await Task.detached {
                    var urls: [URL] = []
                    if !text.isEmpty {
                        let file = try AudioFiles.exportFolder().appending(path: base + ".txt")
                        try Data(text.utf8).write(to: file)
                        urls.append(file)
                    }
                    for (source, name) in sources { urls.append(try exportTake(source, name: name, wav: false)) }
                    return urls
                }.value)
            } catch { store.report("書き出せませんでした", error) }
        }
    }
}

private func exportTake(_ source: URL, name: String, wav: Bool) throws -> URL {
    let ext = wav ? "wav" : source.pathExtension
    let file = try AudioFiles.exportFolder().appending(path: "\(name).\(ext)")
    if wav {
        try autoreleasepool { try AudioFiles.convert(from: source, to: file, settings: AudioFiles.wav) }
    } else {
        try FileManager.default.copyItem(at: source, to: file)
    }
    return file
}

import SwiftUI

@main
struct UtaMemoApp: App {
    @State private var store: SongStore
    @State private var recorder: Recorder
    @State private var player: Player

    init() {
        let store = SongStore()
        _store = State(initialValue: store)
        _recorder = State(initialValue: Recorder(store: store))
        _player = State(initialValue: Player(store: store))
    }

    var body: some Scene {
        WindowGroup {
            SongListView()
                .environment(store)
                .environment(recorder)
                .environment(player)
                .environment(\.locale, Locale(identifier: "ja_JP"))
        }
    }
}

struct ShareItems: Identifiable {
    let id = UUID()
    let urls: [URL]
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: ShareItems
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items.urls, applicationActivities: nil)
    }
    func updateUIViewController(_: UIActivityViewController, context: Context) {}
}

func clock(_ seconds: Double) -> String {
    let s = Int(seconds.rounded(.down))
    return String(format: "%d:%02d", s / 60, s % 60)
}

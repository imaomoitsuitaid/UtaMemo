import AVFoundation

enum AudioFiles {
    static let recording: [String: Any] = [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000.0, AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
    ]
    static func m4a(_ f: AVAudioFormat) -> [String: Any] {
        [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: f.sampleRate,
         AVNumberOfChannelsKey: f.channelCount, AVEncoderBitRateKey: 160_000 * Int(f.channelCount)]
    }
    static func wav(_ f: AVAudioFormat) -> [String: Any] {
        [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: f.sampleRate, AVNumberOfChannelsKey: f.channelCount,
         AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false]
    }

    static func duration(_ url: URL) -> Double {
        guard let f = try? AVAudioFile(forReading: url), f.fileFormat.sampleRate > 0 else { return 0 }
        return Double(f.length) / f.fileFormat.sampleRate
    }

    static func convert(from source: URL, to destination: URL, settings: (AVAudioFormat) -> [String: Any]) throws {
        let input = try AVAudioFile(forReading: source)
        let format = input.processingFormat
        let output = try AVAudioFile(forWriting: destination, settings: settings(format),
                                     commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32_768) else { throw CocoaError(.fileReadUnknown) }
        while input.framePosition < input.length {
            try input.read(into: buffer)
            if buffer.frameLength == 0 { break }
            try output.write(from: buffer)
        }
    }

    /// 変換できて、長さも元と合っている時だけ true。
    static func makeM4A(from caf: URL, to m4a: URL) -> Bool {
        let tmp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".m4a")
        defer { try? FileManager.default.removeItem(at: tmp) }
        do {
            try autoreleasepool { try convert(from: caf, to: tmp, settings: Self.m4a) }
            let before = duration(caf), after = duration(tmp)
            guard before > 0, abs(before - after) < 0.25 else { return false }
            if FileManager.default.fileExists(atPath: m4a.path) { try FileManager.default.removeItem(at: m4a) }
            try FileManager.default.moveItem(at: tmp, to: m4a)
            return true
        } catch { return false }
    }

    static func safeName(_ s: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters).union(.newlines)
        let name = s.components(separatedBy: bad).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "無題" : String(name.prefix(60))
    }

    /// 共有用の一時フォルダ。
    static func exportFolder() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "export-" + UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func zip(_ folder: URL, name: String) throws -> URL {
        let destination = try exportFolder().appending(path: name)
        var coordinatorError: NSError?
        var result: Result<Void, Error> = .success(())
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &coordinatorError) { zipped in
            result = Result { try FileManager.default.copyItem(at: zipped, to: destination) }
        }
        if let coordinatorError { throw coordinatorError }
        try result.get()
        return destination
    }
}

import AppKit
import AVFoundation
import Observation
import UniformTypeIdentifiers

/// 曲の音声(1 プロジェクトに 1 つ)。波形を表示し、再生ヘッドに合わせて鳴らす。
/// 音声はプロジェクトに埋め込まず、ファイルの場所(ブックマーク)を覚える
@MainActor
@Observable
final class AudioTrack {
    /// プロジェクトファイルに保存する内容
    struct Reference: Codable, Equatable {
        var path: String
        var bookmark: Data?
        var offsetSeconds: Double
        var volume: Double
        var isMuted: Bool
    }

    private(set) var url: URL?
    /// ファイルが見つからなかったときの元の場所
    private(set) var missingPath: String?
    private(set) var duration: Double = 0
    /// 一定間隔ごとの音量の最大値(0...1)
    private(set) var peaks: [Float] = []
    /// peaks の 1 秒あたりの個数
    private(set) var peaksPerSecond: Double = 200
    private(set) var isLoading = false
    /// 帯域ごとの音の大きさ(映像を音に合わせて変えるのに使う)。調べ終わるまで nil
    @ObservationIgnored private(set) var bands: AudioBands?
    /// 曲の頭をタイムラインの何秒目に置くか(正なら曲が遅れて始まる)
    var offsetSeconds: Double = 0
    var volume: Double = 1
    var isMuted = false
    var errorMessage: String?
    /// 新しく曲を読み込んだ回数。増えたらタイムラインの長さを曲に合わせる
    private(set) var importCount = 0
    /// タイムライン上で曲が終わる秒数
    var endSeconds: Double { duration > 0 ? duration + offsetSeconds : 0 }

    @ObservationIgnored private var bookmark: Data?
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var accessedURL: URL?

    var fileName: String? {
        url?.lastPathComponent ?? missingPath.map { URL(fileURLWithPath: $0).lastPathComponent }
    }

    var reference: Reference? {
        guard let path = url?.path ?? missingPath else { return nil }
        return Reference(path: path, bookmark: bookmark, offsetSeconds: offsetSeconds, volume: volume, isMuted: isMuted)
    }

    // MARK: - 読み込み

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.message = "Choose the song for this background video."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importFile(at: url)
    }

    /// 新しく曲を読み込む(頭合わせは 0 に戻す)
    func importFile(at url: URL) {
        offsetSeconds = 0
        load(url: url, bookmark: nil)
        if self.url != nil { importCount += 1 }
    }

    /// プロジェクトを開いたとき・新規作成したときに入れ替える
    func apply(_ reference: Reference?) {
        unload()
        guard let reference else {
            offsetSeconds = 0
            volume = 1
            isMuted = false
            return
        }
        offsetSeconds = reference.offsetSeconds
        volume = reference.volume
        isMuted = reference.isMuted
        var url = URL(fileURLWithPath: reference.path)
        if let data = reference.bookmark {
            var isStale = false
            if let resolved = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale) {
                url = resolved
            }
        }
        let accessing = url.startAccessingSecurityScopedResource()
        if FileManager.default.isReadableFile(atPath: url.path) {
            load(url: url, bookmark: reference.bookmark)
        } else {
            missingPath = reference.path
            bookmark = reference.bookmark
        }
        if accessing { url.stopAccessingSecurityScopedResource() }
    }

    func remove() {
        unload()
        offsetSeconds = 0
    }

    private func load(url: URL, bookmark: Data?) {
        unload()
        if url.startAccessingSecurityScopedResource() { accessedURL = url }
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.prepareToPlay()
            self.player = player
            duration = player.duration
        } catch {
            errorMessage = "Could not open “\(url.lastPathComponent)”. \(error.localizedDescription)"
            unload()
            return
        }
        self.url = url
        self.bookmark = bookmark ?? (try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil))
        missingPath = nil
        isLoading = true
        Task {
            let result = await Self.computePeaks(url: url)
            guard self.url == url else { return }
            peaks = result.peaks
            peaksPerSecond = result.peaksPerSecond
            isLoading = false
        }
        Task {
            let result = await Task.detached(priority: .utility) { AudioBands.analyze(url: url) }.value
            guard self.url == url else { return }
            bands = result
        }
    }

    private func unload() {
        player?.stop()
        player = nil
        if let accessedURL { accessedURL.stopAccessingSecurityScopedResource() }
        accessedURL = nil
        url = nil
        missingPath = nil
        bookmark = nil
        duration = 0
        peaks = []
        bands = nil
        isLoading = false
    }

    /// 波形用に、1/200 秒ごとの音量の最大値を求める(重いので別スレッドで行う)
    nonisolated private static func computePeaks(url: URL) async -> (peaks: [Float], peaksPerSecond: Double) {
        await Task.detached(priority: .userInitiated) {
            guard let file = try? AVAudioFile(forReading: url) else { return ([], 200) }
            let format = file.processingFormat
            let framesPerPeak = AVAudioFrameCount(max(1, (format.sampleRate / 200).rounded()))
            let chunk = framesPerPeak * 512
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else { return ([], 200) }
            let channels = Int(format.channelCount)
            var peaks: [Float] = []
            peaks.reserveCapacity(Int(Double(file.length) / Double(framesPerPeak)) + 1)
            var current: Float = 0
            var count: AVAudioFrameCount = 0
            while file.framePosition < file.length {
                do { try file.read(into: buffer, frameCount: chunk) } catch { break }
                let frames = Int(buffer.frameLength)
                guard frames > 0, let data = buffer.floatChannelData else { break }
                for i in 0..<frames {
                    var value: Float = 0
                    for c in 0..<channels { value = max(value, abs(data[c][i])) }
                    current = max(current, value)
                    count += 1
                    if count == framesPerPeak {
                        peaks.append(min(current, 1))
                        current = 0
                        count = 0
                    }
                }
            }
            if count > 0 { peaks.append(min(current, 1)) }
            return (peaks, format.sampleRate / Double(framesPerPeak))
        }.value
    }

    /// タイムラインの秒数での帯域の大きさ 0...1(曲がない・調べ終わっていないときは 0)
    func bandValue(_ band: AudioBand, atSeconds seconds: Double) -> Double {
        guard let bands else { return 0 }
        return bands.value(band, atSeconds: seconds - offsetSeconds)
    }

    // MARK: - 再生

    /// 再生ヘッドに合わせて鳴らし続ける。ずれが大きくなったら位置を合わせ直す
    func run(transport: TransportState) async {
        while !Task.isCancelled {
            sync(transport: transport)
            try? await Task.sleep(for: .milliseconds(20))
        }
        player?.stop()
    }

    private func sync(transport: TransportState) {
        guard let player else { return }
        player.volume = isMuted ? 0 : Float(volume)
        // 再生中だけ鳴らす。再生ヘッドをドラッグしている間は止めておき、離したらその位置から鳴らす。
        // 録画用に遅く再生している間も鳴らさない
        guard transport.isPlaying, !transport.isScrubbing, transport.playbackRate == .normal else {
            if player.isPlaying { player.pause() }
            return
        }
        let target = transport.seconds(atBeat: transport.positionInBeats) - offsetSeconds
        guard target >= 0, target < player.duration else {
            if player.isPlaying { player.pause() }
            return
        }
        if !player.isPlaying {
            player.currentTime = target
            player.play()
        } else if abs(player.currentTime - target) > 0.05 {
            // シーク・サイクルで戻ったとき
            player.currentTime = target
        }
    }
}

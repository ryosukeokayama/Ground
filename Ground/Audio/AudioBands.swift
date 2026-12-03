import AVFoundation
import Foundation
import simd

/// 曲の帯域ごとの音の大きさ(1/100 秒ごと、0...1)。映像を音に合わせて変えるのに使う。
/// 再生中に音を拾うのではなく、読み込んだときに曲全体を調べておくので、止めていても・書き出しでも同じ結果になる
struct AudioBands: Sendable {
    static let framesPerSecond = 100.0

    var level: [Float] = []
    var bass: [Float] = []
    var mid: [Float] = []
    var high: [Float] = []

    /// 曲の頭からの秒数での大きさ 0...1
    func value(_ band: AudioBand, atSeconds seconds: Double) -> Double {
        let values: [Float]
        switch band {
        case .off, .beat, .bar, .barRamp: return 0
        case .level: values = level
        case .bass: values = bass
        case .mid: values = mid
        case .high: values = high
        }
        guard !values.isEmpty, seconds >= 0 else { return 0 }
        let position = seconds * Self.framesPerSecond
        let index = Int(position)
        guard index < values.count - 1 else { return index < values.count ? Double(values[index]) : 0 }
        let t = Float(position - Double(index))
        return Double(values[index] * (1 - t) + values[index + 1] * t)
    }

    /// 曲を読んで帯域ごとの大きさを求める(重いので別スレッドで呼ぶ)
    static func analyze(url: URL) -> AudioBands? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let format = file.processingFormat
        let sampleRate = format.sampleRate
        let channels = Int(format.channelCount)
        let window = max(1, Int((sampleRate / framesPerSecond).rounded()))
        let chunk = AVAudioFrameCount(window * 256)
        guard channels > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else { return nil }

        // 1 次のフィルターで 3 つに分ける: 低音 < 150 Hz < 中音 < 2.5 kHz < 高音
        func coefficient(_ cutoff: Double) -> Float { Float(1 - exp(-2 * .pi * cutoff / sampleRate)) }
        let lowCut = coefficient(150), highCut = coefficient(2500)
        var low: Float = 0, lowMid: Float = 0
        var sums = SIMD4<Float>.zero  // level, bass, mid, high の 2 乗の和
        var count = 0
        var raw: [SIMD4<Float>] = []
        raw.reserveCapacity(Int(Double(file.length) / Double(window)) + 1)

        while file.framePosition < file.length {
            do { try file.read(into: buffer, frameCount: chunk) } catch { break }
            let frames = Int(buffer.frameLength)
            guard frames > 0, let data = buffer.floatChannelData else { break }
            for i in 0..<frames {
                var sample: Float = 0
                for c in 0..<channels { sample += data[c][i] }
                sample /= Float(channels)
                low += lowCut * (sample - low)
                lowMid += highCut * (sample - lowMid)
                let bass = low, mid = lowMid - low, high = sample - lowMid
                sums += SIMD4(sample * sample, bass * bass, mid * mid, high * high)
                count += 1
                if count == window {
                    raw.append((sums / Float(count)).squareRoot())
                    sums = .zero
                    count = 0
                }
            }
        }
        if count > 0 { raw.append((sums / Float(count)).squareRoot()) }
        guard !raw.isEmpty else { return nil }

        // 音が来たらすぐ上がり、なくなったら少しかけて下がる(ちらつき防止)
        let release = Float(exp(-1 / (0.12 * framesPerSecond)))
        var envelope = SIMD4<Float>.zero
        var smoothed = raw
        for index in raw.indices {
            envelope = simd_max(raw[index], envelope * release)
            smoothed[index] = envelope
        }

        // 曲の中でよく出る大きい音(上位 2%)を 1 とする
        func normalized(_ component: Int) -> [Float] {
            let values = smoothed.map { $0[component] }
            let sorted = values.sorted()
            let reference = max(sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.98))], 1e-5)
            return values.map { min($0 / reference, 1) }
        }
        return AudioBands(level: normalized(0), bass: normalized(1), mid: normalized(2), high: normalized(3))
    }
}

import Foundation
import Observation
import QuartzCore

/// 再生位置(秒)。プレビューの描画のたびに tick() で進める
@MainActor
@Observable
final class Transport {
    private(set) var isPlaying = false
    private(set) var seconds: Double = 0
    /// シークしたら増える(Trails の前のコマを捨てる合図)
    private(set) var seekCount = 0
    var isLooping = true

    @ObservationIgnored private var startHostTime: Double = 0
    @ObservationIgnored private var startSeconds: Double = 0

    func play() {
        guard !isPlaying else { return }
        startHostTime = CACurrentMediaTime()
        startSeconds = seconds
        isPlaying = true
    }

    func pause() {
        guard isPlaying else { return }
        tick(length: .infinity)
        isPlaying = false
    }

    func toggle() {
        isPlaying ? pause() : play()
    }

    func seek(to newSeconds: Double) {
        seconds = max(0, newSeconds)
        startHostTime = CACurrentMediaTime()
        startSeconds = seconds
        seekCount += 1
    }

    /// 時計を進める。length(秒)を過ぎたら頭へ戻る(ループしないときは止める)
    func tick(length: Double) {
        guard isPlaying else { return }
        let next = startSeconds + (CACurrentMediaTime() - startHostTime)
        if next >= length {
            if isLooping {
                seek(to: 0)
            } else {
                seconds = length
                isPlaying = false
            }
            return
        }
        seconds = next
    }
}

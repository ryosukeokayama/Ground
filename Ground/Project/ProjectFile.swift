import Foundation
import UniformTypeIdentifiers

/// 1 曲分のプロジェクト(.ground)。テンポ・シーンの並び・曲の場所を 1 つの JSON にまとめる
struct ProjectFile: Codable, Equatable {
    static let fileExtension = "ground"
    static let currentVersion = 1

    var version = ProjectFile.currentVersion
    var bpm: Double
    var beatsPerBar: Int
    var downbeatSeconds: Double
    var barCount: Int
    var clips: [SceneClip]
    /// 曲の音声ファイルの場所と頭合わせ
    var audio: AudioTrack.Reference?

    /// Info.plist で宣言しているファイルの種類
    static let typeIdentifier = "com.ryosukeokayama.ground.project"

    static var contentType: UTType {
        UTType(typeIdentifier) ?? UTType(filenameExtension: fileExtension, conformingTo: .json) ?? .json
    }
}

extension ProjectFile {
    /// 古いファイルにない項目は初期値にする
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        bpm = try container.decodeIfPresent(Double.self, forKey: .bpm) ?? 128
        beatsPerBar = try container.decodeIfPresent(Int.self, forKey: .beatsPerBar) ?? 4
        downbeatSeconds = try container.decodeIfPresent(Double.self, forKey: .downbeatSeconds) ?? 0
        barCount = try container.decodeIfPresent(Int.self, forKey: .barCount) ?? 64
        clips = try container.decodeIfPresent([SceneClip].self, forKey: .clips) ?? []
        audio = try container.decodeIfPresent(AudioTrack.Reference.self, forKey: .audio)
    }
}

enum ProjectFileError: LocalizedError {
    case newerVersion(Int)

    var errorDescription: String? {
        switch self {
        case .newerVersion(let version):
            "This project was saved by a newer version of Ground (format \(version))."
        }
    }
}

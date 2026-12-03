import Foundation
import UniformTypeIdentifiers

/// 1 曲分のプロジェクト(.ground)。テンポ・トラック(映像と歌詞)・点滅・曲の場所を 1 つの JSON にまとめる
struct ProjectFile: Codable, Equatable {
    static let fileExtension = "ground"
    /// 2: Tidy TL と同じタイムライン(トラック・レーン・リージョン)にした形式
    static let currentVersion = 2

    var version = ProjectFile.currentVersion
    var bpm: Double
    var beatsPerBar: Int
    var beatUnit: Int
    var isCycleEnabled: Bool
    var cycleStartBeat: Double
    var cycleEndBeat: Double
    var tracks: [Track]
    var tempoPoints: [AutomationPoint]
    /// 点滅の速さのオートメーション(値は FlashRate の段)
    var flashPoints: [AutomationPoint]
    var flashMode: FlashMode
    var flashStrength: Double
    /// 曲の音声ファイルの場所と頭合わせ
    var audio: AudioTrack.Reference?
    var barCount: Int

    /// Info.plist で宣言しているファイルの種類
    static let typeIdentifier = "com.ryosukeokayama.ground.project"

    static var contentType: UTType {
        UTType(typeIdentifier) ?? UTType(filenameExtension: fileExtension, conformingTo: .json) ?? .json
    }

    /// 新規プロジェクト(映像トラック 1 本・歌詞トラック 1 本)
    @MainActor
    static var empty: ProjectFile {
        ProjectFile(bpm: 120, beatsPerBar: 4, beatUnit: 4, isCycleEnabled: false, cycleStartBeat: 0, cycleEndBeat: 16,
                    tracks: TimelineStore.defaultTracks, tempoPoints: [], flashPoints: [], flashMode: .white, flashStrength: 1,
                    audio: nil, barCount: 128)
    }
}

extension ProjectFile {
    /// 古いファイルにない項目は初期値にする
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        bpm = try container.decodeIfPresent(Double.self, forKey: .bpm) ?? 128
        beatsPerBar = try container.decodeIfPresent(Int.self, forKey: .beatsPerBar) ?? 4
        beatUnit = try container.decodeIfPresent(Int.self, forKey: .beatUnit) ?? 4
        isCycleEnabled = try container.decodeIfPresent(Bool.self, forKey: .isCycleEnabled) ?? false
        cycleStartBeat = try container.decodeIfPresent(Double.self, forKey: .cycleStartBeat) ?? 0
        cycleEndBeat = try container.decodeIfPresent(Double.self, forKey: .cycleEndBeat) ?? 16
        tracks = try container.decodeIfPresent([Track].self, forKey: .tracks) ?? []
        tempoPoints = try container.decodeIfPresent([AutomationPoint].self, forKey: .tempoPoints) ?? []
        flashPoints = try container.decodeIfPresent([AutomationPoint].self, forKey: .flashPoints) ?? []
        flashMode = try container.decodeIfPresent(FlashMode.self, forKey: .flashMode) ?? .white
        flashStrength = try container.decodeIfPresent(Double.self, forKey: .flashStrength) ?? 1
        audio = try container.decodeIfPresent(AudioTrack.Reference.self, forKey: .audio)
        barCount = try container.decodeIfPresent(Int.self, forKey: .barCount) ?? 128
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

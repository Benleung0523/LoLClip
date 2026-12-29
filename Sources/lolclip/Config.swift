import Foundation

/// Settings shared by the app and the command-line tool.
/// Stored as JSON in ~/Library/Application Support/LoLClip/config.json.
struct Config: Codable, Equatable {
    var outDir = "~/Movies/LoLClips"
    /// Recording height in pixels; 0 means the display's native resolution.
    var height = 1080
    var fps = 60
    /// Seconds kept before and after an automatic event.
    var pre = 15.0
    var post = 8.0
    var keepFull = false
    /// false: only League's windows and audio. true: the whole display and all system audio.
    var wholeScreen = false
    var events = ["kill", "death", "assist", "multikill", "objective"]
    /// Video bitrate of the cut clips (ffmpeg syntax).
    var bitrate = "16M"
    /// Global hotkey that saves the last `manualPre` seconds, e.g. "ctrl+opt+c". Empty disables it.
    var hotkey = "ctrl+opt+c"
    var manualPre = 30.0

    init() {}

    // Missing keys fall back to defaults so old config files keep working.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        outDir = try c.decodeIfPresent(String.self, forKey: .outDir) ?? d.outDir
        height = try c.decodeIfPresent(Int.self, forKey: .height) ?? d.height
        fps = try c.decodeIfPresent(Int.self, forKey: .fps) ?? d.fps
        pre = try c.decodeIfPresent(Double.self, forKey: .pre) ?? d.pre
        post = try c.decodeIfPresent(Double.self, forKey: .post) ?? d.post
        keepFull = try c.decodeIfPresent(Bool.self, forKey: .keepFull) ?? d.keepFull
        wholeScreen = try c.decodeIfPresent(Bool.self, forKey: .wholeScreen) ?? d.wholeScreen
        events = try c.decodeIfPresent([String].self, forKey: .events) ?? d.events
        bitrate = try c.decodeIfPresent(String.self, forKey: .bitrate) ?? d.bitrate
        hotkey = try c.decodeIfPresent(String.self, forKey: .hotkey) ?? d.hotkey
        manualPre = try c.decodeIfPresent(Double.self, forKey: .manualPre) ?? d.manualPre
    }

    var outURL: URL { URL(fileURLWithPath: (outDir as NSString).expandingTildeInPath) }

    static var fileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LoLClip/config.json")
    }

    static func load() -> Config {
        guard let data = try? Data(contentsOf: fileURL),
              let c = try? JSONDecoder().decode(Config.self, from: data) else { return Config() }
        return c
    }

    func save() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(self) else { return }
        try? FileManager.default.createDirectory(at: Config.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: Config.fileURL, options: .atomic)
    }
}

/// Two LoLClip processes recording at once break each other's recording, so only one may run the engine.
/// Returns false when another instance already holds the lock.
func acquireSingleInstanceLock() -> Bool {
    let url = Config.fileURL.deletingLastPathComponent().appendingPathComponent("lock")
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let fd = open(url.path, O_CREAT | O_RDWR, 0o644)
    guard fd >= 0 else { return true }
    return flock(fd, LOCK_EX | LOCK_NB) == 0 // held until the process exits
}

/// Where the game serves the Live Client Data API. Overridable for testing against a mock.
let liveClientBase = ProcessInfo.processInfo.environment["LOLCLIP_API"] ?? "https://127.0.0.1:2999"

/// Picks the English or Traditional Chinese string from the system language.
func L(_ en: String, _ zh: String) -> String {
    (Locale.preferredLanguages.first ?? "en").hasPrefix("zh") ? zh : en
}

func tilde(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }

var guiLog: ((String) -> Void)?

func log(_ msg: String) {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss"
    let line = "[\(f.string(from: Date()))] \(msg)"
    guiLog?(line)
    print(line)
    fflush(stdout)
}

func die(_ msg: String) -> Never {
    FileHandle.standardError.write((msg + "\n").data(using: .utf8)!)
    exit(1)
}

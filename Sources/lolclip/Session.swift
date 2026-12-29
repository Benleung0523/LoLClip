import AVFoundation
import Foundation

// MARK: - Cutting

func findFFmpeg() -> String? {
    if ProcessInfo.processInfo.environment["LOLCLIP_NO_FFMPEG"] != nil { return nil }
    let env = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map { String($0) + "/ffmpeg" }
    return (env + ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"]).first { FileManager.default.isExecutableFile(atPath: $0) }
}

private func cutWithFFmpeg(_ ffmpeg: String, full: URL, clip: Clip, to out: URL, bitrate: String) -> Bool {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: ffmpeg)
    p.arguments = ["-hide_banner", "-loglevel", "error", "-y",
                   "-ss", String(format: "%.3f", clip.start), "-i", full.path,
                   "-t", String(format: "%.3f", clip.end - clip.start),
                   "-c:v", "h264_videotoolbox", "-b:v", bitrate, "-pix_fmt", "yuv420p",
                   "-c:a", "aac", "-b:a", "160k", "-movflags", "+faststart", out.path]
    p.standardInput = FileHandle.nullDevice
    do { try p.run() } catch { return false }
    p.waitUntilExit()
    return p.terminationStatus == 0
}

/// Built-in fallback when ffmpeg is not installed (no bitrate control).
private func cutWithAVFoundation(full: URL, clip: Clip, to out: URL) async -> Bool {
    guard let export = AVAssetExportSession(asset: AVURLAsset(url: full), presetName: AVAssetExportPresetHighestQuality) else { return false }
    export.timeRange = CMTimeRange(start: CMTime(seconds: clip.start, preferredTimescale: 600),
                                   duration: CMTime(seconds: clip.end - clip.start, preferredTimescale: 600))
    try? FileManager.default.removeItem(at: out)
    do { try await export.export(to: out, as: .mp4); return true } catch { return false }
}

func cut(full: URL, clip: Clip, to out: URL, bitrate: String) async -> Bool {
    if let ff = findFFmpeg() { return cutWithFFmpeg(ff, full: full, clip: clip, to: out, bitrate: bitrate) }
    return await cutWithAVFoundation(full: full, clip: clip, to: out)
}

// MARK: - One recorded game

final class GameSession {
    let cfg: Config
    let recorder = Recorder()
    let full: URL
    let dir: URL
    let stamp: String
    var champion = "LoL"
    var endAt: Date?
    private let lock = NSLock()
    private var marks: [Mark] = []
    private var lastEventID = -1
    private var lastGameTime = 0.0

    var markCount: Int { lock.withLock { marks.count } }

    init(cfg: Config) throws {
        self.cfg = cfg
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        dir = cfg.outURL.appendingPathComponent(f.string(from: Date()))
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        f.dateFormat = "yyyy-MM-dd_HHmmss"
        stamp = f.string(from: Date())
        full = dir.appendingPathComponent("\(stamp)_full.mp4")
        if let free = try? dir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
           free < 10_000_000_000 {
            log("warning: only \(free / 1_000_000_000) GB free on the clips disk")
        }
    }

    private var sidecar: URL { full.deletingPathExtension().appendingPathExtension("json") }

    func add(_ mark: Mark) {
        let data = lock.withLock { () -> Data? in
            marks.append(mark)
            return try? JSONEncoder().encode(marks)
        }
        // Sidecar so clips can still be cut by hand if the tool dies mid-game.
        try? data?.write(to: sidecar)
    }

    /// Hotkey: keep the last `manualPre` seconds.
    func manualMark() {
        let t = recorder.elapsed
        guard t > 0 else { return }
        let gt = lock.withLock { lastGameTime }
        add(Mark(videoTime: t, gameTime: gt, label: "Manual", priority: 35, pre: cfg.manualPre, post: 2))
        log("  Manual clip at \(mmss(gt))")
    }

    func ingest(_ game: [String: Any]) {
        let gameTime = ((game["gameData"] as? [String: Any])?["gameTime"] as? Double) ?? 0
        let offset = recorder.elapsed - gameTime // video time = game time + offset
        lock.withLock { lastGameTime = gameTime }

        var me = Set<String>()
        if let ap = game["activePlayer"] as? [String: Any] {
            for k in ["riotIdGameName", "summonerName", "riotId"] {
                if let v = ap[k] as? String, !v.isEmpty { me.insert(baseName(v)) }
            }
        }
        if champion == "LoL", let players = game["allPlayers"] as? [[String: Any]] {
            let mine = players.first { p in
                ["riotIdGameName", "summonerName", "riotId"].contains { me.contains(baseName(p[$0] as? String ?? "\u{0}")) }
            }
            if let c = mine?["championName"] as? String, !c.isEmpty {
                champion = c.replacingOccurrences(of: "[^A-Za-z0-9]", with: "", options: .regularExpression)
            }
        }

        let events = ((game["events"] as? [String: Any])?["Events"] as? [[String: Any]]) ?? []
        for e in events {
            let id = (e["EventID"] as? Int) ?? -1
            guard id > lastEventID else { continue }
            lastEventID = id
            let t = (e["EventTime"] as? Double) ?? gameTime
            if e["EventName"] as? String == "GameEnd", endAt == nil {
                endAt = Date().addingTimeInterval(10)
                log("game ended, wrapping up in 10 s")
            }
            guard let (label, prio) = classify(e, me: me, kinds: Set(cfg.events)) else { continue }
            let vt = t + offset
            guard vt > 0 else { continue } // happened before we started recording
            add(Mark(videoTime: vt, gameTime: t, label: label, priority: prio))
            log("  \(label) at \(mmss(t))")
        }
    }

    func finish() async {
        let duration = recorder.elapsed
        await recorder.stop()
        let all = lock.withLock { marks }
        let clips = buildClips(all, pre: cfg.pre, post: cfg.post, duration: duration)
        guard FileManager.default.fileExists(atPath: full.path) else { log("no recording file was written"); return }
        if clips.isEmpty {
            log("no clip-worthy events this game")
        } else {
            log("cutting \(clips.count) clip(s)…")
            var ok = true
            for c in clips {
                let out = dir.appendingPathComponent("\(stamp)_\(champion)_\(mmss(c.gameTime))_\(c.label).mp4")
                if await cut(full: full, clip: c, to: out, bitrate: cfg.bitrate) {
                    log("  ✓ \(tilde(out.path))")
                } else {
                    ok = false
                    log("  ✗ failed: \(out.lastPathComponent)")
                }
            }
            if !ok { log("kept the full recording because a cut failed: \(tilde(full.path))"); return }
        }
        if cfg.keepFull {
            log("full match: \(tilde(full.path))")
        } else {
            try? FileManager.default.removeItem(at: full)
            try? FileManager.default.removeItem(at: sidecar)
        }
    }
}

// MARK: - Engine

/// Waits for games, records each one, cuts its clips, repeats.
final class Engine {
    static let shared = Engine()
    var config = Config.load()
    private(set) var current: GameSession?
    private var stopping = false

    var isRecording: Bool { current != nil }

    var status: String {
        guard let s = current else { return L("Waiting for a game", "等待對局") }
        let t = Int(s.recorder.elapsed)
        return String(format: L("Recording %d:%02d · %d event(s)", "錄影中 %d:%02d · %d 個事件"), t / 60, t % 60, s.markCount)
    }

    func manualMark() {
        // No sound feedback: starting audio playback while the capture stream runs can block the main thread.
        current?.manualMark()
    }

    /// Finishes the current recording (cutting its clips) and stops the loop.
    func shutdown() async {
        stopping = true
        if let s = current {
            current = nil
            log("stopping — finishing the current recording")
            await s.finish()
        }
    }

    func run() async {
        log("waiting for a League game… clips go to \(tilde(config.outURL.path))")
        var misses = 0
        var ignoreUntilGone = false
        var failures = 0 // recordings that broke during the current match
        while !stopping {
            let game = await fetchGame()
            if stopping { break }
            if let game {
                misses = 0
                if current == nil, !ignoreUntilGone {
                    do {
                        let s = try GameSession(cfg: config)
                        try await s.recorder.start(to: s.full, cfg: s.cfg)
                        if stopping { await s.recorder.stop(); break }
                        current = s
                        log("game detected — recording (\(s.recorder.describe))")
                    } catch {
                        log("could not start recording: \(error.localizedDescription) — retrying")
                    }
                }
                current?.ingest(game)
            } else {
                misses += 1
                if misses >= 3 { ignoreUntilGone = false; failures = 0 }
            }
            if let s = current {
                let ended = s.endAt.map { Date() >= $0 } ?? false
                let err = s.recorder.failed
                if err != nil || ended || misses >= 5 {
                    current = nil
                    if let err { log("recording stopped: \(err)") }
                    await s.finish()
                    // A broken recording is restarted for the rest of the match, but not forever.
                    if err != nil { failures += 1 }
                    ignoreUntilGone = ended || failures >= 3
                    if !stopping { log("waiting for the next game…") }
                }
            }
            try? await Task.sleep(nanoseconds: current == nil ? 3_000_000_000 : 1_000_000_000)
        }
    }

    /// Records 10 s and cuts one clip: checks permission, capture and audio without a game.
    func selfTest() async -> Bool {
        do {
            var tc = config
            tc.pre = 4; tc.post = 4
            let s = try GameSession(cfg: tc)
            try await s.recorder.start(to: s.full, cfg: tc)
            log("test: recording 10 s (\(s.recorder.describe)) — play some sound to check audio")
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            s.champion = "Test"
            s.add(Mark(videoTime: 5, gameTime: 5, label: "Test", priority: 1))
            await s.finish()
            return true
        } catch {
            log("test failed: \(error.localizedDescription)")
            return false
        }
    }
}

// LoLClip — automatic League of Legends highlight clips on macOS.
// Events come from Riot's official Live Client Data API (127.0.0.1:2999),
// video and game audio from ScreenCaptureKit. No injection, no memory reading.

import AppKit
import CoreGraphics

let usage = """
lolclip — automatic League of Legends highlight clips on macOS

usage: lolclip [options]     wait for games, record, cut clips when each game ends
       lolclip test          record 10 s and cut one clip (checks permission and audio)
       lolclip config        print the settings file path and the current settings

Options override the saved settings for this run only:
  --out DIR          clips folder (default ~/Movies/LoLClips)
  --height N         recording height in pixels, 0 = native (default 1080)
  --fps N            frames per second (default 60)
  --pre SEC          seconds kept before an event (default 15)
  --post SEC         seconds kept after an event (default 8)
  --events LIST      comma list of: \(allEventKinds.joined(separator: ","))
  --keep-full        also keep the full match recording
  --whole-screen     record the whole display and all system audio
  --league-only      record only League's windows and audio (default)
  --hotkey KEYS      manual clip hotkey, e.g. ctrl+opt+c or f9; "" disables it
  --manual-pre SEC   seconds saved by the manual clip hotkey (default 30)
  --bitrate RATE     clip video bitrate, ffmpeg syntax (default 16M)
"""

enum Command { case run, test, printConfig }

func parseArgs(_ config: inout Config) -> Command {
    var cmd = Command.run
    var a = Array(CommandLine.arguments.dropFirst())
    func value(_ flag: String) -> String {
        guard !a.isEmpty else { die("\(flag) needs a value") }
        return a.removeFirst()
    }
    func number(_ flag: String) -> Double {
        let v = value(flag)
        guard let n = Double(v), n >= 0 else { die("\(flag): \"\(v)\" is not a number") }
        return n
    }
    while !a.isEmpty {
        let f = a.removeFirst()
        switch f {
        case "test": cmd = .test
        case "config": cmd = .printConfig
        case "--out": config.outDir = value(f)
        case "--height": config.height = Int(number(f))
        case "--fps": config.fps = max(1, Int(number(f)))
        case "--pre": config.pre = number(f)
        case "--post": config.post = number(f)
        case "--manual-pre": config.manualPre = number(f)
        case "--events":
            let list = value(f).split(separator: ",").map { $0.lowercased() }
            if let bad = list.first(where: { !allEventKinds.contains($0) }) { die("--events: unknown kind \"\(bad)\"") }
            config.events = list
        case "--keep-full": config.keepFull = true
        case "--whole-screen": config.wholeScreen = true
        case "--league-only": config.wholeScreen = false
        case "--hotkey":
            let v = value(f)
            if !v.isEmpty, parseHotkey(v) == nil { die("--hotkey: \"\(v)\" not understood (try ctrl+opt+c or f9)") }
            config.hotkey = v
        case "--bitrate": config.bitrate = value(f)
        case "-h", "--help": print(usage); exit(0)
        default: die("unknown option \(f)\n\n\(usage)")
        }
    }
    return cmd
}

let app = NSApplication.shared

// Inside LoLClip.app → window and Dock icon. Otherwise a plain command-line tool.
if Bundle.main.bundlePath.hasSuffix(".app") {
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
    exit(0)
}

let engine = Engine.shared
let command = parseArgs(&engine.config)

if command == .printConfig {
    print(Config.fileURL.path)
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    print(String(data: try! enc.encode(engine.config), encoding: .utf8)!)
    exit(0)
}

if !CGPreflightScreenCaptureAccess() {
    CGRequestScreenCaptureAccess()
    die("""
    Screen Recording permission is missing.
    System Settings → Privacy & Security → Screen & System Audio Recording → enable the terminal app you run lolclip from, then restart that terminal and run lolclip again.
    """)
}

signal(SIGINT, SIG_IGN)
signal(SIGTERM, SIG_IGN)
var interrupted = false
let signalSources: [DispatchSourceSignal] = [SIGINT, SIGTERM].map { sig in
    let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    src.setEventHandler {
        if interrupted { exit(1) } // second Ctrl-C: give up waiting
        interrupted = true
        Task { await engine.shutdown(); exit(0) }
    }
    src.resume()
    return src
}

if command == .run, !acquireSingleInstanceLock() {
    die("LoLClip is already running (the app or another lolclip). Quit it first.")
}

if command == .test {
    Task { exit(await engine.selfTest() ? 0 : 1) }
} else {
    Hotkey.shared.onPress = { engine.manualMark() }
    if !engine.config.hotkey.isEmpty {
        if Hotkey.shared.register(engine.config.hotkey) {
            log("manual clip hotkey: \(engine.config.hotkey) (saves the last \(Int(engine.config.manualPre)) s)")
        } else {
            log("could not register hotkey \"\(engine.config.hotkey)\"")
        }
    }
    Task { await engine.run() }
}

// An NSApplication loop (no Dock icon) so the global hotkey is delivered.
app.setActivationPolicy(.accessory)
app.run()

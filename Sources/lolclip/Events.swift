import Foundation

let allEventKinds = ["kill", "death", "assist", "multikill", "objective", "structure"]

/// A moment worth clipping, on the recording's timeline.
struct Mark: Codable, Equatable {
    var videoTime: Double
    var gameTime: Double
    var label: String
    var priority: Int
    /// Per-mark window; nil uses the configured seconds before/after.
    var pre: Double?
    var post: Double?
}

struct Clip: Equatable {
    var start: Double
    var end: Double
    var label: String
    var gameTime: Double
}

/// "Name#TAG" → "Name". Event fields carry the bare game name.
func baseName(_ s: String) -> String { String(s.split(separator: "#").first ?? "") }

/// Turns one Live Client Data event into a label and priority if it involves the active player.
func classify(_ e: [String: Any], me: Set<String>, kinds: Set<String>) -> (label: String, priority: Int)? {
    func mine(_ key: String) -> Bool {
        let v = baseName(e[key] as? String ?? "")
        return !v.isEmpty && me.contains(v)
    }
    let assisted = ((e["Assisters"] as? [String]) ?? []).contains { me.contains(baseName($0)) }
    let name = e["EventName"] as? String ?? ""
    switch name {
    case "ChampionKill":
        if mine("KillerName"), kinds.contains("kill") { return ("Kill", 40) }
        if mine("VictimName"), kinds.contains("death") { return ("Death", 20) }
        if assisted, kinds.contains("assist") { return ("Assist", 10) }
    case "Multikill":
        guard mine("KillerName"), kinds.contains("multikill") else { return nil }
        let n = (e["KillStreak"] as? Int) ?? Int(e["KillStreak"] as? String ?? "") ?? 2
        switch n {
        case ...2: return ("DoubleKill", 60)
        case 3: return ("TripleKill", 80)
        case 4: return ("QuadraKill", 90)
        default: return ("PentaKill", 100)
        }
    case "FirstBlood":
        if mine("Recipient"), kinds.contains("kill") { return ("FirstBlood", 45) }
    case "Ace":
        if mine("Acer"), kinds.contains("kill") { return ("Ace", 55) }
    case "DragonKill", "BaronKill", "HeraldKill":
        guard kinds.contains("objective"), mine("KillerName") || assisted else { return nil }
        let what = name.replacingOccurrences(of: "Kill", with: "")
        if (e["Stolen"] as? String)?.lowercased() == "true", mine("KillerName") { return (what + "Steal", 75) }
        return (what, name == "BaronKill" ? 50 : 30)
    case "TurretKilled", "InhibKilled":
        guard kinds.contains("structure"), mine("KillerName") || assisted else { return nil }
        return name == "TurretKilled" ? ("Turret", 15) : ("Inhibitor", 25)
    default: break
    }
    return nil
}

/// Merges overlapping windows into clips; each clip is named after its highest-priority mark.
func buildClips(_ marks: [Mark], pre: Double, post: Double, duration: Double) -> [Clip] {
    var clips: [Clip] = []
    var best = 0
    for m in marks.sorted(by: { $0.videoTime < $1.videoTime }) {
        let s = max(0, m.videoTime - (m.pre ?? pre)), e = min(duration, m.videoTime + (m.post ?? post))
        guard e - s > 1 else { continue }
        if var last = clips.last, s <= last.end {
            last.end = max(last.end, e)
            if m.priority > best { best = m.priority; last.label = m.label }
            clips[clips.count - 1] = last
        } else {
            clips.append(Clip(start: s, end: e, label: m.label, gameTime: m.gameTime))
            best = m.priority
        }
    }
    return clips
}

func mmss(_ t: Double) -> String { String(format: "%02dm%02ds", Int(t) / 60, Int(t) % 60) }

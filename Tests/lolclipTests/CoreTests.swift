import Foundation
import Testing
@testable import lolclip

private let me: Set<String> = ["Player"]
private let all = Set(allEventKinds)

@Suite struct ClassifyTests {
    @Test func killDeathAssist() {
        let kill: [String: Any] = ["EventName": "ChampionKill", "KillerName": "Player", "VictimName": "Foe", "Assisters": [String]()]
        let death: [String: Any] = ["EventName": "ChampionKill", "KillerName": "Foe", "VictimName": "Player", "Assisters": [String]()]
        let assist: [String: Any] = ["EventName": "ChampionKill", "KillerName": "Ally", "VictimName": "Foe", "Assisters": ["Player"]]
        let other: [String: Any] = ["EventName": "ChampionKill", "KillerName": "Ally", "VictimName": "Foe", "Assisters": ["Ally2"]]
        #expect(classify(kill, me: me, kinds: all)?.label == "Kill")
        #expect(classify(death, me: me, kinds: all)?.label == "Death")
        #expect(classify(assist, me: me, kinds: all)?.label == "Assist")
        #expect(classify(other, me: me, kinds: all) == nil)
    }

    @Test func disabledKindsAreSkipped() {
        let death: [String: Any] = ["EventName": "ChampionKill", "KillerName": "Foe", "VictimName": "Player"]
        #expect(classify(death, me: me, kinds: ["kill"]) == nil)
    }

    @Test func riotIdTagIsIgnored() {
        let kill: [String: Any] = ["EventName": "ChampionKill", "KillerName": "Player#NA1", "VictimName": "Foe"]
        #expect(classify(kill, me: me, kinds: all)?.label == "Kill")
    }

    @Test func multikills() {
        func mk(_ n: Int) -> String? {
            classify(["EventName": "Multikill", "KillerName": "Player", "KillStreak": n], me: me, kinds: all)?.label
        }
        #expect(mk(2) == "DoubleKill")
        #expect(mk(3) == "TripleKill")
        #expect(mk(4) == "QuadraKill")
        #expect(mk(5) == "PentaKill")
        #expect(classify(["EventName": "Multikill", "KillerName": "Foe", "KillStreak": 5], me: me, kinds: all) == nil)
    }

    @Test func objectivesAndSteals() {
        let baron: [String: Any] = ["EventName": "BaronKill", "KillerName": "Ally", "Assisters": ["Player"], "Stolen": "False"]
        let steal: [String: Any] = ["EventName": "DragonKill", "KillerName": "Player", "Assisters": [String](), "Stolen": "True"]
        #expect(classify(baron, me: me, kinds: all)?.label == "Baron")
        #expect(classify(steal, me: me, kinds: all)?.label == "DragonSteal")
    }

    @Test func structuresAreOptIn() {
        let turret: [String: Any] = ["EventName": "TurretKilled", "KillerName": "Player", "Assisters": [String]()]
        #expect(classify(turret, me: me, kinds: Set(Config().events)) == nil)
        #expect(classify(turret, me: me, kinds: all)?.label == "Turret")
    }
}

@Suite struct ClipTests {
    private func mark(_ t: Double, _ label: String, _ prio: Int, pre: Double? = nil, post: Double? = nil) -> Mark {
        Mark(videoTime: t, gameTime: t, label: label, priority: prio, pre: pre, post: post)
    }

    @Test func overlappingMarksMergeAndTakeTheBestLabel() {
        let clips = buildClips([mark(100, "Kill", 40), mark(105, "TripleKill", 80), mark(200, "Death", 20)],
                               pre: 15, post: 8, duration: 1000)
        #expect(clips == [
            Clip(start: 85, end: 113, label: "TripleKill", gameTime: 100),
            Clip(start: 185, end: 208, label: "Death", gameTime: 200),
        ])
    }

    @Test func windowsAreClampedToTheRecording() {
        let clips = buildClips([mark(5, "Kill", 40), mark(298, "Kill", 40)], pre: 15, post: 8, duration: 300)
        #expect(clips.first?.start == 0)
        #expect(clips.last?.end == 300)
    }

    @Test func manualMarksUseTheirOwnWindow() {
        let clips = buildClips([mark(100, "Manual", 35, pre: 30, post: 2)], pre: 15, post: 8, duration: 1000)
        #expect(clips == [Clip(start: 70, end: 102, label: "Manual", gameTime: 100)])
    }

    @Test func aLaterWeakerMarkDoesNotRenameTheClip() {
        let clips = buildClips([mark(100, "PentaKill", 100), mark(104, "Death", 20)], pre: 15, post: 8, duration: 1000)
        #expect(clips.count == 1)
        #expect(clips[0].label == "PentaKill")
    }
}

@Suite struct HotkeyTests {
    @Test func parses() {
        #expect(parseHotkey("ctrl+opt+c")?.keyCode == 8)
        #expect(parseHotkey("Cmd + Shift + F9") != nil)
        #expect(parseHotkey("f9")?.modifiers == 0)
    }

    @Test func rejectsBareLettersAndUnknownKeys() {
        #expect(parseHotkey("c") == nil)
        #expect(parseHotkey("f") == nil)
        #expect(parseHotkey("ctrl+banana") == nil)
        #expect(parseHotkey("hyper+c") == nil)
        #expect(parseHotkey("") == nil)
    }
}

@Suite struct ConfigTests {
    @Test func missingKeysFallBackToDefaults() throws {
        let c = try JSONDecoder().decode(Config.self, from: Data(#"{"fps": 30, "events": ["kill"]}"#.utf8))
        #expect(c.fps == 30)
        #expect(c.events == ["kill"])
        #expect(c.height == Config().height)
        #expect(c.hotkey == Config().hotkey)
    }

    @Test func roundTrips() throws {
        var c = Config()
        c.wholeScreen = true
        c.manualPre = 45
        let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(c))
        #expect(back == c)
    }
}

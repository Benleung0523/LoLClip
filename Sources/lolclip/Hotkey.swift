import Carbon.HIToolbox
import Foundation

private let keyCodes: [String: UInt32] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
    "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "9": 25, "7": 26,
    "8": 28, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46,
    "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101, "f10": 109,
    "f11": 103, "f12": 111,
]

private let modifierBits: [String: UInt32] = [
    "cmd": UInt32(cmdKey), "command": UInt32(cmdKey),
    "shift": UInt32(shiftKey),
    "opt": UInt32(optionKey), "option": UInt32(optionKey), "alt": UInt32(optionKey),
    "ctrl": UInt32(controlKey), "control": UInt32(controlKey),
]

/// Parses "ctrl+opt+c" or "f9". Letters and digits need at least one modifier so typing is not hijacked.
func parseHotkey(_ spec: String) -> (keyCode: UInt32, modifiers: UInt32)? {
    let parts = spec.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
    guard let key = parts.last, let code = keyCodes[key] else { return nil }
    var mods: UInt32 = 0
    for p in parts.dropLast() {
        guard let bit = modifierBits[p] else { return nil }
        mods |= bit
    }
    if mods == 0, !key.hasPrefix("f") || key == "f" { return nil }
    return (code, mods)
}

/// One system-wide hotkey. Needs an NSApplication run loop to deliver presses.
final class Hotkey {
    static let shared = Hotkey()
    var onPress: (() -> Void)?
    private var ref: EventHotKeyRef?
    private var installed = false

    @discardableResult
    func register(_ spec: String) -> Bool {
        if let r = ref { UnregisterEventHotKey(r); ref = nil }
        guard let (code, mods) = parseHotkey(spec) else { return false }
        if !installed {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetEventDispatcherTarget(), { _, _, _ in
                Hotkey.shared.onPress?()
                return noErr
            }, 1, &type, nil, nil)
            installed = true
        }
        let id = EventHotKeyID(signature: OSType(0x4C43_4C50), id: 1) // "LCLP"
        return RegisterEventHotKey(code, mods, id, GetEventDispatcherTarget(), 0, &ref) == noErr
    }
}

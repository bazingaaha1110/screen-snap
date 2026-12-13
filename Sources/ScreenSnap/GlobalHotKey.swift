import AppKit
import Carbon

struct CaptureShortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    static let preferred = CaptureShortcut(keyCode: 8, modifiers: UInt32(controlKey | cmdKey))
    static let fallback = CaptureShortcut(keyCode: 8, modifiers: UInt32(controlKey | cmdKey | shiftKey))

    init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    init(event: NSEvent) {
        keyCode = UInt32(event.keyCode)
        var flags: UInt32 = 0
        if event.modifierFlags.contains(.control) { flags |= UInt32(controlKey) }
        if event.modifierFlags.contains(.option) { flags |= UInt32(optionKey) }
        if event.modifierFlags.contains(.shift) { flags |= UInt32(shiftKey) }
        if event.modifierFlags.contains(.command) { flags |= UInt32(cmdKey) }
        modifiers = flags
    }

    var isValid: Bool {
        modifiers & UInt32(controlKey | optionKey | cmdKey) != 0 && ![36, 48, 49, 51, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63].contains(keyCode)
    }

    var label: String {
        var result = ""
        if modifiers & UInt32(controlKey) != 0 { result += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { result += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { result += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { result += "⌘" }
        return result + (Self.specialNames[keyCode].map { L10n.tr($0) }
                         ?? Self.names[keyCode] ?? L10n.tr("Key %u", keyCode))
    }

    private static let names: [UInt32: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X",
        8: "C", 9: "V", 10: "§", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R",
        16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5",
        24: "=", 25: "9", 26: "7", 27: "−", 28: "8", 29: "0", 30: "]", 31: "O",
        32: "U", 33: "[", 34: "I", 35: "P", 37: "L", 38: "J", 39: "'",
        40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M", 47: ".",
        50: "`", 63: "Fn", 64: "F17", 79: "F18", 80: "F19", 90: "F20", 93: "¥", 94: "_",
        96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9",
        103: "F11", 105: "F13", 106: "F16", 107: "F14", 109: "F10", 111: "F12", 113: "F15",
        118: "F4", 120: "F2", 122: "F1", 123: "←", 124: "→", 125: "↓", 126: "↑",
    ]

    private static let specialNames: [UInt32: String] = [
        36: "Return", 48: "Tab", 49: "Space", 51: "Delete", 53: "Escape",
        54: "Right Command", 55: "Command", 56: "Shift", 57: "Caps Lock", 58: "Option",
        59: "Control", 60: "Right Shift", 61: "Right Option", 62: "Right Control",
        65: "Keypad .", 67: "Keypad ×", 69: "Keypad +", 71: "Keypad Clear",
        72: "Volume Up", 73: "Volume Down", 74: "Mute", 75: "Keypad ÷", 76: "Keypad Enter",
        78: "Keypad −", 81: "Keypad =", 82: "Keypad 0", 83: "Keypad 1", 84: "Keypad 2",
        85: "Keypad 3", 86: "Keypad 4", 87: "Keypad 5", 88: "Keypad 6", 89: "Keypad 7",
        91: "Keypad 8", 92: "Keypad 9", 95: "Keypad ,", 102: "Eisu", 104: "Kana",
        110: "Menu", 114: "Help", 115: "Home", 116: "Page Up", 117: "Forward Delete",
        119: "End", 121: "Page Down",
    ]
}

enum ShortcutFailure: LocalizedError {
    case invalid
    case unavailable(OSStatus)

    var errorDescription: String? {
        switch self {
        case .invalid: return L10n.tr("Use a shortcut with ⌘, ⌃, or ⌥, such as ⌃⌘C.")
        case .unavailable: return L10n.tr("This shortcut is unavailable. Choose a different combination.")
        }
    }
}

final class GlobalHotKey {
    private let id: UInt32
    private var handler: EventHandlerRef?
    private var registration: EventHotKeyRef?
    private(set) var current: CaptureShortcut?
    var action: () -> Void = {}

    init(id: UInt32 = 1) {
        self.id = id
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let userData, let event else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            guard result == noErr, hotKeyID.signature == 0x534E4150 else { return OSStatus(eventNotHandledErr) }
            let manager = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
            guard hotKeyID.id == manager.id else { return OSStatus(eventNotHandledErr) }
            manager.action()
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func register(_ shortcut: CaptureShortcut) throws {
        guard shortcut.isValid else { throw ShortcutFailure.invalid }
        if current == shortcut { return }
        var systemKeys: Unmanaged<CFArray>?
        if CopySymbolicHotKeys(&systemKeys) == noErr,
           let entries = systemKeys?.takeRetainedValue() as? [[String: Any]],
           entries.contains(where: {
               ($0[kHISymbolicHotKeyEnabled as String] as? Bool) == true &&
               ($0[kHISymbolicHotKeyCode as String] as? NSNumber)?.uint32Value == shortcut.keyCode &&
               ($0[kHISymbolicHotKeyModifiers as String] as? NSNumber)?.uint32Value == shortcut.modifiers
           }) {
            throw ShortcutFailure.unavailable(OSStatus(eventHotKeyExistsErr))
        }
        var replacement: EventHotKeyRef?
        let result = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, EventHotKeyID(signature: 0x534E4150, id: id), GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &replacement)
        guard result == noErr, let replacement else { throw ShortcutFailure.unavailable(result) }
        if let registration { UnregisterEventHotKey(registration) }
        registration = replacement
        current = shortcut
    }

    func unregister() {
        if let registration { UnregisterEventHotKey(registration) }
        registration = nil
        current = nil
    }

    deinit {
        if let registration { UnregisterEventHotKey(registration) }
        if let handler { RemoveEventHandler(handler) }
    }
}

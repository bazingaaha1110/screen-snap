import AppKit
import Carbon

// From the repository root, compile and run without a SwiftPM resource bundle:
// swiftc -warnings-as-errors scripts/check-hotkey.swift Sources/ScreenSnap/GlobalHotKey.swift -o /tmp/screen-snap-check-hotkey
// /tmp/screen-snap-check-hotkey

// This standalone check exercises registration and uses the English format
// strings for the labels and errors that normally go through the app's L10n.
enum L10n {
    static func tr(_ key: String, _ arguments: CVarArg...) -> String {
        arguments.isEmpty ? key : String(format: key, arguments: arguments)
    }
}

@main
enum ShortcutIntegrationCheck {
    static func main() throws {
        _ = NSApplication.shared
        let modifiers = UInt32(controlKey | optionKey | shiftKey | cmdKey)
        let a = GlobalHotKey()
        let b = GlobalHotKey()
        let first = CaptureShortcut(keyCode: 103, modifiers: modifiers)
        let second = CaptureShortcut(keyCode: 111, modifiers: modifiers)
        let third = CaptureShortcut(keyCode: 109, modifiers: modifiers)
        try a.register(first)
        do {
            try b.register(first)
            fatalError("An occupied shortcut was incorrectly accepted")
        } catch is ShortcutFailure {}
        precondition(a.current == first)
        try b.register(second)
        do {
            try a.register(second)
            fatalError("A failed replacement was incorrectly accepted")
        } catch is ShortcutFailure {}
        precondition(a.current == first, "Failed replacement lost the previous shortcut")
        try a.register(third)
        try b.register(first)
        precondition(a.current == third && b.current == first)
        try a.register(third)
        var keys: Unmanaged<CFArray>?
        if CopySymbolicHotKeys(&keys) == noErr,
           let entries = keys?.takeRetainedValue() as? [[String: Any]],
           let entry = entries.first(where: {
               guard ($0[kHISymbolicHotKeyEnabled as String] as? Bool) == true,
                     let code = $0[kHISymbolicHotKeyCode as String] as? NSNumber,
                     let modifiers = $0[kHISymbolicHotKeyModifiers as String] as? NSNumber else { return false }
               return CaptureShortcut(keyCode: code.uint32Value, modifiers: modifiers.uint32Value).isValid
           }),
           let code = entry[kHISymbolicHotKeyCode as String] as? NSNumber,
           let modifiers = entry[kHISymbolicHotKeyModifiers as String] as? NSNumber {
            do {
                try a.register(CaptureShortcut(keyCode: code.uint32Value, modifiers: modifiers.uint32Value))
                fatalError("An enabled system shortcut was incorrectly accepted")
            } catch is ShortcutFailure {}
            precondition(a.current == third)
            print("PASS: enabled system shortcut rejected; original shortcut preserved")
        }
        print("PASS: exclusive registration, occupied-key rejection, transactional preservation, release and same-key registration")
    }
}

import Foundation
import TinycastProtocol

/// Validates extension action shortcuts against Tinycast's exact rules.
public enum ShortcutPolicy {
    private static let commandReserved: Set<String> = [
        "K", "P", "A", "C", "H", "M", "Q", "V", "W", "X", "Z", ",", "."
    ]
    private static let commandShiftReserved: Set<String> = ["Z"]
    private static let controlReserved: Set<String> = [
        "N", "P", "A", "B", "D", "E", "F", "H", "K", "T", "U", "W"
    ]

    public static func isLegal(_ shortcut: ExtensionUI.Shortcut) -> Bool {
        let modifiers = Set(shortcut.modifiers)
        guard modifiers.contains(.command) || modifiers.contains(.control) else {
            return false
        }
        guard modifiers.count == shortcut.modifiers.count else {
            return false
        }
        guard shortcut.key.utf8.count == 1, let byte = shortcut.key.utf8.first else {
            return false
        }
        // Single printable ASCII character (excluding space and control characters).
        guard (0x21...0x7E).contains(byte) else {
            return false
        }

        let upper = shortcut.key.uppercased()
        if modifiers == [.command], commandReserved.contains(upper) {
            return false
        }
        if modifiers == [.command, .shift], commandShiftReserved.contains(upper) {
            return false
        }
        if modifiers == [.control], controlReserved.contains(upper) {
            return false
        }
        return true
    }

    public static func validated(_ shortcut: ExtensionUI.Shortcut) -> ExtensionUI.Shortcut? {
        isLegal(shortcut) ? shortcut : nil
    }
}

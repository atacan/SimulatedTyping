#if os(macOS)
import Carbon.HIToolbox
import Foundation
import SimulatedTypingCore

/// One key press with the modifiers held during it.
public struct KeyStroke: Sendable, Hashable {
    public var keyCode: UInt16
    public var modifiers: KeyModifiers

    public init(keyCode: UInt16, modifiers: KeyModifiers = []) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public static let returnKey = KeyStroke(keyCode: UInt16(kVK_Return))
    public static let tab = KeyStroke(keyCode: UInt16(kVK_Tab))
    public static let space = KeyStroke(keyCode: UInt16(kVK_Space))
    public static let backspace = KeyStroke(keyCode: UInt16(kVK_Delete))
}

/// A map from characters to the key presses that type them on one keyboard layout.
///
/// Built by asking the layout what each key produces with no modifier, Shift, Option and
/// Shift+Option, including two-stroke dead key sequences (such as Option+E then E for `é`
/// on a US layout).
public struct KeyboardLayout: Sendable {
    /// The input source identifier, for example `com.apple.keylayout.US`.
    public let identifier: String
    private let sequences: [Character: [KeyStroke]]
    /// Where each character sits on the physical keyboard.
    public let geometry: GridKeyGeometry

    /// The key presses that type `character`, or `nil` if the layout has no key for it.
    /// Most characters need one stroke; characters composed with a dead key need two.
    public func strokes(for character: Character) -> [KeyStroke]? {
        if let known = sequences[character] { return known }
        if character.isNewline { return [.returnKey] }
        return nil
    }

    /// Every character this layout can type.
    public var characters: Set<Character> { Set(sequences.keys) }

    /// The layout of the keyboard input source that is active right now.
    ///
    /// Returns `nil` if the active source has no key layout data, which is the case for some
    /// input methods; the current ASCII-capable layout is tried as a fallback first.
    @MainActor
    public static func current() -> KeyboardLayout? {
        let candidates = [
            TISCopyCurrentKeyboardLayoutInputSource(),
            TISCopyCurrentASCIICapableKeyboardLayoutInputSource(),
        ]
        for candidate in candidates {
            guard let source = candidate?.takeRetainedValue() else { continue }
            if let layout = KeyboardLayout(inputSource: source) { return layout }
        }
        return nil
    }

    /// The layout with the given input source identifier, if it is installed.
    /// Useful for inspecting a layout other than the active one.
    @MainActor
    public static func named(_ identifier: String) -> KeyboardLayout? {
        let filter = [kTISPropertyInputSourceID as String: identifier] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource],
              let source = list.first
        else { return nil }
        return KeyboardLayout(inputSource: source)
    }

    @MainActor
    init?(inputSource: TISInputSource) {
        guard let rawData = TISGetInputSourceProperty(inputSource, kTISPropertyUnicodeKeyLayoutData) else {
            return nil
        }
        let data = Unmanaged<CFData>.fromOpaque(rawData).takeUnretainedValue() as Data
        var identifier = "unknown"
        if let rawID = TISGetInputSourceProperty(inputSource, kTISPropertyInputSourceID) {
            identifier = Unmanaged<CFString>.fromOpaque(rawID).takeUnretainedValue() as String
        }
        self.init(identifier: identifier, layoutData: data, keyboardType: UInt32(LMGetKbdType()))
    }

    /// Builds the map from raw `UCKeyboardLayout` data.
    public init(identifier: String, layoutData: Data, keyboardType: UInt32) {
        self.identifier = identifier
        let translator = Translator(data: layoutData, keyboardType: keyboardType)

        var sequences: [Character: [KeyStroke]] = [:]
        var grid: [KeyPlacement: Character] = GridKeyGeometry.whitespacePlacements
        var deadKeys: [KeyStroke] = []

        // Direct characters, easiest modifier layer first so each character gets its simplest stroke.
        for modifiers in Self.layers {
            for (keyCode, key) in Self.physicalKeys {
                let stroke = KeyStroke(keyCode: keyCode, modifiers: modifiers)
                switch translator.translate(stroke) {
                case .character(let character):
                    if sequences[character] == nil { sequences[character] = [stroke] }
                    grid[KeyPlacement(key: key, modifiers: modifiers)] = character
                case .deadKey:
                    deadKeys.append(stroke)
                case .nothing:
                    break
                }
            }
        }

        // Characters composed by a dead key followed by a second key.
        var composed: [Character: KeyPlacement] = [:]
        for deadKey in deadKeys {
            for modifiers in [KeyModifiers(), .shift] {
                for (keyCode, key) in Self.physicalKeys {
                    let second = KeyStroke(keyCode: keyCode, modifiers: modifiers)
                    guard let character = translator.translate(second, after: deadKey),
                          sequences[character] == nil
                    else { continue }
                    sequences[character] = [deadKey, second]
                    composed[character] = KeyPlacement(key: key, modifiers: modifiers)
                }
            }
        }

        sequences["\n"] = [.returnKey]
        sequences["\t"] = [.tab]
        if sequences[" "] == nil { sequences[" "] = [.space] }

        self.sequences = sequences
        self.geometry = GridKeyGeometry(characters: grid, additionalPlacements: composed)
    }

    private static let layers: [KeyModifiers] = [[], .shift, .option, [.shift, .option]]

    /// Virtual key codes of the character keys and where they sit. Key codes name physical
    /// positions, so this table is the same for every layout.
    static let physicalKeys: [(keyCode: UInt16, key: PhysicalKey)] = {
        let rows: [(row: Int, firstColumn: Int, codes: [Int])] = [
            (0, -1, [kVK_ANSI_Grave, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6,
                     kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9, kVK_ANSI_0, kVK_ANSI_Minus, kVK_ANSI_Equal]),
            (1, 0, [kVK_ANSI_Q, kVK_ANSI_W, kVK_ANSI_E, kVK_ANSI_R, kVK_ANSI_T, kVK_ANSI_Y, kVK_ANSI_U,
                    kVK_ANSI_I, kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_LeftBracket, kVK_ANSI_RightBracket,
                    kVK_ANSI_Backslash]),
            (2, 0, [kVK_ANSI_A, kVK_ANSI_S, kVK_ANSI_D, kVK_ANSI_F, kVK_ANSI_G, kVK_ANSI_H, kVK_ANSI_J,
                    kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_Semicolon, kVK_ANSI_Quote]),
            // The bottom row starts with the extra key of ISO keyboards, left of Z.
            (3, -1, [kVK_ISO_Section, kVK_ANSI_Z, kVK_ANSI_X, kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_B, kVK_ANSI_N,
                     kVK_ANSI_M, kVK_ANSI_Comma, kVK_ANSI_Period, kVK_ANSI_Slash]),
            (4, 5, [kVK_Space]),
        ]
        var keys: [(UInt16, PhysicalKey)] = []
        for row in rows {
            for (offset, code) in row.codes.enumerated() {
                keys.append((UInt16(code), PhysicalKey(row: row.row, column: row.firstColumn + offset)))
            }
        }
        // The ISO key exists only on some keyboards: try it last so shared characters prefer other keys.
        return keys.sorted { ($0.0 == UInt16(kVK_ISO_Section) ? 1 : 0) < ($1.0 == UInt16(kVK_ISO_Section) ? 1 : 0) }
    }()
}

/// Thin wrapper over `UCKeyTranslate`.
private struct Translator {
    enum Result {
        case character(Character)
        case deadKey
        case nothing
    }

    let data: Data
    let keyboardType: UInt32

    func translate(_ stroke: KeyStroke) -> Result {
        var deadKeyState: UInt32 = 0
        let text = press(stroke, deadKeyState: &deadKeyState)
        if text.isEmpty, deadKeyState != 0 { return .deadKey }
        return Self.printable(text).map(Result.character) ?? .nothing
    }

    /// The character produced by `stroke` when it follows a dead key, if the two combine.
    func translate(_ stroke: KeyStroke, after deadKey: KeyStroke) -> Character? {
        var deadKeyState: UInt32 = 0
        _ = press(deadKey, deadKeyState: &deadKeyState)
        guard deadKeyState != 0 else { return nil }
        // The state does not reliably return to zero after composing, so judge by the output.
        return Self.printable(press(stroke, deadKeyState: &deadKeyState))
    }

    private func press(_ stroke: KeyStroke, deadKeyState: inout UInt32) -> String {
        var modifierState: UInt32 = 0
        if stroke.modifiers.contains(.shift) { modifierState |= UInt32(shiftKey >> 8) & 0xFF }
        if stroke.modifiers.contains(.option) { modifierState |= UInt32(optionKey >> 8) & 0xFF }

        var units = [UniChar](repeating: 0, count: 8)
        var length = 0
        let status = data.withUnsafeBytes { buffer -> OSStatus in
            guard let layout = buffer.bindMemory(to: UCKeyboardLayout.self).baseAddress else {
                return OSStatus(paramErr)
            }
            return UCKeyTranslate(
                layout, stroke.keyCode, UInt16(kUCKeyActionDown), modifierState, keyboardType,
                0, &deadKeyState, units.count, &length, &units
            )
        }
        guard status == noErr, length > 0 else { return "" }
        return String(utf16CodeUnits: units, count: length)
    }

    /// A single visible character, or `nil` for empty, multi-character or control output.
    private static func printable(_ text: String) -> Character? {
        guard text.count == 1, let character = text.first,
              !character.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }),
              !character.unicodeScalars.contains(where: { (0xF700...0xF8FF).contains($0.value) })
        else { return nil }
        return character
    }
}
#endif

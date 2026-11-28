/// Modifier keys that select a character layer on a key.
public struct KeyModifiers: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let shift = KeyModifiers(rawValue: 1 << 0)
    public static let option = KeyModifiers(rawValue: 1 << 1)
}

public enum Hand: Sendable, Hashable {
    case left, right
}

public enum Finger: Sendable, Hashable {
    case pinky, ring, middle, index, thumb
}

/// A position on the physical keyboard, independent of the character printed on the key.
///
/// Rows count down from the number row: `0` number row, `1` top letter row, `2` home row,
/// `3` bottom row, `4` space bar. Columns count from the left, with the key that carries
/// `1`, `Q`, `A` or `Z` on a US keyboard at column `0`. Keys further left (the backtick key,
/// tab, the extra ISO key) have negative columns.
public struct PhysicalKey: Hashable, Sendable {
    public var row: Int
    public var column: Int

    public init(row: Int, column: Int) {
        self.row = row
        self.column = column
    }

    public static let space = PhysicalKey(row: 4, column: 5)
    public static let returnKey = PhysicalKey(row: 2, column: 12)
    public static let tab = PhysicalKey(row: 1, column: -1)

    /// The hand that presses this key when touch typing. `nil` for the space bar, which either thumb can press.
    public var hand: Hand? {
        if row == 4 { return nil }
        return column <= 4 ? .left : .right
    }

    /// The finger that presses this key when touch typing.
    public var finger: Finger {
        if row == 4 { return .thumb }
        switch column {
        case ...0: return .pinky
        case 1: return .ring
        case 2: return .middle
        case 3...6: return .index
        case 7: return .middle
        case 8: return .ring
        default: return .pinky
        }
    }

    /// Horizontal position in key widths, accounting for the stagger between rows.
    var x: Double {
        let stagger: [Double] = [0, 0.5, 0.75, 1.25, 0]
        return Double(column) + (stagger.indices.contains(row) ? stagger[row] : 0)
    }
}

/// A physical key together with the modifiers that select one of its characters.
public struct KeyPlacement: Hashable, Sendable {
    public var key: PhysicalKey
    public var modifiers: KeyModifiers

    public init(key: PhysicalKey, modifiers: KeyModifiers = []) {
        self.key = key
        self.modifiers = modifiers
    }
}

/// Describes where characters sit on the physical keyboard.
///
/// The planner uses this to judge how awkward a key transition is and which keys a finger
/// could hit by mistake. The built-in ``GridKeyGeometry/ansiQWERTY`` covers a US keyboard;
/// the layout module supplies one for the active input source.
public protocol KeyGeometry: Sendable {
    /// Where the character is typed, or `nil` if the layout has no key for it.
    func placement(of character: Character) -> KeyPlacement?
    /// The character produced at a placement, if any.
    func character(at placement: KeyPlacement) -> Character?
}

extension KeyGeometry {
    /// Characters on keys physically next to the given character's key, on the same modifier layer.
    ///
    /// For a letter, only letters are returned, so a slip of the finger stays plausible.
    public func neighbors(of character: Character) -> [Character] {
        guard let origin = placement(of: character), origin.key.row < 4 else { return [] }
        var result: [Character] = []
        for row in max(0, origin.key.row - 1)...min(3, origin.key.row + 1) {
            for column in (origin.key.column - 2)...(origin.key.column + 2) {
                let key = PhysicalKey(row: row, column: column)
                guard key != origin.key, abs(key.x - origin.key.x) <= 1.0,
                      let neighbor = self.character(at: KeyPlacement(key: key, modifiers: origin.modifiers)),
                      neighbor != character,
                      !character.isLetter || neighbor.isLetter
                else { continue }
                result.append(neighbor)
            }
        }
        return result
    }
}

/// A ``KeyGeometry`` backed by a table of characters on the standard key grid.
public struct GridKeyGeometry: KeyGeometry, Equatable {
    private var characters: [KeyPlacement: Character]
    private var placements: [Character: KeyPlacement]

    /// - Parameters:
    ///   - characters: The character each key produces on each modifier layer.
    ///   - additionalPlacements: Placements for characters that are typed some other way
    ///     (for example through a dead key) but should still count as sitting on a key.
    public init(characters: [KeyPlacement: Character], additionalPlacements: [Character: KeyPlacement] = [:]) {
        self.characters = characters
        var placements = additionalPlacements
        // Where a character appears on several keys, prefer the easiest one, deterministically.
        let ordered = characters.sorted { Self.preference($0.key) < Self.preference($1.key) }
        var direct: [Character: KeyPlacement] = [:]
        for (placement, character) in ordered where direct[character] == nil {
            direct[character] = placement
        }
        placements.merge(direct) { _, direct in direct }
        self.placements = placements
    }

    private static func preference(_ placement: KeyPlacement) -> [Int] {
        [placement.modifiers.rawValue.nonzeroBitCount, Int(placement.modifiers.rawValue),
         placement.key.column < 0 ? 1 : 0, placement.key.row, placement.key.column]
    }

    public func placement(of character: Character) -> KeyPlacement? {
        placements[character]
    }

    public func character(at placement: KeyPlacement) -> Character? {
        characters[placement]
    }

    /// The US ANSI QWERTY layout.
    public static let ansiQWERTY: GridKeyGeometry = {
        var table: [KeyPlacement: Character] = [:]
        let rows: [(row: Int, firstColumn: Int, plain: String, shifted: String)] = [
            (0, -1, "`1234567890-=", "~!@#$%^&*()_+"),
            (1, 0, "qwertyuiop[]\\", "QWERTYUIOP{}|"),
            (2, 0, "asdfghjkl;'", "ASDFGHJKL:\""),
            (3, 0, "zxcvbnm,./", "ZXCVBNM<>?"),
        ]
        for row in rows {
            for (offset, pair) in zip(row.plain, row.shifted).enumerated() {
                let key = PhysicalKey(row: row.row, column: row.firstColumn + offset)
                table[KeyPlacement(key: key)] = pair.0
                table[KeyPlacement(key: key, modifiers: .shift)] = pair.1
            }
        }
        for (placement, character) in whitespacePlacements { table[placement] = character }
        return GridKeyGeometry(characters: table)
    }()

    /// Space, return and tab, which sit on the same keys in every layout.
    public static let whitespacePlacements: [KeyPlacement: Character] = [
        KeyPlacement(key: .space): " ",
        KeyPlacement(key: .returnKey): "\n",
        KeyPlacement(key: .tab): "\t",
    ]
}

extension Array where Element: Comparable {
    fileprivate static func < (lhs: [Element], rhs: [Element]) -> Bool {
        lhs.lexicographicallyPrecedes(rhs)
    }
}

extension KeyGeometry where Self == GridKeyGeometry {
    /// The US ANSI QWERTY layout.
    public static var ansiQWERTY: GridKeyGeometry { GridKeyGeometry.ansiQWERTY }
}

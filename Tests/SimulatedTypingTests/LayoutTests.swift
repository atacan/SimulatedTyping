#if os(macOS)
import SimulatedTyping
import Testing

@MainActor
@Suite struct LayoutTests {
    @Test func usLayoutMapsPlainShiftedAndOptionCharacters() throws {
        let layout = try #require(KeyboardLayout.named("com.apple.keylayout.US"))
        #expect(layout.strokes(for: "a") == [KeyStroke(keyCode: 0)])
        #expect(layout.strokes(for: "A") == [KeyStroke(keyCode: 0, modifiers: .shift)])
        #expect(layout.strokes(for: "!") == [KeyStroke(keyCode: 18, modifiers: .shift)])
        #expect(layout.strokes(for: "ø") == [KeyStroke(keyCode: 31, modifiers: .option)])
        #expect(layout.strokes(for: " ") == [.space])
        #expect(layout.strokes(for: "\n") == [.returnKey])
        #expect(layout.strokes(for: "\r\n") == [.returnKey])
        #expect(layout.strokes(for: "👍") == nil)
    }

    @Test func usLayoutComposesAccentsWithDeadKeys() throws {
        let layout = try #require(KeyboardLayout.named("com.apple.keylayout.US"))
        // Option+E, then E.
        #expect(layout.strokes(for: "é") == [KeyStroke(keyCode: 14, modifiers: .option), KeyStroke(keyCode: 14)])
        // The decomposed form is the same Character.
        #expect(layout.strokes(for: "e\u{301}") == layout.strokes(for: "é"))
        #expect(layout.strokes(for: "Ü")?.count == 2)
        #expect(layout.strokes(for: "ñ")?.count == 2)
    }

    @Test func usGeometryMatchesTheBuiltInDefault() throws {
        let layout = try #require(KeyboardLayout.named("com.apple.keylayout.US"))
        for character in "abcxyzABC123!@#,./;' " {
            #expect(layout.geometry.placement(of: character) == GridKeyGeometry.ansiQWERTY.placement(of: character))
        }
        #expect(Set(layout.geometry.neighbors(of: "g")) == ["f", "h", "t", "y", "v", "b"])
    }

    @Test func nonUSLayoutPutsCharactersOnDifferentKeys() throws {
        guard let german = KeyboardLayout.named("com.apple.keylayout.German") else { return }
        // Z and Y swap places; umlauts have their own keys.
        #expect(german.strokes(for: "z") == [KeyStroke(keyCode: 16)])
        #expect(german.strokes(for: "y") == [KeyStroke(keyCode: 6)])
        #expect(german.strokes(for: "ü")?.count == 1)
        #expect(german.strokes(for: "@") != nil)
        #expect(german.geometry.placement(of: "z")?.key == PhysicalKey(row: 1, column: 5))
    }

    @Test func currentLayoutTypesBasicLatinText() throws {
        let layout = try #require(KeyboardLayout.current())
        for character in "the quick brown fox" {
            #expect(layout.strokes(for: character) != nil, "no key for \(character) on \(layout.identifier)")
        }
    }
}
#endif

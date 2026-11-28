#if os(macOS)
import Carbon.HIToolbox
import Foundation
import SimulatedTypingCore
import Synchronization

/// Keeps a ``KeyboardLayout`` in step with the active input source.
///
/// The provider rebuilds its layout whenever the user switches input source, so an output
/// holding a provider always types with the current layout. It is also a ``KeyGeometry``
/// that follows those changes, ready to hand to a typing session.
public final class KeyboardLayoutProvider: KeyGeometry, Sendable {
    private let state: Mutex<KeyboardLayout?>
    private let observer: Mutex<ObserverToken?> = Mutex(nil)

    /// The notification centre's opaque token. It is only stored and handed back for removal.
    private struct ObserverToken: @unchecked Sendable {
        let value: any NSObjectProtocol
    }

    /// Creates a provider that tracks the active input source.
    @MainActor
    public init() {
        state = Mutex(KeyboardLayout.current())
        let token = ObserverToken(value: DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        })
        observer.withLock { $0 = token }
    }

    /// Creates a provider with a fixed layout that never changes.
    public init(layout: KeyboardLayout?) {
        state = Mutex(layout)
    }

    deinit {
        if let token = observer.withLock({ $0 }) {
            DistributedNotificationCenter.default().removeObserver(token.value)
        }
    }

    /// The current layout, or `nil` if the active input source has no key layout.
    public var layout: KeyboardLayout? {
        state.withLock { $0 }
    }

    /// Reads the active input source again.
    @MainActor
    public func reload() {
        let layout = KeyboardLayout.current()
        state.withLock { $0 = layout }
    }

    public func placement(of character: Character) -> KeyPlacement? {
        if let layout { return layout.geometry.placement(of: character) }
        return GridKeyGeometry.ansiQWERTY.placement(of: character)
    }

    public func character(at placement: KeyPlacement) -> Character? {
        if let layout { return layout.geometry.character(at: placement) }
        return GridKeyGeometry.ansiQWERTY.character(at: placement)
    }
}
#endif

#if !TAILREMOTE_RELEASE_APP || TAILREMOTE_UI_TEST
    import CoreGraphics

    /// Displays that exist only in memory, so unit and GUI tests never touch the desktop.
    @MainActor
    final class FakeDisplaySystem: DisplaySystem {
        final class Monitor: VirtualMonitor {
            let displayID: CGDirectDisplayID
            init(_ id: CGDirectDisplayID) { displayID = id }
        }

        static let physicalID: CGDirectDisplayID = 10
        private static let placeholderID: CGDirectDisplayID = 20
        private static let modes = [
            PlatformDisplayMode(id: 1, width: 2560, height: 1440, pixelWidth: 2560, pixelHeight: 1440, refreshRate: 60),
            PlatformDisplayMode(id: 2, width: 1920, height: 1080, pixelWidth: 1920, pixelHeight: 1080, refreshRate: 60),
        ]

        var hasPhysical = true
        var hasPlaceholder = false
        var isReadable = true
        var applyError: Error?
        private(set) var created = 0
        private(set) var physicalMode = modes[0]
        private var virtualMode = modes[0]
        // Weak, so a display counts as removed only once nobody keeps it alive.
        private weak var monitor: Monitor?
        private var nextID: CGDirectDisplayID = 100
        private var isHolding = false
        private var held: [CheckedContinuation<Void, Never>] = []

        /// Makes the following `applyVirtual` calls wait, like a slow WindowServer.
        func holdApply() { isHolding = true }
        func releaseApply() {
            isHolding = false
            held.forEach { $0.resume() }
            held = []
        }

        func onlineDisplays() -> [CGDirectDisplayID]? {
            guard isReadable else { return nil }
            return (hasPhysical ? [Self.physicalID] : []) + (hasPlaceholder ? [Self.placeholderID] : [])
                + (monitor.map { [$0.displayID] } ?? [])
        }
        func isPlaceholder(_ id: CGDirectDisplayID) -> Bool { id == Self.placeholderID }
        func screens() -> [(id: CGDirectDisplayID, name: String)] {
            (onlineDisplays() ?? []).map { ($0, "Display \($0)") }
        }
        func mainDisplay() -> CGDirectDisplayID { onlineDisplays()?.first ?? 0 }
        func uuid(of id: CGDirectDisplayID) -> String? { "display-\(id)" }

        func currentMode(of id: CGDirectDisplayID) -> PlatformDisplayMode? {
            if id == monitor?.displayID { return virtualMode }
            return id == Self.physicalID && hasPhysical ? physicalMode : nil
        }
        func availableModes(on id: CGDirectDisplayID) -> [PlatformDisplayMode] { Self.modes }
        func mode(on id: CGDirectDisplayID, width: Int, height: Int, hiDPI: Bool) -> PlatformDisplayMode? {
            Self.modes.first { $0.width == width && $0.height == height }
        }
        func compatibleModes(on id: CGDirectDisplayID) -> [[Int]] { Self.modes.map { [$0.width, $0.height, 1] } }
        func swapsAxes(_ id: CGDirectDisplayID) -> Bool { false }
        func setMode(_ mode: PlatformDisplayMode, on id: CGDirectDisplayID) throws { physicalMode = mode }

        func applyVirtual(_ spec: VirtualSpec, to monitor: (any VirtualMonitor)?) async throws -> any VirtualMonitor {
            if isHolding { await withCheckedContinuation { held.append($0) } }
            if let applyError { throw applyError }
            let scale = spec.hiDPI ? 2 : 1
            virtualMode = PlatformDisplayMode(
                width: spec.width, height: spec.height, pixelWidth: spec.width * scale,
                pixelHeight: spec.height * scale,
                refreshRate: 120)
            if let monitor { return monitor }
            let new = Monitor(nextID)
            nextID += 1
            created += 1
            self.monitor = new
            return new
        }
    }
#endif

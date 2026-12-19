import Foundation

/// The time source for waits that tests advance by hand. Instants keep counting while the Mac sleeps
/// and ignore changes to the system date.
@MainActor
protocol DisplayClock {
    var now: ContinuousClock.Instant { get }
    func sleep(for duration: Duration) async throws
}

struct SystemDisplayClock: DisplayClock {
    nonisolated init() {}

    var now: ContinuousClock.Instant { .now }

    func sleep(for duration: Duration) async throws {
        try await Task.sleep(for: duration, clock: .continuous)
    }
}

import Foundation

/// A claim on idle sleep, released when its last owner goes away.
protocol SleepAssertion: AnyObject {}

struct Battery: Equatable {
    static let limit = 20

    let percent: Int
    let isDischarging: Bool

    /// Low only matters while running on battery power.
    var isLow: Bool { isDischarging && percent <= Self.limit }
}

struct Session {
    typealias Instant = ContinuousClock.Instant
    typealias Acquire = (_ display: Bool, _ timeout: TimeInterval) throws -> any SleepAssertion

    enum Mode: Equatable {
        case off
        case indefinite
        case untilLowBattery
        case timed(minutes: Int, end: Instant)

        static func timer(minutes: Int, now: Instant = .now) -> Mode {
            precondition(minutes > 0)
            return .timed(minutes: minutes, end: now + .seconds(minutes * 60))
        }

        func secondsLeft(at now: Instant) -> TimeInterval? {
            guard case .timed(_, let end) = self else { return nil }
            let remaining = now.duration(to: end).components
            return max(0, Double(remaining.seconds) + Double(remaining.attoseconds) / 1e18)
        }
    }

    private(set) var mode: Mode = .off
    private(set) var display: Bool
    private var assertion: (any SleepAssertion)?

    init(display: Bool) {
        self.display = display
    }

    var isActive: Bool { mode != .off }

    mutating func update(to requested: Mode, display: Bool, now: Instant = .now, acquire: Acquire) throws {
        let remaining = requested.secondsLeft(at: now)
        if requested == .off || remaining == 0 {
            stop()
        } else {
            // Acquire before releasing so a failure leaves the existing session intact.
            assertion = try acquire(display, remaining ?? 0)
            mode = requested
        }
        self.display = display
    }

    /// Ends a battery-limited session once the battery is low. Returns whether it did.
    mutating func stopIfLow(_ battery: Battery) -> Bool {
        guard mode == .untilLowBattery, battery.isLow else { return false }
        stop()
        return true
    }

    mutating func stop() {
        assertion = nil
        mode = .off
    }
}

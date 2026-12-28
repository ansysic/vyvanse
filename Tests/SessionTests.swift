import Foundation

private final class TestAssertion: SleepAssertion {
    let display: Bool
    let timeout: TimeInterval

    init(display: Bool, timeout: TimeInterval) {
        self.display = display
        self.timeout = timeout
    }
}

@main
struct SessionTests {
    enum Failure: Error { case denied }

    static func main() throws {
        let start = Session.Instant.now
        var session = Session(display: true)
        weak var held: TestAssertion?
        let acquire: Session.Acquire = { display, timeout in
            let assertion = TestAssertion(display: display, timeout: timeout)
            held = assertion
            return assertion
        }

        // Display preferences can change without starting a session.
        try session.update(to: .off, display: false, acquire: acquire)
        precondition(!session.isActive && !session.display && held == nil)

        try session.update(to: .indefinite, display: false, acquire: acquire)
        precondition(session.isActive && held?.timeout == 0 && held?.display == false)
        weak var previous = held

        let timer = Session.Mode.timer(minutes: 15, now: start)
        try session.update(to: timer, display: true, now: start, acquire: acquire)
        precondition(previous == nil && held?.timeout == 900 && held?.display == true)
        precondition(timer.secondsLeft(at: start + .milliseconds(899_500)) == 0.5)
        precondition(timer.secondsLeft(at: start + .seconds(901)) == 0)

        // Switching display policy must preserve the deadline.
        try session.update(to: timer, display: false, now: start + .seconds(120), acquire: acquire)
        precondition(held?.timeout == 780 && held?.display == false)
        previous = held
        do {
            try session.update(to: .indefinite, display: true) { _, _ in throw Failure.denied }
            preconditionFailure("An acquisition failure should be reported")
        } catch Failure.denied {
            precondition(session.mode == timer && !session.display && previous === held && held != nil)
        }

        // A zero timeout means forever to IOKit, so never acquire an expired timer.
        try session.update(to: timer, display: true, now: start + .seconds(900)) { _, _ in
            preconditionFailure("Expired timer acquired an assertion")
        }
        precondition(!session.isActive && held == nil)

        // The battery limit has no deadline, so macOS must not time it out.
        try session.update(to: .untilLowBattery, display: true, acquire: acquire)
        precondition(session.isActive && held?.timeout == 0 && held?.display == true)
        precondition(session.mode.secondsLeft(at: start) == nil)
        precondition(!Battery(percent: 21, isDischarging: true).isLow)
        precondition(Battery(percent: 20, isDischarging: true).isLow)
        precondition(!Battery(percent: 5, isDischarging: false).isLow)

        // Plugged in, any charge is fine. Unplugging at the limit ends the session.
        let pluggedIn = Battery(percent: 20, isDischarging: false)
        let unplugged = Battery(percent: 20, isDischarging: true)
        precondition(!session.stopIfLow(Battery(percent: 21, isDischarging: true)))
        precondition(!session.stopIfLow(pluggedIn) && session.isActive && held != nil)
        precondition(session.stopIfLow(unplugged) && !session.isActive && held == nil)
        // Reconnecting power doesn't resume it.
        precondition(!session.stopIfLow(pluggedIn) && !session.isActive && held == nil)

        // The other modes ignore the battery.
        for mode in [Session.Mode.indefinite, .timer(minutes: 15, now: start)] {
            try session.update(to: mode, display: true, now: start, acquire: acquire)
            precondition(!session.stopIfLow(unplugged) && session.mode == mode && held != nil)
        }
        session.stop()

        let later = start + .seconds(1000)
        try session.update(to: .timer(minutes: 480, now: later), display: false, now: later, acquire: acquire)
        precondition(held?.timeout == 28_800)
        precondition(session.mode.secondsLeft(at: later + .seconds(28_800)) == 0)
        session.stop()
        session.stop()
        precondition(held == nil && !session.isActive)
        print("Session tests passed")
    }
}

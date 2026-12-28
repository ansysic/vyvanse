import SwiftUI

@main
@MainActor
struct Vyvanse: App {
    @StateObject private var controller = WakeController()

    var body: some Scene {
        MenuBarExtra {
            ControlPanel(controller: controller, updater: controller.updater)
        } label: {
            MenuBarIcon(controller: controller, updater: controller.updater)
        }
        .menuBarExtraStyle(.menu)
    }
}

@MainActor
private struct MenuBarIcon: View {
    @ObservedObject var controller: WakeController
    @ObservedObject var updater: AppUpdater

    var body: some View {
        CapsuleIcon(
            active: controller.session.isActive,
            showsUpdate: updater.availableVersion != nil || updater.isInstalling)
    }
}

@MainActor
final class WakeController: ObservableObject {
    @Published private(set) var session: Session
    /// The last known reading, or nil without a battery that can be monitored.
    @Published private(set) var battery: Battery?
    let updater = AppUpdater()
    private var batteryMonitor: BatteryMonitor?
    private var expiry: Task<Void, Never>?
    private var countdownRefresh: Timer?
    private var wakeObserver: NSObjectProtocol?
    private static let displayKey = "keepDisplayAwake"

    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [Self.displayKey: true])
        session = Session(display: defaults.bool(forKey: Self.displayKey))
        updater.start { [weak self] in self?.session.isActive == false }
        // Run-loop timers pause during system sleep, so the countdown is stale on wake.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshCountdown()
                self?.refreshBattery()
            }
        }
        batteryMonitor = BatteryMonitor { [weak self] reading in
            Task { @MainActor in self?.apply(reading) }
        }
        refreshBattery()
    }

    func setMode(_ requested: Session.Mode, display: Bool? = nil) {
        var mode = requested
        if mode == .untilLowBattery {
            // The menu can lag behind the battery, so keep the current session
            // unless a fresh reading shows there is charge left to use.
            if refreshBattery()?.isLow != false { mode = session.mode }
        }
        do {
            try session.update(to: mode, display: display ?? session.display) {
                try PowerAssertion(display: $0, timeout: $1)
            }
        } catch {
            NSApp.presentError(error)
            return
        }

        if let display { UserDefaults.standard.set(display, forKey: Self.displayKey) }
        expiry?.cancel()
        expiry = nil
        countdownRefresh?.invalidate()
        countdownRefresh = nil
        updater.installIfReady()
        guard case .timed(_, let end) = session.mode else { return }
        scheduleCountdownRefresh()
        // This runs independently of the popover. ContinuousClock counts time asleep.
        expiry = Task { [weak self] in
            do {
                try await Task.sleep(until: end, clock: .continuous)
                guard !Task.isCancelled else { return }
                self?.countdownRefresh?.invalidate()
                self?.countdownRefresh = nil
                self?.session.stop()
                self?.updater.installIfReady()
            } catch {
                // The session was replaced or stopped.
            }
        }
    }

    /// Returns the fresh reading, keeping the last one on display if macOS reports none.
    @discardableResult
    private func refreshBattery() -> Battery? {
        guard batteryMonitor != nil, let reading = Battery.current() else { return nil }
        apply(reading)
        return reading
    }

    private func apply(_ reading: Battery) {
        guard reading != battery else { return }
        battery = reading
        if session.stopIfLow(reading) { updater.installIfReady() }
    }

    /// The countdown shows whole minutes, so wake up only when the minute changes.
    private func scheduleCountdownRefresh() {
        countdownRefresh?.invalidate()
        countdownRefresh = nil
        guard let remaining = session.mode.secondsLeft(at: .now), remaining > 0 else { return }
        // One-shot and rescheduled from the deadline, so it realigns after any drift.
        let refresh = Timer(timeInterval: remaining.truncatingRemainder(dividingBy: 60), repeats: false) { [weak self] _ in
            Task { @MainActor in self?.refreshCountdown() }
        }
        refresh.tolerance = 1
        // Common run-loop modes keep the menu's countdown refreshing while it is open.
        RunLoop.main.add(refresh, forMode: .common)
        countdownRefresh = refresh
    }

    private func refreshCountdown() {
        objectWillChange.send()
        scheduleCountdownRefresh()
    }
}

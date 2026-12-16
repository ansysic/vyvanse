import SwiftUI

@main
@MainActor
struct Vyvanse: App {
    @StateObject private var controller = WakeController()

    var body: some Scene {
        MenuBarExtra {
            ControlPanel(controller: controller, updater: controller.updater)
        } label: {
            CapsuleIcon(active: controller.session.isActive)
        }
        .menuBarExtraStyle(.menu)
    }
}

@MainActor
final class WakeController: ObservableObject {
    @Published private(set) var session: Session
    @Published var errorMessage: String?
    let updater = AppUpdater()
    private var expiry: Task<Void, Never>?
    private var countdownRefresh: Timer?
    private static let displayKey = "keepDisplayAwake"

    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [Self.displayKey: true])
        session = Session(display: defaults.bool(forKey: Self.displayKey))
        updater.start { [weak self] in self?.session.isActive == false }
    }

    func setMode(_ mode: Session.Mode, display: Bool? = nil) {
        do {
            try session.update(to: mode, display: display ?? session.display) {
                try PowerAssertion(display: $0, timeout: $1)
            }
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        if let display { UserDefaults.standard.set(display, forKey: Self.displayKey) }
        errorMessage = nil
        expiry?.cancel()
        expiry = nil
        countdownRefresh?.invalidate()
        countdownRefresh = nil
        updater.installIfReady()
        guard case .timed(_, let end) = session.mode else { return }
        // Common run-loop modes keep the menu's countdown refreshing while it is open.
        let refresh = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.objectWillChange.send() }
        }
        RunLoop.main.add(refresh, forMode: .common)
        countdownRefresh = refresh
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
}

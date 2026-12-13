import SwiftUI

@main
@MainActor
struct Vyvanse: App {
    @StateObject private var controller = WakeController()

    var body: some Scene {
        MenuBarExtra {
            ControlPanel(controller: controller)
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
    private var expiry: Task<Void, Never>?
    private static let displayKey = "keepDisplayAwake"

    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [Self.displayKey: true])
        session = Session(display: defaults.bool(forKey: Self.displayKey))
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
        guard case .timed(_, let end) = session.mode else { return }
        // This runs independently of the popover. ContinuousClock counts time asleep.
        expiry = Task { [weak self] in
            do {
                try await Task.sleep(until: end, clock: .continuous)
                guard !Task.isCancelled else { return }
                self?.session.stop()
            } catch {
                // The session was replaced or stopped.
            }
        }
    }
}

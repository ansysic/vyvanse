import ServiceManagement
import SwiftUI

@MainActor
struct ControlPanel: View {
    private struct Preset: Identifiable {
        let minutes: Int
        let label: String
        var id: Int { minutes }
    }

    private static let presets = [
        Preset(minutes: 30, label: "30 minutes"),
        Preset(minutes: 60, label: "1 hour"),
        Preset(minutes: 120, label: "2 hours"),
        Preset(minutes: 240, label: "4 hours"),
        Preset(minutes: 480, label: "8 hours"),
    ]

    @ObservedObject var controller: WakeController
    @ObservedObject var updater: AppUpdater
    // Spelled out instead of @State: newer SDKs resolve @State to a SwiftUI
    // macro whose plugin ships only with Xcode, and updates build with the
    // Command Line Tools.
    private let loginRevision = State(initialValue: 0)

    private var session: Session { controller.session }

    var body: some View {
        let _ = loginRevision.wrappedValue
        let loginStatus = SMAppService.mainApp.status

        Text(statusText)

        if case .timed(let minutes, _) = session.mode {
            Button("Restart") {
                controller.setMode(.timer(minutes: minutes))
            }
        }

        if session.isActive {
            Button("Turn Off") {
                controller.setMode(.off)
            }
        }

        Divider()

        ForEach(Self.presets) { preset in
            Toggle(preset.label, isOn: presetBinding(minutes: preset.minutes))
        }

        Toggle(
            "Indefinitely",
            isOn: Binding(
                get: { session.mode == .indefinite },
                set: { controller.setMode($0 ? .indefinite : .off) }
            )
        )

        if let battery = controller.battery {
            Toggle(
                "Until \(Battery.limit)% Battery",
                isOn: Binding(
                    get: { session.mode == .untilLowBattery },
                    set: { controller.setMode($0 ? .untilLowBattery : .off) }
                )
            )
            .disabled(battery.isLow)
        }

        Divider()

        Toggle(
            "Keep Display Awake",
            isOn: Binding(
                get: { session.display },
                set: { controller.setMode(session.mode, display: $0) }
            )
        )

        if loginStatus == .requiresApproval {
            Button("Allow Launch at Login in System Settings…") {
                SMAppService.openSystemSettingsLoginItems()
            }
        } else {
            Toggle(
                "Launch at Login",
                isOn: Binding(
                    get: { loginStatus == .enabled },
                    set: setLogin
                )
            )
        }

        Divider()

        Text("Vyvanse \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown")")

        if updater.isInstalling {
            Text(session.isActive ? "Will Install When Inactive" : "Installing Update…")
        } else if updater.check == .manual {
            Text("Checking for Updates…")
        } else if updater.availableVersion != nil {
            Button("Install Update") { updater.checkForUpdates(.manual) }
        } else {
            Button("Check for Updates") { updater.checkForUpdates(.manual) }
        }

        if let failure = updater.failure {
            Text(failure)
        }

        Button("Quit Vyvanse") {
            updater.discardPendingUpdate()
            controller.setMode(.off)
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    private var statusText: String {
        switch session.mode {
        case .off:
            return "Inactive"
        case .indefinite:
            return "Awake — Indefinitely"
        case .untilLowBattery:
            return "Awake — Until \(Battery.limit)% battery"
        case .timed:
            let seconds = session.mode.secondsLeft(at: .now) ?? 0
            let end = Date.now.addingTimeInterval(seconds)
            return "Awake — \(remainingText(seconds)) left (until \(end.formatted(date: .omitted, time: .shortened)))"
        }
    }

    private func remainingText(_ interval: TimeInterval) -> String {
        let totalMinutes = max(1, Int(ceil(interval / 60)))
        if totalMinutes < 60 {
            return "\(totalMinutes) min"
        }
        return String(format: "%d:%02d", totalMinutes / 60, totalMinutes % 60)
    }

    private func presetBinding(minutes: Int) -> Binding<Bool> {
        Binding(
            get: {
                if case .timed(let value, _) = session.mode {
                    return value == minutes
                }
                return false
            },
            set: { controller.setMode($0 ? .timer(minutes: minutes) : .off) }
        )
    }

    private func setLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSApp.presentError(error)
        }
        loginRevision.wrappedValue += 1
    }
}

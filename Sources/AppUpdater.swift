import AppKit
import Combine
import Foundation

@MainActor
final class AppUpdater: ObservableObject {
    enum Check { case background, manual }

    private static let updateInterval: TimeInterval = 24 * 60 * 60
    private static let wakeDelay: TimeInterval = 15
    private static let retryDelays: [TimeInterval] = [60, 5 * 60, 15 * 60, 60 * 60]
    private static let installRetryDelays: [TimeInterval] = [5 * 60, 15 * 60, 60 * 60, 4 * 60 * 60]
    private static let lastCheckKey = "lastUpdateCheck"
    private static let installRetryCountKey = "installRetryCount"
    private static let installFailureMessage = "Update failed. Retrying automatically."

    @Published private(set) var availableVersion: String?
    @Published private(set) var isInstalling = false
    @Published private(set) var check: Check?
    @Published private(set) var failure: String?
    private var canInstall: (() -> Bool)?
    private var stage: URL?
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var retryCount = 0
    private var retryScheduled = false
    private var installRetryCount: Int {
        get { UserDefaults.standard.integer(forKey: Self.installRetryCountKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.installRetryCountKey) }
    }
    private var lastCheck: Date? {
        get { UserDefaults.standard.object(forKey: Self.lastCheckKey) as? Date }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue, forKey: Self.lastCheckKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.lastCheckKey)
            }
        }
    }

    func start(canInstall: @escaping () -> Bool) {
        self.canInstall = canInstall
        // Run-loop timers pause during system sleep, so compare wall-clock time on wake.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.didWake() }
        }
        let args = CommandLine.arguments
        if let index = args.firstIndex(of: "--vyvanse-update"),
           args.indices.contains(index + 1), let id = UUID(uuidString: args[index + 1]) {
            // Let the external installer know this build reached app initialization.
            let marker = Self.directory(id).appendingPathComponent("started")
            try? Data().write(to: marker, options: .withoutOverwriting)
            installRetryCount = 0
            failure = nil
            scheduleNextCheck()
        } else if args.contains("--vyvanse-rollback") {
            failure = Self.installFailureMessage
            NSLog("Vyvanse restored the previous version after an update failure.")
            scheduleInstallRetry()
        } else {
            checkForUpdates(.background)
        }
    }

    private static func directory(_ id: UUID) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("vyvanse-update-\(id.uuidString)")
    }

    private func isDue(now: Date = Date.now) -> Bool {
        guard let lastCheck else { return true }
        return now.timeIntervalSince(lastCheck) >= Self.updateInterval
    }

    private func didWake() {
        guard check == nil, !isInstalling else { return }
        retryCount = 0
        if isDue() || failure != nil {
            // Give networking a moment to reconnect before checking.
            scheduleTimer(after: Self.wakeDelay, retry: true)
        } else {
            scheduleNextCheck()
        }
    }

    private func scheduleNextCheck() {
        let delay: TimeInterval
        if let lastCheck {
            delay = lastCheck.addingTimeInterval(Self.updateInterval).timeIntervalSinceNow
        } else {
            delay = Self.updateInterval
        }
        scheduleTimer(after: delay)
    }

    private func scheduleRetry() {
        let delay = Self.retryDelays[min(retryCount, Self.retryDelays.count - 1)]
        retryCount += 1
        scheduleTimer(after: delay, retry: true)
    }

    private func scheduleInstallRetry() {
        let delay = Self.installRetryDelays[min(installRetryCount, Self.installRetryDelays.count - 1)]
        installRetryCount += 1
        scheduleTimer(after: delay, retry: true)
    }

    private func scheduleTimer(after delay: TimeInterval, retry: Bool = false) {
        timer?.invalidate()
        retryScheduled = retry
        let interval = max(0, delay)
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.timerFired() }
        }
        timer.tolerance = min(60, interval * 0.1)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func timerFired() {
        guard check == nil, !isInstalling else { return }
        if retryScheduled || isDue() {
            retryScheduled = false
            checkForUpdates(.background)
        } else {
            scheduleNextCheck()
        }
    }

    func checkForUpdates(_ request: Check) {
        guard !isInstalling else { return }
        if check != nil {
            // A click during a background check should use its result.
            if request == .manual {
                check = .manual
                failure = nil
            }
            return
        }
        guard let installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        else {
            scheduleRetry()
            return
        }
        if request == .manual { failure = nil }
        check = request
        Task {
            defer { check = nil }
            do {
                let version = try await UpdateRelease.availableVersion(installed: installed)
                lastCheck = Date.now
                retryCount = 0
                if !isInstalling {
                    if version != availableVersion { availableVersion = version }
                    if version == nil {
                        installRetryCount = 0
                        failure = nil
                    } else {
                        installUpdate()
                    }
                }
                scheduleNextCheck()
            } catch {
                NSLog("Vyvanse update check failed: %@", error.localizedDescription)
                scheduleRetry()
            }
        }
    }

    func installUpdate() {
        guard let version = availableVersion, !isInstalling else { return }
        isInstalling = true
        failure = nil
        Task {
            let directory = Self.directory(UUID())
            do {
                guard let file = Bundle.main.url(forResource: "UpdateKey", withExtension: "txt"),
                      let key = Data(base64Encoded: try String(contentsOf: file, encoding: .utf8)
                        .trimmingCharacters(in: .whitespacesAndNewlines)) else {
                    throw UpdateRelease.Failure.invalidRelease
                }
                let archive = try await UpdateRelease.download(version: version, key: key)
                try await Self.prepare(archive, version: version, in: directory)
                stage = directory
                installIfReady()
            } catch {
                try? FileManager.default.removeItem(at: directory)
                isInstalling = false
                availableVersion = nil
                failure = Self.installFailureMessage
                scheduleInstallRetry()
                NSLog("Vyvanse update preparation failed: %@", error.localizedDescription)
            }
        }
    }

    private nonisolated static func prepare(_ archive: Data, version: String, in directory: URL) async throws {
        guard let script = Bundle.main.url(forResource: "update", withExtension: "sh"),
              FileManager.default.isWritableFile(atPath: Bundle.main.bundleURL.deletingLastPathComponent().path)
        else { throw CocoaError(.fileWriteNoPermission) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        let installer = directory.appendingPathComponent("update.sh")
        try FileManager.default.copyItem(at: script, to: installer)
        try archive.write(to: directory.appendingPathComponent("source.tar.gz"))
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [installer.path, "prepare", directory.path, version]
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            process.terminationHandler = { finished in
                if finished.terminationReason == .exit && finished.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: CocoaError(.executableLoad))
                }
            }
            do {
                try process.run()
                // A hung build would otherwise block every later update check.
                DispatchQueue.global().asyncAfter(deadline: .now() + 10 * 60) {
                    if process.isRunning { process.terminate() }
                }
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    func discardPendingUpdate() {
        if let stage { try? FileManager.default.removeItem(at: stage) }
        stage = nil
    }

    func installIfReady() {
        guard canInstall?() == true, let stage else { return }
        do {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = [stage.appendingPathComponent("update.sh").path, "install",
                                 String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundleURL.path, stage.path]
            try process.run()
            self.stage = nil
            NSApp.terminate(nil)
        } catch {
            discardPendingUpdate()
            isInstalling = false
            availableVersion = nil
            failure = Self.installFailureMessage
            scheduleInstallRetry()
            NSLog("Vyvanse installation failed: %@", error.localizedDescription)
        }
    }
}

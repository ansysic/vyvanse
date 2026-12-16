import AppKit
import Combine
import Foundation

@MainActor
final class AppUpdater: ObservableObject {
    enum Check { case background, manual }

    @Published private(set) var availableVersion: String?
    @Published private(set) var isInstalling = false
    @Published private(set) var check: Check?
    private var canInstall: (() -> Bool)?
    private var stage: URL?
    private var timer: Timer?

    func start(canInstall: @escaping () -> Bool) {
        self.canInstall = canInstall
        let args = CommandLine.arguments
        if let index = args.firstIndex(of: "--vyvanse-update"),
           args.indices.contains(index + 1), let id = UUID(uuidString: args[index + 1]) {
            // Let the external installer know this build reached app initialization.
            let marker = Self.directory(id).appendingPathComponent("started")
            try? Data().write(to: marker, options: .withoutOverwriting)
        } else if args.contains("--vyvanse-rollback") {
            NSLog("Vyvanse restored the previous version after an update failure.")
        } else {
            checkForUpdates(.background)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 24 * 60 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkForUpdates(.background) }
        }
    }

    private static func directory(_ id: UUID) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("vyvanse-update-\(id.uuidString)")
    }

    func checkForUpdates(_ request: Check) {
        guard !isInstalling else { return }
        if check != nil {
            // A click during a background check should use its result.
            if request == .manual { check = .manual }
            return
        }
        guard let installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        else { return }
        check = request
        Task {
            defer { check = nil }
            do {
                let version = try await UpdateRelease.availableVersion(installed: installed)
                guard !isInstalling else { return }
                if version != availableVersion { availableVersion = version }
                if check == .manual, version != nil { installUpdate() }
            } catch {
                NSLog("Vyvanse update check failed: %@", error.localizedDescription)
            }
        }
    }

    func installUpdate() {
        guard let version = availableVersion, !isInstalling else { return }
        isInstalling = true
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
            do { try process.run() } catch { continuation.resume(throwing: error) }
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
            NSLog("Vyvanse installation failed: %@", error.localizedDescription)
        }
    }
}

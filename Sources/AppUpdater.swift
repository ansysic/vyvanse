import AppKit
import Combine
import Foundation

@MainActor
final class AppUpdater: ObservableObject {
    enum Status {
        case idle, checking, ready, upToDate
        case failed(String)
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var isBusy = false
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
            status = .failed("Update failed. Restored the previous version.")
        } else {
            checkForUpdates(manual: false)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 24 * 60 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkForUpdates(manual: false) }
        }
    }

    private static func directory(_ id: UUID) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("vyvanse-update-\(id.uuidString)")
    }

    func checkForUpdates(manual: Bool = true) {
        guard !isBusy else { return }
        isBusy = true
        status = manual ? .checking : .idle
        Task {
            let directory = Self.directory(UUID())
            do {
                guard let installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                      let file = Bundle.main.url(forResource: "UpdateKey", withExtension: "txt"),
                      let key = Data(base64Encoded: try String(contentsOf: file, encoding: .utf8)
                        .trimmingCharacters(in: .whitespacesAndNewlines)) else {
                    throw UpdateRelease.Failure.invalidRelease
                }
                guard let (version, archive) = try await UpdateRelease.download(installed: installed, key: key) else {
                    status = manual ? .upToDate : .idle
                    isBusy = false
                    return
                }
                try await Self.prepare(archive, version: version, in: directory)
                stage = directory
                status = .ready
                installIfReady()
            } catch {
                try? FileManager.default.removeItem(at: directory)
                isBusy = false
                if error is UpdateRelease.Failure {
                    status = .failed("Could not verify the update.")
                } else if manual || !(error is URLError) {
                    status = .failed("Update failed. Check your connection and developer tools.")
                }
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
        guard case .ready = status, canInstall?() == true, let stage else { return }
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
            isBusy = false
            status = .failed("Could not install the update.")
        }
    }
}

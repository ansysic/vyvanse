import CryptoKit
import Foundation

struct UpdateRelease: Decodable {
    let tag_name: String
    struct Asset: Decodable { let name: String }
    let assets: [Asset]

    enum Failure: Error { case invalidRelease, invalidSignature }

    private static func components(_ version: String) throws -> [Int] {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { throw Failure.invalidRelease }
        return try parts.map { part in
            guard part.count <= 9, let number = Int(part), number >= 0,
                  String(number) == String(part) else { throw Failure.invalidRelease }
            return number
        }
    }

    func newerVersion(than installed: String) throws -> String? {
        guard tag_name.first == "v" else { throw Failure.invalidRelease }
        let version = String(tag_name.dropFirst())
        let current = try Self.components(installed)
        let candidate = try Self.components(version)
        guard current.lexicographicallyPrecedes(candidate) else { return nil }
        let name = "Vyvanse-\(version).tar.gz"
        let names = Set(assets.map(\.name))
        guard names.contains(name), names.contains(name + ".sig") else { throw Failure.invalidRelease }
        return version
    }

    static func verify(_ archive: Data, version: String, signature: Data, key: Data) throws {
        let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: key)
        let message = Data("Vyvanse \(version)\n".utf8) + archive
        guard publicKey.isValidSignature(signature, for: message) else { throw Failure.invalidSignature }
    }

    private enum HTTPFailure: Error { case notFound }

    private static func fetch(_ url: URL, limit: Int) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("Vyvanse", forHTTPHeaderField: "User-Agent")
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 404 { throw HTTPFailure.notFound }
        guard status == 200,
              response.expectedContentLength <= limit else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw Failure.invalidRelease }
            data.append(byte)
        }
        return data
    }

    static func availableVersion(installed: String) async throws -> String? {
        let latest = URL(string: "https://api.github.com/repos/ansysic/vyvanse/releases/latest")!
        let metadata: Data
        do {
            metadata = try await fetch(latest, limit: 1_000_000)
        } catch HTTPFailure.notFound {
            // GitHub returns 404 until the first stable release is published.
            return nil
        }
        let release = try JSONDecoder().decode(Self.self, from: metadata)
        return try release.newerVersion(than: installed)
    }

    static func download(version: String, key: Data) async throws -> Data {
        let url = URL(string: "https://github.com/ansysic/vyvanse/releases/download/v\(version)/Vyvanse-\(version).tar.gz")!
        let signature = try await fetch(url.appendingPathExtension("sig"), limit: 64)
        let archive = try await fetch(url, limit: 16_000_000)
        try verify(archive, version: version, signature: signature, key: key)
        return archive
    }
}

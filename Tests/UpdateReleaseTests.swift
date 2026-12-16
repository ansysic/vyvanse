import Foundation

@main
struct UpdateReleaseTests {
    static func main() throws {
        let metadata = """
        {"tag_name":"v1.0.10","assets":[{"name":"Vyvanse-1.0.10.tar.gz"},{"name":"Vyvanse-1.0.10.tar.gz.sig"}]}
        """
        let release = try JSONDecoder().decode(UpdateRelease.self, from: Data(metadata.utf8))
        let upgrade = try release.newerVersion(than: "1.0.9")
        precondition(upgrade == "1.0.10")
        for installed in ["1.0.10", "1.1.0", "2.0.0"] {
            let result = try release.newerVersion(than: installed)
            precondition(result == nil)
        }
        for tag in ["v1.0.10", "v1.0.11-beta", "v01.0.11", "v1.0", "master"] {
            do {
                _ = try UpdateRelease(tag_name: tag, assets: []).newerVersion(than: "1.0.9")
                fatalError("Accepted invalid or incomplete release")
            } catch UpdateRelease.Failure.invalidRelease {}
        }

        // OpenSSL Ed25519 signature from a disposable test key.
        let key = Data(base64Encoded: "CD8dteFmHG5voKx7cz0G3ZdSTDKalfgZHeYwD6lQoMo=")!
        let signature = Data(base64Encoded: "HQDDewWRw6RdnfHZV83+g0CmpFjNlq1XvsAiZkBBzUz4aTVdU/9vkAOuOa/rbtTEJHNSWd1eDiYmRctPclTlDw==")!
        try UpdateRelease.verify(Data("fixture".utf8), version: "1.0.10", signature: signature, key: key)
        for (contents, version) in [("fixture", "1.0.11"), ("modified", "1.0.10")] {
            do {
                try UpdateRelease.verify(Data(contents.utf8), version: version, signature: signature, key: key)
                fatalError("Accepted modified release")
            } catch UpdateRelease.Failure.invalidSignature {}
        }
    }
}

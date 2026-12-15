import XCTest
import Foundation
@testable import SilkPlayer
import SilkCoreKit

#if canImport(Libavcodec)
final class CredentialVaultTests: XCTestCase {

    func testEncryptedVaultRoundTripPermissionsAndWrongKeyRejection() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("silk_vault_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let vaultFile = tempDir.appendingPathComponent("credentials.vault")
        let keyA = Data((0..<32).map { UInt8($0) })
        let keyB = Data((0..<32).map { UInt8(255 - $0) })

        let writerVault = SilkCredentialVault(vaultURL: vaultFile, ephemeralKeyData: keyA)
        writerVault.saveSecret(namespace: "smb", account: "192.168.1.10/media::nas", secret: "smb-pass-1")
        writerVault.saveSecret(namespace: "webdav", account: "http://127.0.0.1:8085/::test", secret: "dav-pass-2")
        writerVault.saveSecret(namespace: "mediaserver", account: "jellyfin::http://127.0.0.1:8096::u1", secret: "jf-tok-3")

        // Verify file exists, has strict 0600 permissions, and contains no plaintext secrets
        let attrs = try FileManager.default.attributesOfItem(atPath: vaultFile.path)
        XCTAssertEqual((attrs[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        let rawCipher = try Data(contentsOf: vaultFile)
        XCTAssertNil(String(data: rawCipher, encoding: .utf8)?.range(of: "smb-pass-1"))
        XCTAssertNil(String(data: rawCipher, encoding: .utf8)?.range(of: "jf-tok-3"))

        // Reopen from disk with matching key
        let readerVault = SilkCredentialVault(vaultURL: vaultFile, ephemeralKeyData: keyA)
        XCTAssertEqual(readerVault.loadSecret(namespace: "smb", account: "192.168.1.10/media::nas"), "smb-pass-1")
        XCTAssertEqual(readerVault.loadSecret(namespace: "webdav", account: "http://127.0.0.1:8085/::test"), "dav-pass-2")
        XCTAssertEqual(readerVault.loadSecret(namespace: "mediaserver", account: "jellyfin::http://127.0.0.1:8096::u1"), "jf-tok-3")

        // Wrong master key must fail AES-GCM authentication cleanly
        let wrongKeyVault = SilkCredentialVault(vaultURL: vaultFile, ephemeralKeyData: keyB)
        XCTAssertNil(wrongKeyVault.loadSecret(namespace: "smb", account: "192.168.1.10/media::nas"))

        // Delete one secret without disturbing others
        readerVault.deleteSecret(namespace: "webdav", account: "http://127.0.0.1:8085/::test")
        let reopened = SilkCredentialVault(vaultURL: vaultFile, ephemeralKeyData: keyA)
        XCTAssertNil(reopened.loadSecret(namespace: "webdav", account: "http://127.0.0.1:8085/::test"))
        XCTAssertEqual(reopened.loadSecret(namespace: "smb", account: "192.168.1.10/media::nas"), "smb-pass-1")
        XCTAssertEqual(reopened.loadSecret(namespace: "mediaserver", account: "jellyfin::http://127.0.0.1:8096::u1"), "jf-tok-3")
    }
}
#endif

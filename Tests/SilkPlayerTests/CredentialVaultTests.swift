import XCTest
import Foundation
@testable import SilkPlayer
import SilkCoreKit

#if canImport(Libavcodec) && !GITHUB_ACTIONS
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

    func testCorruptedOrWrongKeyVaultDoesNotOverwriteExistingSecrets() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("silk_vault_corrupt_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let vaultFile = tempDir.appendingPathComponent("credentials.vault")
        let keyA = Data((0..<32).map { UInt8($0) })
        let keyB = Data((0..<32).map { UInt8(255 - $0) })

        let writerVault = SilkCredentialVault(vaultURL: vaultFile, ephemeralKeyData: keyA)
        writerVault.saveSecret(namespace: "smb", account: "nas::user", secret: "original-smb-pass")
        writerVault.saveSecret(namespace: "webdav", account: "dav::user", secret: "original-dav-pass")
        let originalBytes = try Data(contentsOf: vaultFile)

        // Saving with a mismatched key must NOT wipe the existing vault file on disk
        let wrongKeyVault = SilkCredentialVault(vaultURL: vaultFile, ephemeralKeyData: keyB)
        wrongKeyVault.saveSecret(namespace: "mediaserver", account: "jf::user", secret: "fallback-secret")
        XCTAssertEqual(try Data(contentsOf: vaultFile), originalBytes)
        XCTAssertEqual(wrongKeyVault.loadSecret(namespace: "mediaserver", account: "jf::user"), "fallback-secret")

        // Original secrets remain intact when reopened with the valid key
        let recoveredVault = SilkCredentialVault(vaultURL: vaultFile, ephemeralKeyData: keyA)
        XCTAssertEqual(recoveredVault.loadSecret(namespace: "smb", account: "nas::user"), "original-smb-pass")
        XCTAssertEqual(recoveredVault.loadSecret(namespace: "webdav", account: "dav::user"), "original-dav-pass")

        // Corrupted vault bytes on disk must also be preserved intact without silent wipe
        let corruptedFile = tempDir.appendingPathComponent("corrupted.vault")
        let garbage = Data([0xDE, 0xAD, 0xBE, 0xEF, 0x01, 0x02, 0x03])
        try garbage.write(to: corruptedFile)
        let corruptedVault = SilkCredentialVault(vaultURL: corruptedFile, ephemeralKeyData: keyA)
        corruptedVault.saveSecret(namespace: "webdav", account: "dav::user", secret: "in-mem-pass")
        XCTAssertEqual(try Data(contentsOf: corruptedFile), garbage)
        XCTAssertEqual(corruptedVault.loadSecret(namespace: "webdav", account: "dav::user"), "in-mem-pass")
    }

    func testVaultInvalidatesInMemorySnapshotWhenDiskFileIsReplaced() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("silk_vault_cache_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let vaultFile = tempDir.appendingPathComponent("credentials.vault")
        let key = Data((0..<32).map { UInt8($0) })

        let reader = SilkCredentialVault(vaultURL: vaultFile, ephemeralKeyData: key)
        let externalWriter = SilkCredentialVault(vaultURL: vaultFile, ephemeralKeyData: key)

        externalWriter.saveSecret(namespace: "mediaserver", account: "emby::s1", secret: "token-v1")
        XCTAssertEqual(reader.loadSecret(namespace: "mediaserver", account: "emby::s1"), "token-v1")

        // External process or second vault instance atomically replaces the vault file on disk.
        externalWriter.saveSecret(namespace: "mediaserver", account: "emby::s1", secret: "token-v2")
        XCTAssertEqual(reader.loadSecret(namespace: "mediaserver", account: "emby::s1"), "token-v2")
    }
}
#endif

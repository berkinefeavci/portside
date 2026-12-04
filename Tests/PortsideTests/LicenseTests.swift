import XCTest
import CryptoKit
@testable import Portside

/// LicenseKey / ProAccess. The vector is lisans-sunucusu/test/vector.json (a TEST-ONLY key pair),
/// so the server and the app agree on the same bytes. That vector is a Healthy Battery license (bit 1);
/// the Portside one (bit 4) is signed here with the test private key from the same file.
final class LicenseTests: XCTestCase {
    private let testKey = Data(base64Encoded: "yPj+HQj/j2TL8ho/0leBeLQbsWUY9T0OOrlCSYFkLNc=")!
    private let hbLicense = "BEA1-AEAQCIABAIBQIBIGA4EENGBHDOTJY4ZX6DIHYH4J3PJFLIDVLXJCMHRTR7O63FOZPFEXGQS74JSR4SIVEQ5PGKZCDNRAQEMR3GGUSQB2ZSKNFWWLEYPMIJUVBI"
    private let panelLightOnly = "BEA1-AEBACIB6IYOPN5AGWI6TODFP7LLPW5ADZVOZ6BPLTZUWZ5BERBAAUXR5PTAMWLT3ZQVKKLQIE6QUHTCFKZFOTYZNIM74BCJAQ3WB4FACUTNIEJSCRWHPKMKHAI"
    /// Test private key (PKCS8 from vector.json), used to make a Portside key.
    private let testPrivate = Data(base64Encoded: "MC4CAQAwBQYDK2VwBCIEIEk5E7O2dO4olaUK4/ARmgIaFB4UILEyCLZTvTv/odoL")!

    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let support = URL(fileURLWithPath: "/tmp/does-not-matter")

    private func freshDefaults() -> UserDefaults {
        let name = "portside-license-tests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    private func base32(_ bytes: [UInt8]) -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var out = "", bits = 0, value = 0
        for byte in bytes {
            value = (value << 8) | Int(byte); bits += 8
            while bits >= 5 { out.append(alphabet[(value >> (bits - 5)) & 31]); bits -= 5 }
            value &= 0xFF
        }
        if bits > 0 { out.append(alphabet[(value << (5 - bits)) & 31]) }
        return out
    }

    /// A license for the given product bits, signed with the test key (same layout as lisans-sunucusu/src/license.js).
    private func makeLicense(products: UInt8) throws -> String {
        // PKCS8 Ed25519: the 32-byte seed is the tail of the structure.
        let seed = testPrivate.suffix(32)
        let signer = try Curve25519.Signing.PrivateKey(rawRepresentation: seed)
        let payload: [UInt8] = [1, products, 0x01, 0x2C, 9, 8, 7, 6, 5, 4, 3, 2]
        let signature = try signer.signature(for: Data(Array("BEA-LICENSE-v1".utf8) + payload))
        return "BEA1-" + base32(payload + Array(signature))
    }

    func testSharedVectorDecodesToTheServersValues() {
        let info = LicenseKey.read(hbLicense, publicKey: testKey)
        XCTAssertEqual(info, .init(products: 1, issued: "2026-10-16", id: "0102030405060708"))
        XCTAssertEqual(LicenseKey.read(panelLightOnly, publicKey: testKey)?.products, 2)
    }

    func testOnlyThePortsideBitUnlocksPortside() throws {
        XCTAssertEqual(LicenseKey.productBit, 4)
        XCTAssertFalse(LicenseKey.unlocksThisApp(hbLicense, publicKey: testKey), "Healthy Battery key")
        XCTAssertFalse(LicenseKey.unlocksThisApp(panelLightOnly, publicKey: testKey), "PanelLight key")
        XCTAssertTrue(LicenseKey.unlocksThisApp(try makeLicense(products: 4), publicKey: testKey))
        XCTAssertTrue(LicenseKey.unlocksThisApp(try makeLicense(products: 7), publicKey: testKey), "a bundle with the Portside bit")
        XCTAssertFalse(LicenseKey.unlocksThisApp(try makeLicense(products: 3), publicKey: testKey))
    }

    func testPastingToleratesSpacesDashesCaseAndNewlines() throws {
        let key = try makeLicense(products: 4)
        let spaced = "  " + key.prefix(5) + key.dropFirst(5).lowercased().enumerated()
            .map { $0.offset % 8 == 7 ? "\($0.element)-" : "\($0.element)" }.joined() + "\n"
        XCTAssertTrue(LicenseKey.unlocksThisApp(spaced, publicKey: testKey))
        XCTAssertTrue(LicenseKey.unlocksThisApp("bea1-" + key.dropFirst(5), publicKey: testKey))
    }

    func testRejections() throws {
        let key = try makeLicense(products: 4)
        var tampered = Array(key)
        tampered[8] = tampered[8] == "A" ? "B" : "A"
        XCTAssertNil(LicenseKey.read(String(tampered), publicKey: testKey), "a changed character fails the signature")
        XCTAssertNil(LicenseKey.read(key), "a test-key license is not valid for the production key")
        XCTAssertNil(LicenseKey.read("BEA1-AAAA", publicKey: testKey))
        XCTAssertNil(LicenseKey.read("XYZ1-" + key.dropFirst(5), publicKey: testKey))
        XCTAssertNil(LicenseKey.read("", publicKey: testKey))
        XCTAssertEqual(LicenseKey.productionPublicKey.count, 32)
    }

    func testNewInstallGetsSevenDaysThenFree() {
        let d = freshDefaults()
        ProAccess.bootstrapIfNeeded(defaults: d, supportDirectory: support, now: start, fileExists: { _ in false })
        XCTAssertEqual(ProAccess.status(defaults: d, now: start, publicKey: testKey), .trial(daysLeft: 7))
        XCTAssertEqual(ProAccess.status(defaults: d, now: start.addingTimeInterval(6.5 * 86_400), publicKey: testKey), .trial(daysLeft: 1))
        XCTAssertEqual(ProAccess.status(defaults: d, now: start.addingTimeInterval(7 * 86_400), publicKey: testKey), .free)
        XCTAssertEqual(ProAccess.status(defaults: d, now: start.addingTimeInterval(-86_400), publicKey: testKey), .trial(daysLeft: 7), "clock set back")
        ProAccess.bootstrapIfNeeded(defaults: d, supportDirectory: support, now: start.addingTimeInterval(30 * 86_400), fileExists: { _ in false })
        XCTAssertEqual(ProAccess.status(defaults: d, now: start.addingTimeInterval(8 * 86_400), publicKey: testKey), .free, "relaunch doesn't restart the trial")
    }

    func testActivationStoresOnlyValidKeys() throws {
        let d = freshDefaults()
        ProAccess.bootstrapIfNeeded(defaults: d, supportDirectory: support, now: start, fileExists: { _ in false })
        XCTAssertFalse(ProAccess.activate("BEA1-AAAA", defaults: d, publicKey: testKey))
        XCTAssertFalse(ProAccess.activate(hbLicense, defaults: d, publicKey: testKey), "another app's key")
        XCTAssertNil(d.string(forKey: ProAccess.licenseKeyDefault))
        XCTAssertTrue(ProAccess.activate(try makeLicense(products: 4), defaults: d, publicKey: testKey))
        XCTAssertEqual(ProAccess.status(defaults: d, now: start.addingTimeInterval(400 * 86_400), publicKey: testKey), .licensed, "never expires")
        ProAccess.deactivate(defaults: d)
        XCTAssertEqual(ProAccess.status(defaults: d, now: start.addingTimeInterval(8 * 86_400), publicKey: testKey), .free)
    }

    func testEarlyUsersKeepProForGood() {
        for key in ProAccess.existingUserDefaults {
            let d = freshDefaults()
            d.set(true, forKey: key)
            ProAccess.bootstrapIfNeeded(defaults: d, supportDirectory: support, now: start, fileExists: { _ in false })
            XCTAssertEqual(ProAccess.status(defaults: d, now: start.addingTimeInterval(999 * 86_400), publicKey: testKey), .earlyAdopter, key)
        }
        let byFile = freshDefaults()
        ProAccess.bootstrapIfNeeded(defaults: byFile, supportDirectory: support, now: start, fileExists: { $0.hasSuffix("/history.json") })
        XCTAssertEqual(ProAccess.status(defaults: byFile, publicKey: testKey), .earlyAdopter, "history file from 1.0.x")
    }

    func testTheFlagIsWrittenOnceAndNotRevisited() {
        let d = freshDefaults()
        ProAccess.bootstrapIfNeeded(defaults: d, supportDirectory: support, now: start, fileExists: { _ in false })
        // Later runs create settings and a history file; that must not turn a new user into an early one.
        d.set(true, forKey: "hasLaunchedBefore")
        ProAccess.bootstrapIfNeeded(defaults: d, supportDirectory: support, now: start, fileExists: { _ in true })
        XCTAssertEqual(ProAccess.status(defaults: d, now: start.addingTimeInterval(8 * 86_400), publicKey: testKey), .free)
        // And an early user's flag survives the history being cleared.
        let early = freshDefaults()
        early.set(true, forKey: "hasLaunchedBefore")
        ProAccess.bootstrapIfNeeded(defaults: early, supportDirectory: support, now: start, fileExists: { _ in false })
        early.removeObject(forKey: "hasLaunchedBefore")
        XCTAssertEqual(ProAccess.status(defaults: early, now: start.addingTimeInterval(500 * 86_400), publicKey: testKey), .earlyAdopter)
    }

    func testActivationLink() throws {
        let key = try makeLicense(products: 4)
        XCTAssertEqual(ProAccess.key(fromActivationURL: URL(string: "portside://activate?key=\(key)")!), key)
        XCTAssertNil(ProAccess.key(fromActivationURL: URL(string: "https://example.com/activate?key=x")!))
        XCTAssertNil(ProAccess.key(fromActivationURL: URL(string: "portside://settings?key=x")!))
        XCTAssertNil(ProAccess.key(fromActivationURL: URL(string: "healthybattery://activate?key=x")!))
    }

    func testPurchaseAndRestoreAddresses() {
        XCTAssertEqual(ProAccess.purchaseURL.absoluteString, "https://portsidemac.com/pro?from=app")
        XCTAssertEqual(ProAccess.restoreURL.absoluteString, "https://portsidemac.com/pro#restore")
    }
}

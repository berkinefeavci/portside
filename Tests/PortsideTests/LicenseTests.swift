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
    /// A fresh, empty data folder per test (the bootstrap keeps its decision there too).
    private func newSupport() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("portside-license-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
    private lazy var support = newSupport()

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
            ProAccess.bootstrapIfNeeded(defaults: d, supportDirectory: newSupport(), now: start, fileExists: { _ in false })
            XCTAssertEqual(ProAccess.status(defaults: d, now: start.addingTimeInterval(999 * 86_400), publicKey: testKey), .earlyAdopter, key)
        }
        let byFile = freshDefaults()
        ProAccess.bootstrapIfNeeded(defaults: byFile, supportDirectory: newSupport(), now: start, fileExists: { $0.hasSuffix("/history.json") })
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
        let earlySupport = newSupport()
        early.set(true, forKey: "hasLaunchedBefore")
        ProAccess.bootstrapIfNeeded(defaults: early, supportDirectory: earlySupport, now: start, fileExists: { _ in false })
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

    // MARK: - Sales-day checks (2026-12-10)

    func testPastingToleratesQuotesLabelsAndInvisibleCharacters() throws {
        let key = try makeLicense(products: 4)
        for pasted in ["\"\(key)\"", "'\(key)'", "“\(key)”", "`\(key)`", "<\(key)>",
                       "Key: \(key)", "\u{200B}\(key)\u{FEFF}", "\u{00A0}\(key)\r\n",
                       "\(key) \(key)", key.lowercased(), "\t\(key.prefix(40))\n\(key.dropFirst(40))"] {
            XCTAssertTrue(LicenseKey.unlocksThisApp(pasted, publicKey: testKey), pasted.debugDescription)
        }
        XCTAssertFalse(LicenseKey.unlocksThisApp(String(key.dropLast(3)), publicKey: testKey), "cut short")
        XCTAssertFalse(LicenseKey.unlocksThisApp("hello world", publicKey: testKey))
        XCTAssertFalse(LicenseKey.unlocksThisApp("BEA1-" + String(repeating: "A", count: 122), publicKey: testKey))
    }

    func testActivationStoresTheCleanKey() throws {
        let key = try makeLicense(products: 4)
        let d = freshDefaults()
        XCTAssertTrue(ProAccess.activate("Key: \"\(key.lowercased())\"\n", defaults: d, publicKey: testKey))
        XCTAssertEqual(d.string(forKey: ProAccess.licenseKeyDefault), key)
    }

    func testBase32RoundTrip() {
        let bytes = (0..<76).map { UInt8(truncatingIfNeeded: $0 &* 37 &+ 11) }
        XCTAssertEqual(LicenseKey.base32Decode(LicenseKey.base32Encode(bytes)), bytes)
    }

    /// `defaults delete` after the trial ended: history.json is still there, which used to make the
    /// next launch treat the Mac as an early user (Pro for free, for good).
    func testDeletingSettingsAfterTheTrialDoesNotGrantPro() {
        let d = freshDefaults()
        ProAccess.bootstrapIfNeeded(defaults: d, supportDirectory: support, now: start, fileExists: { _ in false })
        let wiped = freshDefaults()
        ProAccess.bootstrapIfNeeded(defaults: wiped, supportDirectory: support, now: start.addingTimeInterval(20 * 86_400),
                                    fileExists: { $0.hasSuffix("/history.json") })
        XCTAssertEqual(ProAccess.status(defaults: wiped, now: start.addingTimeInterval(20 * 86_400), publicKey: testKey), .free)
        XCTAssertEqual(ProAccess.status(defaults: wiped, now: start.addingTimeInterval(2 * 86_400), publicKey: testKey),
                       .trial(daysLeft: 5), "the original start is kept")
    }

    func testEarlyUserKeepsProAfterSettingsAreDeleted() {
        let d = freshDefaults()
        d.set(true, forKey: "hasLaunchedBefore")
        ProAccess.bootstrapIfNeeded(defaults: d, supportDirectory: support, now: start, fileExists: { _ in false })
        let wiped = freshDefaults()
        ProAccess.bootstrapIfNeeded(defaults: wiped, supportDirectory: support, now: start, fileExists: { _ in false })
        XCTAssertEqual(ProAccess.status(defaults: wiped, publicKey: testKey), .earlyAdopter)
    }

    func testRecordIsBackfilledForAnAlreadyInitializedMac() {
        let d = freshDefaults()
        d.set(true, forKey: ProAccess.initializedDefault)
        d.set(start, forKey: ProAccess.trialStartDefault)
        ProAccess.bootstrapIfNeeded(defaults: d, supportDirectory: support, now: start, fileExists: { _ in false })
        XCTAssertEqual(ProAccess.readRecord(support.appendingPathComponent(ProAccess.recordFileName)),
                       .init(earlyAdopter: false, trialStart: start))
    }

    func testTrialEndsExactlyAfterSevenDays() {
        let d = freshDefaults()
        ProAccess.bootstrapIfNeeded(defaults: d, supportDirectory: support, now: start, fileExists: { _ in false })
        XCTAssertEqual(ProAccess.status(defaults: d, now: start.addingTimeInterval(7 * 86_400 - 1), publicKey: testKey), .trial(daysLeft: 1))
        XCTAssertEqual(ProAccess.status(defaults: d, now: start.addingTimeInterval(7 * 86_400), publicKey: testKey), .free)
        // Setting the clock back after the end reopens the trial window: an offline trial can't tell. Documented, not fixed.
        XCTAssertEqual(ProAccess.status(defaults: d, now: start.addingTimeInterval(3 * 86_400), publicKey: testKey), .trial(daysLeft: 4))
    }

    /// Real keys signed with the production private key, passed only through the environment
    /// (PORTSIDE_PROD_KEY_PORTSIDE, PORTSIDE_PROD_KEY_OTHER); never stored in the repository.
    func testProductionKeysFromEnvironment() throws {
        let env = ProcessInfo.processInfo.environment
        guard let good = env["PORTSIDE_PROD_KEY_PORTSIDE"], let other = env["PORTSIDE_PROD_KEY_OTHER"] else {
            throw XCTSkip("production keys not provided")
        }
        XCTAssertTrue(LicenseKey.unlocksThisApp(good))
        XCTAssertTrue(LicenseKey.unlocksThisApp("  \"\(good.lowercased())\"\n"))
        XCTAssertFalse(LicenseKey.unlocksThisApp(other), "Healthy Battery / PanelLight key")
        XCTAssertNotNil(LicenseKey.read(other), "but it is a genuine key")
        var tampered = Array(good)
        tampered[good.count - 5] = tampered[good.count - 5] == "A" ? "B" : "A"
        XCTAssertFalse(LicenseKey.unlocksThisApp(String(tampered)))
        XCTAssertFalse(LicenseKey.unlocksThisApp(good, publicKey: testKey), "wrong public key")
    }
}

/// The free version: Pro actions don't run and point at the Pro page; with Pro (trial included) they do.
final class ProGateTests: XCTestCase {
    private var original: URL!
    private var temp: URL!

    override func setUp() {
        original = HistoryStore.directory
        temp = FileManager.default.temporaryDirectory.appendingPathComponent("PortsideGate-\(UUID().uuidString)")
        HistoryStore.directory = temp
    }

    override func tearDown() {
        ProAccess.override = nil
        HistoryStore.directory = original
        try? FileManager.default.removeItem(at: temp)
    }

    @MainActor
    func testFreeVersionLocksProActions() {
        ProAccess.override = .free
        let state = AppState(polling: false)
        XCTAssertFalse(state.isPro)
        XCTAssertFalse(state.requirePro())
        XCTAssertEqual(state.requestedPage, .pro)

        let closed = HistoryEntry(
            id: "closed", projectName: "Site", projectPath: "/site", port: 5173, framework: .vite, executable: "/bin/echo",
            arguments: [], environment: [:], displayCommand: "", customCommand: nil,
            firstSeen: Date(), lastSeen: Date(), lastStopped: Date(), lastStarted: nil, runCount: 1, isPinned: false
        )
        state.requestedPage = nil
        state.reopen(closed)
        XCTAssertEqual(state.requestedPage, .pro, "starting a closed server again is Pro")
        XCTAssertNil(state.openStates["closed"], "nothing was started")
    }

    @MainActor
    func testTrialAndEarlyUsersPass() {
        for status in [ProAccess.Status.trial(daysLeft: 1), .earlyAdopter, .licensed] {
            ProAccess.override = status
            let state = AppState(polling: false)
            XCTAssertTrue(state.isPro)
            XCTAssertTrue(state.requirePro())
            XCTAssertNil(state.requestedPage)
        }
    }
}

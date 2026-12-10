import Foundation
import CryptoKit

/// Pro license keys ("BEA1-…"), verified offline: no network call is ever needed to unlock Pro.
/// The format is shared by every app and the license server (lisans-sunucusu/src/license.js):
/// base32 of a 12-byte payload (format version, product bits, issue day, random id) followed
/// by its Ed25519 signature over "BEA-LICENSE-v1" + payload.
enum LicenseKey {
    static let prefix = "BEA1-"
    /// Product bit for Portside (Healthy Battery 1, PanelLight 2).
    static let productBit: UInt8 = 4
    static let productionPublicKey = Data(base64Encoded: "MiXeYO2SFnDRFbGAsGtcqOlzaZQk/cjqUcrVYU4JV04=")!

    struct Info: Equatable {
        let products: UInt8
        /// Issue day, "yyyy-MM-dd" (UTC).
        let issued: String
        let id: String
    }

    private static let context = Array("BEA-LICENSE-v1".utf8)
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8)
    private static let epoch = Date(timeIntervalSince1970: 1_767_225_600) // 2026-01-01 UTC

    /// Ignores anything outside the base32 alphabet, so pasted spaces, dashes and line breaks don't matter.
    static func base32Decode(_ text: String) -> [UInt8] {
        var bits = 0, value = 0
        var out: [UInt8] = []
        for scalar in text.uppercased().utf8 {
            guard let index = alphabet.firstIndex(of: scalar) else { continue }
            value = (value << 5) | index
            bits += 5
            if bits >= 8 {
                out.append(UInt8((value >> (bits - 8)) & 0xFF))
                bits -= 8
            }
            value &= 0xFFFF
        }
        return out
    }

    /// The key's bytes wherever "BEA1-" starts in the pasted text, so quotes, "Key:" labels, invisible
    /// characters from mail clients or a repeated paste around it don't matter (the signature still decides).
    static func keyBytes(_ text: String) -> [UInt8]? {
        let upper = text.uppercased()
        guard let start = upper.range(of: prefix) else { return nil }
        let bytes = base32Decode(String(upper[start.upperBound...]))
        guard bytes.count >= 76 else { return nil }
        return Array(bytes.prefix(76))
    }

    static func base32Encode(_ bytes: [UInt8]) -> String {
        var out: [UInt8] = []
        var bits = 0, value = 0
        for byte in bytes {
            value = (value << 8) | Int(byte); bits += 8
            while bits >= 5 { out.append(alphabet[(value >> (bits - 5)) & 31]); bits -= 5 }
            value &= 0xFF
        }
        if bits > 0 { out.append(alphabet[(value << (5 - bits)) & 31]) }
        return String(decoding: out, as: UTF8.self)
    }

    static func read(_ key: String, publicKey: Data = productionPublicKey) -> Info? {
        guard let bytes = keyBytes(key), bytes[0] == 1,
              let verifier = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey) else { return nil }
        let payload = Array(bytes[0..<12])
        guard verifier.isValidSignature(Data(bytes[12..<76]), for: Data(context + payload)) else { return nil }
        let day = Int(payload[2]) << 8 | Int(payload[3])
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        let issued = formatter.string(from: epoch.addingTimeInterval(Double(day) * 86_400))
        let id = payload[4...].map { String(format: "%02x", $0) }.joined()
        return Info(products: payload[1], issued: issued, id: id)
    }

    static func unlocksThisApp(_ key: String, publicKey: Data = productionPublicKey) -> Bool {
        guard let info = read(key, publicKey: publicKey) else { return false }
        return info.products & productBit != 0
    }
}

/// Who has Pro: people who used Portside before Pro existed (kept free for good), a valid license,
/// or a 7-day trial that starts on a new install. Everything lives in UserDefaults; nothing is sent anywhere.
enum ProAccess {
    static let licenseKeyDefault = "proLicenseKey"
    static let trialStartDefault = "proTrialStart"
    static let earlyAdopterDefault = "proEarlyAdopter"
    static let initializedDefault = "proAccessInitializedV1"
    static let trialDays = 7
    static let didChange = Notification.Name("PortsideProAccessDidChange")
    static let purchaseURL = URL(string: "https://portsidemac.com/pro?from=app")!
    static let restoreURL = URL(string: "https://portsidemac.com/pro#restore")!

    enum Status: Equatable {
        case earlyAdopter
        case licensed
        case trial(daysLeft: Int)
        case free

        var isPro: Bool { self != .free }
    }

    /// Set by the headless self-test (PORTSIDE_PRO) so screenshots and checks don't depend on this Mac's state.
    nonisolated(unsafe) static var override: Status?

    static func status(defaults: UserDefaults = .standard, now: Date = Date(),
                       publicKey: Data = LicenseKey.productionPublicKey) -> Status {
        if let override { return override }
        if defaults.bool(forKey: earlyAdopterDefault) { return .earlyAdopter }
        if let key = defaults.string(forKey: licenseKeyDefault), verified(key, publicKey: publicKey) { return .licensed }
        if let start = defaults.object(forKey: trialStartDefault) as? Date {
            let elapsed = max(0, now.timeIntervalSince(start))
            let left = trialDays - Int(elapsed / 86_400)
            if left > 0 { return .trial(daysLeft: left) }
        }
        return .free
    }

    static var isPro: Bool { status().isPro }

    /// Settings that only exist if this Mac ran Portside 1.0.x. `hasLaunchedBefore` is set by every first launch
    /// of those versions; the bootstrap runs before this version sets anything.
    static let existingUserDefaults = ["hasLaunchedBefore", "openBrowserAfterReopen", "ignoredPaths", "sitePreviews", "globalShortcuts"]
    static let existingUserFiles = ["history.json"]

    static func looksLikeExistingUser(defaults: UserDefaults, supportDirectory: URL,
                                      fileExists: (String) -> Bool = FileManager.default.fileExists(atPath:)) -> Bool {
        existingUserDefaults.contains { defaults.object(forKey: $0) != nil }
            || existingUserFiles.contains { fileExists(supportDirectory.appendingPathComponent($0).path) }
    }

    /// Runs once per Mac, at launch, before anything creates the data folder or defaults:
    /// an existing user keeps Pro for free for good, a new install starts the 7-day trial.
    ///
    /// The decision is also kept in a small file next to the history (`pro-access.plist`): deleting
    /// Portside's settings alone must neither restart the trial nor, because history.json is still
    /// there, turn a new user whose trial ended into an early one. Settings win when both exist.
    static func bootstrapIfNeeded(defaults: UserDefaults = .standard, supportDirectory: URL, now: Date = Date(),
                                  fileExists: (String) -> Bool = FileManager.default.fileExists(atPath:)) {
        let recordURL = supportDirectory.appendingPathComponent(recordFileName)
        if defaults.bool(forKey: initializedDefault) {
            if !FileManager.default.fileExists(atPath: recordURL.path) {
                writeRecord(Record(earlyAdopter: defaults.bool(forKey: earlyAdopterDefault),
                                   trialStart: defaults.object(forKey: trialStartDefault) as? Date), to: recordURL)
            }
            return
        }
        let record = readRecord(recordURL) ?? {
            looksLikeExistingUser(defaults: defaults, supportDirectory: supportDirectory, fileExists: fileExists)
                ? Record(earlyAdopter: true, trialStart: nil)
                : Record(earlyAdopter: false, trialStart: now)
        }()
        if record.earlyAdopter { defaults.set(true, forKey: earlyAdopterDefault) }
        if let start = record.trialStart { defaults.set(start, forKey: trialStartDefault) }
        defaults.set(true, forKey: initializedDefault)
        writeRecord(record, to: recordURL)
    }

    static let recordFileName = "pro-access.plist"

    struct Record: Codable, Equatable {
        var earlyAdopter: Bool
        var trialStart: Date?
    }

    static func readRecord(_ url: URL) -> Record? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? PropertyListDecoder().decode(Record.self, from: data)
    }

    private static func writeRecord(_ record: Record, to url: URL) {
        guard let data = try? PropertyListEncoder().encode(record) else { return }
        try? PrivateFiles.write(data, to: url)
    }

    /// Stores the key only if it is valid for this app.
    @discardableResult
    static func activate(_ key: String, defaults: UserDefaults = .standard,
                         publicKey: Data = LicenseKey.productionPublicKey) -> Bool {
        guard LicenseKey.unlocksThisApp(key, publicKey: publicKey), let bytes = LicenseKey.keyBytes(key) else { return false }
        let clean = LicenseKey.prefix + LicenseKey.base32Encode(bytes)
        defaults.set(clean, forKey: licenseKeyDefault)
        NotificationCenter.default.post(name: didChange, object: nil)
        return true
    }

    static func deactivate(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: licenseKeyDefault)
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    /// "portside://activate?key=BEA1-…" from the purchase page.
    static func key(fromActivationURL url: URL) -> String? {
        guard url.scheme?.lowercased() == "portside", url.host?.lowercased() == "activate",
              let key = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "key" })?.value else { return nil }
        return key
    }

    // Views ask often; a signature check is cheap but there is no reason to repeat it.
    private static let cacheLock = NSLock()
    nonisolated(unsafe) private static var cache: (key: String, publicKey: Data, valid: Bool)?

    private static func verified(_ key: String, publicKey: Data) -> Bool {
        cacheLock.lock(); defer { cacheLock.unlock() }
        if let cache, cache.key == key, cache.publicKey == publicKey { return cache.valid }
        let valid = LicenseKey.unlocksThisApp(key, publicKey: publicKey)
        cache = (key, publicKey, valid)
        return valid
    }
}

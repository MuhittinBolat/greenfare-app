import Foundation
import Security
import notify

/// Uygulama ile yayın uzantısı arasındaki alışveriş. Uygulama Grubu yerine paylaşılan anahtarlık kullanılır:
/// ek kayıt gerektirmez ve içerik cihazın kilidiyle şifrelidir. Kayıtlar yalnız bu telefonda kalır (ThisDeviceOnly).
enum SharedStore {
    private static let service = "greenfare"
    private static let group: String? = {
        guard let g = Bundle.main.object(forInfoDictionaryKey: "SharedKeychainGroup") as? String, !g.hasPrefix(".") else { return nil }
        return g
    }()

    private static func query(_ account: String?) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        if let account { q[kSecAttrAccount as String] = account }
        if let group { q[kSecAttrAccessGroup as String] = group }
        return q
    }

    @discardableResult
    static func set(_ account: String, _ data: Data) -> Bool {
        let up = SecItemUpdate(query(account) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if up == errSecSuccess { return true }
        var q = query(account)
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func get(_ account: String) -> Data? {
        var q = query(account); q[kSecReturnData as String] = true
        var out: CFTypeRef?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }

    static func delete(_ account: String) { SecItemDelete(query(account) as CFDictionary) }
    /// Anahtarlık, uygulama silinince de kalır; yeniden kurulumda eski kayıtlar temizlenir.
    static func wipe() { SecItemDelete(query(nil) as CFDictionary) }

    static func accounts(prefix: String) -> [String] {
        var q = query(nil)
        q[kSecReturnAttributes as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitAll
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let a = out as? [[String: Any]] else { return [] }
        return a.compactMap { $0[kSecAttrAccount as String] as? String }.filter { $0.hasPrefix(prefix) }.sorted()
    }

    // Uzantıdan uygulamaya sıralı mesaj kuyruğu. Uygulama kapalıysa mesajlar burada bekler.

    private static var seq = 0
    /// Dönen ad ile mesajın hâlâ bekleyip beklemediğine bakılabilir.
    @discardableResult
    static func post(_ message: [String: Any]) -> String? {
        guard let d = try? JSONSerialization.data(withJSONObject: message) else { return nil }
        seq += 1
        let account = String(format: "msg.%013lld.%06d", Int64(Date().timeIntervalSince1970 * 1000), seq)
        set(account, d)
        Signal.post(.message)
        return account
    }
    static func exists(_ account: String) -> Bool { SecItemCopyMatching(query(account) as CFDictionary, nil) == errSecSuccess }

    static func takeMessages() -> [[String: Any]] {
        accounts(prefix: "msg.").compactMap { a in
            defer { delete(a) }
            return get(a).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        }
    }
}

/// Süreçler arası işaretler (Darwin bildirimleri). Son nabız zamanı bildirimin durum değerinde taşınır; diske yazılmaz.
enum Signal: String {
    /// appFront: GreenFare'in kendi ekranı önde.
    case message, config, stop, readerBeat, appBeat, appFront, readerStarted, readerFinished
    private var name: String { "com.onaysoft.greenfare." + rawValue }
    private static var tokens: [String: Int32] = [:]
    private static let lock = NSLock()

    static func post(_ s: Signal) { notify_post(s.name) }

    static func observe(_ s: Signal, _ run: @escaping () -> Void) {
        var t: Int32 = 0
        notify_register_dispatch(s.name, &t, .main) { _ in run() }
    }

    private var token: Int32 {
        Self.lock.lock(); defer { Self.lock.unlock() }
        if let t = Self.tokens[name] { return t }
        var t: Int32 = 0
        notify_register_check(name, &t)
        Self.tokens[name] = t
        return t
    }
    func beat() { notify_set_state(token, UInt64(Date().timeIntervalSince1970)) }
    func clear() { notify_set_state(token, 0) }
    /// Son nabızdan beri geçen saniye; hiç nabız yoksa nil.
    var age: TimeInterval? {
        var v: UInt64 = 0
        guard notify_get_state(token, &v) == 0, v > 0 else { return nil }
        return Date().timeIntervalSince1970 - TimeInterval(v)
    }
}

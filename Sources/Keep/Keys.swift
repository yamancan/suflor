import Combine
import Foundation
import Security

/// The user's own keys, in the Mac's keychain. Never in a file, a log or a web address.
enum Keys {
    /// Speech needs one of them.
    enum Service: String, CaseIterable {
        case elevenLabs = "elevenlabs", openRouter = "openrouter"
        var name: String { self == .elevenLabs ? "ElevenLabs" : "OpenRouter" }
        var use: String {
            self == .elevenLabs ? tr("Hears the call, and knows the names in your brief") : tr("Hears the call and answers, the quickest way")
        }
        var page: URL {
            URL(string: self == .elevenLabs ? "https://elevenlabs.io/app/settings/api-keys" : "https://openrouter.ai/settings/keys")!
        }
        fileprivate var variable: String { rawValue.uppercased() + "_API_KEY" }
    }
    private static var known: [Service: String] = [:]
    private static let lock = NSLock()
    /// He entered one or took one away.
    static let changed = PassthroughSubject<Void, Never>()

    static func get(_ service: Service) -> String {
        lock.withLock {
            if let key = known[service] { return key }
            if isCheck { return "" }  // the checks know only the keys they make up
            let given = ProcessInfo.processInfo.environment[service.variable] ?? ""
            let key = !given.isEmpty ? given : read(service)
            known[service] = key
            return key
        }
    }
    /// False: the keychain refused, and the key is only known until the app ends.
    @discardableResult static func set(_ key: String, for service: Service) -> Bool {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        lock.withLock { known[service] = key }
        defer { changed.send() }
        if isCheck { return true }  // the checks never touch the keychain
        save(key, service)
        return read(service) == key
    }
    private static func save(_ key: String, _ service: Service) {
        SecItemDelete(query(service) as CFDictionary)
        guard !key.isEmpty else { return }
        SecItemAdd(query(service).merging([kSecValueData as String: Data(key.utf8)]) { $1 } as CFDictionary, nil)
    }

    private static func query(_ service: Service) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Suflor", kSecAttrAccount as String: service.rawValue]
    }
    private static func read(_ service: Service) -> String {
        var found: CFTypeRef?
        SecItemCopyMatching(query(service).merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &found)
        return (found as? Data).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}

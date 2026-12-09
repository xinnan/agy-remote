import CryptoKit
import Foundation

enum BoardConfigError: LocalizedError {
    case invalidOrigin

    var errorDescription: String? {
        switch self {
        case .invalidOrigin:
            return "无效的服务器地址"
        }
    }
}

enum BoardConfig {
    private static let keyOrigin = "agy_remote_server_origin"
    private static let keyToken = "agy_remote_server_token"
    private static let keyName = "agy_remote_server_name"
    private static let keyProfiles = "agy_remote_saved_profiles"
    private static let keyLiquidGlass = "agy_remote_liquid_glass_enabled"
    private static let defaultPort = 4090
    private static let maxProfiles = 8

    struct ServerProfile: Codable, Equatable {
        let name: String
        let origin: String
        let token: String

        init(name: String, origin: String, token: String) {
            self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            self.origin = origin.trimmingCharacters(in: .whitespacesAndNewlines)
            self.token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        func displayLabel() -> String {
            let stripped = BoardConfig.stripScheme(origin)
            if !name.isEmpty && name != origin {
                return "\(name) (\(stripped))"
            }
            return stripped
        }
    }

    struct ParsedPairing: Equatable {
        let name: String
        let origin: String
        let token: String

        init(name: String?, origin: String?, token: String?) {
            self.name = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            self.origin = (origin ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            self.token = (token ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    static var appVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.1.0"
    }

    static func getOrigin() -> String {
        (UserDefaults.standard.string(forKey: keyOrigin) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func getToken() -> String {
        (UserDefaults.standard.string(forKey: keyToken) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func getName() -> String {
        (UserDefaults.standard.string(forKey: keyName) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isConfigured() -> Bool {
        !getOrigin().isEmpty
    }

    static func isLiquidGlassEnabled() -> Bool {
        if UserDefaults.standard.object(forKey: keyLiquidGlass) == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: keyLiquidGlass)
    }

    static func setLiquidGlassEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: keyLiquidGlass)
    }

    static func getBoardUrl() -> String {
        let origin = getOrigin()
        return origin.isEmpty ? "" : "\(origin)/"
    }

    static func saveActive(name: String?, rawOrigin: String, token: String?) throws {
        let origin = normalizeOrigin(rawOrigin)
        if origin.isEmpty {
            throw BoardConfigError.invalidOrigin
        }
        let cleanToken = (token ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var cleanName = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanName.isEmpty {
            cleanName = stripScheme(origin)
        }

        let existing = getSavedProfiles()
        var updated: [ServerProfile] = [ServerProfile(name: cleanName, origin: origin, token: cleanToken)]
        for profile in existing {
            if profile.origin.caseInsensitiveCompare(origin) == .orderedSame {
                continue
            }
            if updated.count >= maxProfiles {
                break
            }
            updated.append(profile)
        }

        let defaults = UserDefaults.standard
        defaults.set(origin, forKey: keyOrigin)
        defaults.set(cleanToken, forKey: keyToken)
        defaults.set(cleanName, forKey: keyName)
        if let encoded = try? JSONEncoder().encode(updated) {
            defaults.set(encoded, forKey: keyProfiles)
        }
    }

    static func getSavedProfiles() -> [ServerProfile] {
        guard let data = UserDefaults.standard.data(forKey: keyProfiles),
              let decoded = try? JSONDecoder().decode([ServerProfile].self, from: data) else {
            return []
        }
        var out: [ServerProfile] = []
        for item in decoded {
            let norm = normalizeOrigin(item.origin)
            if norm.isEmpty { continue }
            out.append(ServerProfile(name: item.name, origin: norm, token: item.token))
        }
        return out
    }

    static func removeProfile(origin originToRemove: String) {
        if originToRemove.isEmpty { return }
        let remaining = getSavedProfiles().filter {
            $0.origin.caseInsensitiveCompare(originToRemove) != .orderedSame
        }
        if let encoded = try? JSONEncoder().encode(remaining) {
            UserDefaults.standard.set(encoded, forKey: keyProfiles)
        }
    }

    static func normalizeOrigin(_ raw: String?) -> String {
        guard let raw else { return "" }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "" }

        let candidate = trimmed.contains("://") ? trimmed : "http://\(trimmed)"
        guard let components = URLComponents(string: candidate) else {
            return ""
        }
        guard let rawScheme = components.scheme?.lowercased(),
              rawScheme == "http" || rawScheme == "https" else {
            return ""
        }
        guard let rawHost = components.host?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawHost.isEmpty else {
            return ""
        }

        let host: String
        if rawHost.contains(":") && !rawHost.hasPrefix("[") {
            host = "[\(rawHost)]"
        } else {
            host = rawHost
        }

        let hadExplicitPort = trimmed.range(of: #".*:[0-9]+($|[/?#].*)"#, options: .regularExpression) != nil
        var port = components.port
        if port == nil && rawScheme == "http" && !hadExplicitPort {
            port = defaultPort
        }

        if let port, port > 0 {
            return "\(rawScheme)://\(host):\(port)"
        }
        return "\(rawScheme)://\(host)"
    }

    static func parsePairingString(_ rawText: String?) -> ParsedPairing? {
        guard let rawText else { return nil }
        var text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return nil }

        // Pick first line containing agyremote:// or http(s):// if user pasted a multi-line snippet
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = line.lowercased()
            if lower.hasPrefix("agyremote://") || lower.hasPrefix("http://") || lower.hasPrefix("https://") {
                text = line
                break
            }
        }

        if text.lowercased().hasPrefix("agyremote://") {
            guard let comps = URLComponents(string: text) else { return nil }
            let queryItems = comps.queryItems ?? []
            let urlParam = queryItems.first(where: { $0.name == "url" })?.value
                ?? queryItems.first(where: { $0.name == "host" })?.value
            let origin = normalizeOrigin(urlParam)
            if origin.isEmpty { return nil }
            let token = queryItems.first(where: { $0.name == "token" })?.value
            let name = queryItems.first(where: { $0.name == "name" })?.value
            return ParsedPairing(name: name, origin: origin, token: token)
        }

        let candidate = text.contains("://") ? text : "http://\(text)"
        guard let comps = URLComponents(string: candidate) else { return nil }
        let origin = normalizeOrigin(text)
        if origin.isEmpty { return nil }

        var token = comps.queryItems?.first(where: { $0.name == "token" })?.value
        if token == nil || token?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
            if let frag = comps.fragment, frag.hasPrefix("token=") {
                let valueStart = frag.index(frag.startIndex, offsetBy: 6)
                let slice: Substring
                if let amp = frag[valueStart...].firstIndex(of: "&") {
                    slice = frag[valueStart..<amp]
                } else {
                    slice = frag[valueStart...]
                }
                let rawFragToken = String(slice)
                token = rawFragToken.removingPercentEncoding ?? rawFragToken
            }
        }
        return ParsedPairing(name: "", origin: origin, token: token)
    }

    static func eventIdKeyForOrigin(_ origin: String) -> String {
        let clean = origin.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let digest = SHA256.hash(data: Data(clean.utf8))
        let hexPrefix = digest.prefix(6).map { String(format: "%02x", $0) }.joined()
        return "agy_last_event_id_\(hexPrefix)"
    }

    static func stripScheme(_ origin: String) -> String {
        if let range = origin.range(of: #"^https?://"#, options: [.regularExpression, .caseInsensitive]) {
            return String(origin[range.upperBound...])
        }
        return origin
    }
}

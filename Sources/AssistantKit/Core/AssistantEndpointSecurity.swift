//
//  AssistantEndpointSecurity.swift
//  AssistantKit
//
//  Zero-dependency URL credential redaction, JSON body secret scrubbing,
//  and endpoint-origin binding helpers so Keychain credentials are never
//  leaked in exports/logs or silently sent to a redirected endpoint origin.
//

import Foundation

public nonisolated enum AssistantEndpointSecurity {
    private static let exactSensitiveKeys: Set<String> = [
        "key", "api_key", "apikey", "api-key",
        "token", "access_token", "access-token", "auth_token", "auth-token", "id_token", "refresh_token",
        "auth", "authorization", "bearer",
        "secret", "client_secret", "client-secret",
        "password", "passwd", "pwd",
        "credential", "credentials",
        "sig", "signature", "x-api-key", "x-auth-token", "x-goog-api-key",
        "anthropic-api-key", "openai-api-key", "private_key", "private-key",
    ]

    private static let sensitiveSubstrings: [String] = [
        "api_key", "apikey", "api-key",
        "access_token", "auth_token", "secret", "password", "credential", "private_key",
    ]

    /// Deterministic 64-bit FNV-1a hash (stable across launches, unlike Swift's seeded `Hasher`).
    public static func stableHash(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x0000_0100_0000_01B3
        }
        return hash
    }

    public static func stableHash(_ strings: [String]) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for part in strings {
            for byte in part.utf8 {
                hash ^= UInt64(byte)
                hash &*= 0x0000_0100_0000_01B3
            }
            // Field separator prevents ["ab", "c"] colliding with ["a", "bc"].
            hash ^= 0x1F
            hash &*= 0x0000_0100_0000_01B3
        }
        return hash
    }

    /// Normalizes a URL string into `scheme://host[:nonDefaultPort]` in lowercase.
    public static func normalizedOrigin(from rawURL: String) -> String? {
        var trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !trimmed.contains("://") {
            trimmed = "https://" + trimmed
        }
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(), !scheme.isEmpty,
              let host = components.host?.lowercased(), !host.isEmpty
        else { return nil }

        let formattedHost = host.contains(":") ? "[\(host)]" : host
        if let port = components.port {
            let isDefault = (scheme == "https" && port == 443) || (scheme == "http" && port == 80)
            if !isDefault {
                return "\(scheme)://\(formattedHost):\(port)"
            }
        }
        return "\(scheme)://\(formattedHost)"
    }

    /// Returns `true` when a key name likely holds an API key, token, secret, or password.
    public static func isSensitiveCredentialKey(_ key: String) -> Bool {
        let lower = key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return false }
        if exactSensitiveKeys.contains(lower) { return true }
        return sensitiveSubstrings.contains { lower.contains($0) }
    }

    /// Strips URL userinfo (`user:pass@`) and replaces credential query parameter values with `REDACTED`.
    public static func redactURL(_ rawURL: String) -> String {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var components = URLComponents(string: trimmed) else {
            return rawURL
        }
        var changed = false
        if components.user != nil || components.password != nil {
            components.user = nil
            components.password = nil
            changed = true
        }
        if let items = components.queryItems, !items.isEmpty {
            let updated = items.map { item -> URLQueryItem in
                guard isSensitiveCredentialKey(item.name), item.value?.isEmpty == false else {
                    return item
                }
                changed = true
                return URLQueryItem(name: item.name, value: "REDACTED")
            }
            if changed {
                components.queryItems = updated
            }
        }
        guard changed else { return rawURL }
        return components.string ?? rawURL
    }

    /// True when `rawURL` embeds userinfo credentials or a credential-bearing query parameter.
    public static func urlContainsCredentials(_ rawURL: String) -> Bool {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let components = URLComponents(string: trimmed) else { return false }
        if components.user != nil || components.password != nil { return true }
        if let items = components.queryItems {
            return items.contains { isSensitiveCredentialKey($0.name) && ($0.value?.isEmpty == false) }
        }
        return false
    }

    /// Recursively removes credential-bearing entries from extra JSON body dictionaries.
    public static func sanitizeAdditionalBodyFields(
        _ fields: [String: AssistantJSONValue]
    ) -> [String: AssistantJSONValue] {
        var result: [String: AssistantJSONValue] = [:]
        result.reserveCapacity(fields.count)
        for (key, value) in fields where !isSensitiveCredentialKey(key) {
            result[key] = sanitizeJSONValue(value)
        }
        return result
    }

    private static func sanitizeJSONValue(_ value: AssistantJSONValue) -> AssistantJSONValue {
        switch value {
        case let .object(dict):
            return .object(sanitizeAdditionalBodyFields(dict))
        case let .array(items):
            return .array(items.map(sanitizeJSONValue))
        default:
            return value
        }
    }

    /// Returns `true` when `config` binds its stored Keychain credential to a different
    /// origin (`scheme://host[:port]`) than its current `baseURL`.
    public static func hasEndpointOriginMismatch(for config: AIProviderConfig) -> Bool {
        guard let bound = config.boundEndpointOrigin?.trimmingCharacters(in: .whitespacesAndNewlines),
              !bound.isEmpty
        else { return false }
        guard let current = normalizedOrigin(from: config.baseURL) else {
            return true
        }
        return current.caseInsensitiveCompare(bound) != .orderedSame
    }
}

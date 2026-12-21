import Foundation

enum LegacyMigration {
    static let legacyBundleID = "local.luma.monitor"
    static let migratedFlagKey = "glimMigratedFromLuma"
    static let legacyWindowFrameKey = "NSWindow Frame LumaDashboard"
    static let newWindowFrameKey = "NSWindow Frame GlimDashboard"

    /// Copies defaults once from the legacy `local.luma.monitor` domain into `defaults`.
    /// Never modifies or deletes the legacy domain.
    static func runIfNeeded(defaults: UserDefaults = .standard) {
        if defaults.bool(forKey: migratedFlagKey) {
            return
        }
        guard let legacyDomain = defaults.persistentDomain(forName: legacyBundleID) else {
            defaults.set(true, forKey: migratedFlagKey)
            return
        }
        migrate(from: legacyDomain, into: defaults)
    }

    /// Pure dictionary migration helper for unit tests without touching real defaults.
    @discardableResult
    static func migrate(from source: [String: Any], into destination: inout [String: Any]) -> Int {
        if (destination[migratedFlagKey] as? Bool) == true {
            return 0
        }
        var copied = 0
        for (key, value) in source {
            if key == migratedFlagKey || key == legacyWindowFrameKey { continue }
            guard destination[key] == nil else { continue }
            destination[key] = value
            copied += 1
        }
        if let frame = source[legacyWindowFrameKey], destination[newWindowFrameKey] == nil {
            destination[newWindowFrameKey] = frame
            copied += 1
        }
        destination[migratedFlagKey] = true
        return copied
    }

    /// UserDefaults-backed migration helper for unit tests with isolated suite defaults.
    @discardableResult
    static func migrate(from source: [String: Any], into destination: UserDefaults) -> Int {
        if destination.bool(forKey: migratedFlagKey) {
            return 0
        }
        var copied = 0
        for (key, value) in source {
            if key == migratedFlagKey || key == legacyWindowFrameKey { continue }
            guard destination.object(forKey: key) == nil else { continue }
            destination.set(value, forKey: key)
            copied += 1
        }
        if let frame = source[legacyWindowFrameKey], destination.object(forKey: newWindowFrameKey) == nil {
            destination.set(frame, forKey: newWindowFrameKey)
            copied += 1
        }
        destination.set(true, forKey: migratedFlagKey)
        return copied
    }
}

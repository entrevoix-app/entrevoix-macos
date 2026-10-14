import Foundation
import XCTest
import EntrevoixCore
import EntrevoixAppleAdapters
@testable import Entrevoix

final class PersistenceAndLoggingTests: XCTestCase {
    func testCompatiblePreferencesPreserveBytes() throws {
        for schema in ["current", "missing", "null", "legacy"] {
            try withStore { store, defaults in
                let original = AppPreferences(
                    trimLeadingAndTrailingSilence: false,
                    reduceLongInternalPauses: false,
                    outputMode: .clipboard
                )
                var json = try XCTUnwrap(JSONSerialization.jsonObject(
                    with: JSONEncoder().encode(original)
                ) as? [String: Any])
                switch schema {
                case "missing": json.removeValue(forKey: "schemaVersion")
                case "null": json["schemaVersion"] = NSNull()
                case "legacy": json["schemaVersion"] = 8
                default: break
                }
                let data = try JSONSerialization.data(withJSONObject: json)
                defaults.set(data, forKey: "entrevoix.preferences")

                guard case .loaded(let loaded) = store.load() else {
                    return XCTFail("Expected compatible preferences: \(schema)")
                }
                var expected = original
                if schema != "current" { expected.schemaVersion = 8 }
                XCTAssertEqual(loaded, expected)
                XCTAssertEqual(defaults.data(forKey: "entrevoix.preferences"), data)
                XCTAssertFalse(FileManager.default.fileExists(atPath: recoveryURL.path))
                XCTAssertFalse(store.didLoadFreshPreferences)
            }
        }
    }

    func testCorruptCurrentPreferencesRecover() throws {
        for variant in ["not-json", "invalid-header"] + InvalidPreferenceRemainder.allCases.map(\.rawValue) {
            try withStore { store, defaults in
                let data: Data
                if variant == "not-json" {
                    data = Data("not-json".utf8)
                } else {
                    let encoded: Data
                    if let remainder = InvalidPreferenceRemainder(rawValue: variant) {
                        encoded = try futurePreferencesData(variant: remainder)
                    } else {
                        encoded = try JSONEncoder().encode(AppPreferences(
                            trimLeadingAndTrailingSilence: false,
                            reduceLongInternalPauses: false,
                            outputMode: .clipboard
                        ))
                    }
                    var json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
                    json["schemaVersion"] = variant == "invalid-header"
                        ? "invalid" : AppPreferences.currentSchemaVersion as Any
                    data = try JSONSerialization.data(withJSONObject: json)
                }
                defaults.set(data, forKey: "entrevoix.preferences")

                guard case .recovered(let recovered) = store.load() else {
                    return XCTFail("Expected preferences recovery: \(variant)")
                }
                XCTAssertEqual(recovered, AppPreferences())
                XCTAssertEqual(try Data(contentsOf: recoveryURL), data)
                let replacement = try XCTUnwrap(defaults.data(forKey: "entrevoix.preferences"))
                XCTAssertEqual(try JSONDecoder().decode(AppPreferences.self, from: replacement), AppPreferences())
                XCTAssertFalse(store.didLoadFreshPreferences)
            }
        }
    }

    func testFreshLoadSaveAndReset() {
        withStore { store, defaults in
            guard case .loaded(let initial) = store.load() else {
                return XCTFail("Expected default preferences")
            }
            XCTAssertEqual(initial, AppPreferences())
            XCTAssertTrue(store.didLoadFreshPreferences)
            XCTAssertNil(defaults.data(forKey: "entrevoix.preferences"))
            XCTAssertFalse(FileManager.default.fileExists(atPath: recoveryURL.path))

            store.save(AppPreferences(schemaVersion: 1, outputMode: .clipboard))
            guard case .loaded(let loaded) = store.load() else {
                return XCTFail("Expected saved preferences")
            }
            XCTAssertEqual(loaded.schemaVersion, AppPreferences.currentSchemaVersion)
            XCTAssertEqual(loaded.outputMode, .clipboard)
            XCTAssertFalse(store.didLoadFreshPreferences)
            XCTAssertFalse(FileManager.default.fileExists(atPath: recoveryURL.path))
            store.reset()
            XCTAssertNil(defaults.data(forKey: "entrevoix.preferences"))
        }
    }

    func testLegacyPreferencesAreCopiedWithoutOverwritingEntrevoixValues() throws {
        let suite = "EntrevoixMigrationTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        var legacyPreferences = AppPreferences()
        legacyPreferences.sttLanguage = .french
        let legacyData = try JSONEncoder().encode(legacyPreferences)
        let currentData = try JSONEncoder().encode(AppPreferences())
        let legacyDomain: [String: Any] = [
            LegacyMurmureMigration.legacyPreferencesKey: legacyData,
            "KeyboardShortcuts_dictation": "legacy-shortcut"
        ]
        defaults.set(currentData, forKey: LegacyMurmureMigration.currentPreferencesKey)

        LegacyMurmureMigration.run(defaults: defaults, legacyDomain: legacyDomain)

        XCTAssertEqual(defaults.data(forKey: LegacyMurmureMigration.currentPreferencesKey), currentData)
        XCTAssertEqual(defaults.string(forKey: "KeyboardShortcuts_dictation"), "legacy-shortcut")
        XCTAssertTrue(defaults.bool(forKey: LegacyMurmureMigration.completionKey))
    }

    func testLegacyPreferencesMigrationIsIdempotent() {
        let suite = "EntrevoixMigrationTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let legacyDomain: [String: Any] = ["KeyboardShortcuts_cancel": "escape"]

        LegacyMurmureMigration.run(defaults: defaults, legacyDomain: legacyDomain)
        defaults.set("new-value", forKey: "KeyboardShortcuts_cancel")
        LegacyMurmureMigration.run(defaults: defaults, legacyDomain: ["KeyboardShortcuts_cancel": "old-value"])

        XCTAssertEqual(defaults.string(forKey: "KeyboardShortcuts_cancel"), "new-value")
    }

    func testFreshInstallMigrationCreatesOnlyItsCompletionMarker() {
        let suite = "EntrevoixMigrationTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        LegacyMurmureMigration.run(defaults: defaults, legacyDomain: [:])

        XCTAssertNil(defaults.data(forKey: LegacyMurmureMigration.currentPreferencesKey))
        XCTAssertTrue(defaults.bool(forKey: LegacyMurmureMigration.completionKey))
    }

    func testUserDefaultsStoreSaveResetAndInvalidData() {
        withStore { store, defaults in
            guard case .loaded(let initial) = store.load() else {
                return XCTFail("Expected default preferences")
            }
            XCTAssertEqual(initial, AppPreferences())

            var preferences = AppPreferences(schemaVersion: 1)
            preferences.sttLanguage = .french
            store.save(preferences)
            guard case .loaded(let loaded) = store.load() else {
                return XCTFail("Expected valid preferences")
            }
            XCTAssertEqual(loaded.sttLanguage, .french)
            XCTAssertEqual(loaded.schemaVersion, AppPreferences.currentSchemaVersion)

            defaults.set(Data("not-json".utf8), forKey: "entrevoix.preferences")
            guard case .recovered(let recovered) = store.load() else {
                return XCTFail("Expected preferences recovery")
            }
            XCTAssertEqual(recovered, AppPreferences())
            XCTAssertTrue(FileManager.default.fileExists(atPath: recoveryURL.path))
            XCTAssertEqual(try? Data(contentsOf: recoveryURL), Data("not-json".utf8))

            store.reset()
            XCTAssertNil(defaults.data(forKey: "entrevoix.preferences"))
        }
    }

    func testFuturePreferencesAreRejectedWithoutOverwrite() throws {
        try withStore { store, defaults in
            var preferences = AppPreferences(schemaVersion: AppPreferences.currentSchemaVersion + 1)
            preferences.sttLanguage = .automatic
            let originalData = try JSONEncoder().encode(preferences)
            defaults.set(originalData, forKey: "entrevoix.preferences")

            guard case .incompatible(let schemaVersion) = store.load() else {
                return XCTFail("Expected future schema to be rejected")
            }
            XCTAssertEqual(schemaVersion, AppPreferences.currentSchemaVersion + 1)
            XCTAssertEqual(defaults.data(forKey: "entrevoix.preferences"), originalData)
        }
    }

    func testFuturePreferencesWithInvalidRemainderPreserveBytesAndRecovery() throws {
        for variant in InvalidPreferenceRemainder.allCases {
            for hasRecovery in [false, true] {
                try withStore { store, defaults in
                    let originalData = try futurePreferencesData(variant: variant)
                    XCTAssertThrowsError(try JSONDecoder().decode(AppPreferences.self, from: originalData))
                    defaults.set(originalData, forKey: "entrevoix.preferences")
                    let sentinel = Data("sentinel".utf8)
                    if hasRecovery {
                        try FileManager.default.createDirectory(
                            at: recoveryURL.deletingLastPathComponent(), withIntermediateDirectories: true
                        )
                        try sentinel.write(to: recoveryURL)
                    }

                    let result = store.load()

                    if case .incompatible(let schemaVersion) = result {
                        XCTAssertEqual(schemaVersion, AppPreferences.currentSchemaVersion + 1)
                    } else {
                        XCTFail("Expected incompatible future schema: \(variant), recovery present: \(hasRecovery)")
                    }
                    XCTAssertEqual(defaults.data(forKey: "entrevoix.preferences"), originalData)
                    XCTAssertFalse(store.didLoadFreshPreferences)
                    if hasRecovery {
                        XCTAssertEqual(try Data(contentsOf: recoveryURL), sentinel)
                    } else {
                        XCTAssertFalse(FileManager.default.fileExists(atPath: recoveryURL.path))
                    }
                }
            }
        }
    }

    @MainActor
    func testLogStorePreservesOrderAndClears() {
        let store = AppLogStore()
        store.log("first")
        store.log("second")

        XCTAssertEqual(store.entries.map(\.message), ["first", "second"])
        XCTAssertNotEqual(store.entries[0].id, store.entries[1].id)
        store.clear()
        XCTAssertTrue(store.entries.isEmpty)
    }

    private var recoveryURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("EntrevoixPersistenceTests.\(UUID().uuidString)", isDirectory: true)
        .appendingPathComponent("preferences-recovery.json")

    private func withStore(_ body: (UserDefaultsPreferencesStore, UserDefaults) throws -> Void) rethrows {
        let suite = "EntrevoixTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        recoveryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("EntrevoixPersistenceTests.\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("preferences-recovery.json")
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: recoveryURL.deletingLastPathComponent())
        }
        try body(UserDefaultsPreferencesStore(defaults: defaults, recoveryURL: recoveryURL), defaults)
    }
}

private enum InvalidPreferenceRemainder: String, CaseIterable {
    case triggerMode, outputMode, providerKind, cleanupEnabled, all
}

private func futurePreferencesData(variant: InvalidPreferenceRemainder) throws -> Data {
    let preferences = AppPreferences(
        schemaVersion: AppPreferences.currentSchemaVersion + 1,
        providerCatalog: [.remote(.compatible())]
    )
    let encoded = try JSONEncoder().encode(preferences)
    var json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    if variant == .triggerMode || variant == .all { json["triggerMode"] = "future" }
    if variant == .outputMode || variant == .all { json["outputMode"] = "future" }
    if variant == .cleanupEnabled || variant == .all { json["cleanupEnabled"] = "changed-type" }
    if variant == .providerKind || variant == .all {
        var catalog = try XCTUnwrap(json["providerCatalog"] as? [[String: Any]])
        var remote = try XCTUnwrap(catalog[0]["remote"] as? [String: Any])
        var profile = try XCTUnwrap(remote["_0"] as? [String: Any])
        profile["kind"] = "future"
        remote["_0"] = profile
        catalog[0]["remote"] = remote
        json["providerCatalog"] = catalog
    }
    return try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
}

import SwiftData

/// Version 3 of the library schema, and the current one: the live model
/// classes in `RadioModels.swift`.
///
/// It adds one optional attribute to ``ShoutKitSchemaV2``,
/// `RecentStation.syncID`, which the duplicate-recents merge keys on so that
/// every device keeps the same row (DECISIONS.md, 2026-12-06). Optional and
/// additive, as CloudKit requires. Any further change to a stored property
/// needs a new version first; `CONTRIBUTING.md` ("Changing a SwiftData model")
/// has the steps, and `ShoutKitSchemaTests` fails until they are followed.
public enum ShoutKitSchemaV3: VersionedSchema {
    public static var versionIdentifier: Schema.Version {
        Schema.Version(3, 0, 0)
    }

    public static var models: [any PersistentModel.Type] {
        [
            FavoriteStation.self,
            RecentStation.self,
            RecentlyHeardTrack.self,
        ]
    }
}

/// Every version the library store has had, oldest first, and how to get from
/// each to the next. ``ShoutKitModelContainer`` opens the store with it.
public enum ShoutKitMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] {
        [ShoutKitSchemaV1.self, ShoutKitSchemaV2.self, ShoutKitSchemaV3.self]
    }

    public static var stages: [MigrationStage] {
        [
            // Dropping a uniqueness constraint and adding defaults rewrites no rows.
            .lightweight(fromVersion: ShoutKitSchemaV1.self, toVersion: ShoutKitSchemaV2.self),
            // An added optional attribute: existing recents get `syncID == nil`.
            .lightweight(fromVersion: ShoutKitSchemaV2.self, toVersion: ShoutKitSchemaV3.self),
        ]
    }
}

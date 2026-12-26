import GRDB

extension AppDatabase {
    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("mvp-v1") { db in
            try db.execute(sql: MVPV1Schema.sql)
        }
        migrator.registerMigration("mvp-v2") { db in
            try db.execute(sql: MVPV2Schema.sql)
        }
        migrator.registerMigration("mvp-v3") { db in
            try db.execute(sql: MVPV3Schema.sql)
        }
        migrator.registerMigration("v1-v4-naming") { db in
            try db.execute(sql: V1V4NamingSchema.sql)
        }
        migrator.registerMigration("v1-v5-single-base") { db in
            try db.execute(sql: V1V5SingleBaseSchema.sql)
        }
        migrator.registerMigration("v1-v6-release-sort-marker") { db in
            try db.execute(sql: V1V6ReleaseSortMarkerSchema.sql)
        }
        // Rebuilds `builds`, so it relies on the migrator's default of checking foreign keys only
        // once the migration is done.
        migrator.registerMigration("v1-v7-recently-deleted") { db in
            try db.execute(sql: V1V7RecentlyDeletedSchema.sql)
        }
        migrator.registerMigration("v1-v8-image-sha1") { db in
            try db.execute(sql: V1V8ImageSHA1Schema.sql)
        }
        migrator.registerMigration("v1-v9-game-identity") { db in
            try db.execute(sql: V1V9GameIdentitySchema.sql)
        }
        migrator.registerMigration("v1-v10-library-model") { db in
            try db.execute(sql: V1V10LibraryModelSchema.sql)
        }
        migrator.registerMigration("v1-v11-save-compatibility") { db in
            try db.execute(sql: V1V11SaveCompatibilitySchema.sql)
        }
        migrator.registerMigration("v1-v12-system-screen-colors") { db in
            try db.execute(sql: V1V12SystemScreenColorsSchema.sql)
        }
        migrator.registerMigration("v1-v13-patch-step-inputs") { db in
            try db.execute(sql: "ALTER TABLE patch_recipe_items ADD COLUMN expected_input_sha256 TEXT")
        }
        migrator.registerMigration("v1-v14-metadata-provenance") { db in
            try db.execute(sql: V1V14MetadataProvenanceSchema.sql)
        }
        migrator.registerMigration("v1-v15-save-state-slots") { db in
            try db.execute(sql: V1V15SaveStateSlotsSchema.sql)
        }
        migrator.registerMigration("v1-v16-image-fingerprints") { db in
            try db.execute(sql: V1V16ImageFingerprintsSchema.sql)
        }
        migrator.registerMigration("v1-v17-manual-order") { db in
            try db.execute(sql: V1V17ManualOrderSchema.sql)
        }
        migrator.registerMigration("v1-v18-build-cheats") { db in
            try db.execute(sql: V1V18BuildCheatsSchema.sql)
        }
        migrator.registerMigration("v1-v19-timed-states") { db in
            try db.execute(sql: "ALTER TABLE save_states ADD COLUMN is_timed INTEGER NOT NULL DEFAULT 0 CHECK (is_timed IN (0, 1))")
        }
        migrator.registerMigration("v1-v20-captures") { db in
            try db.execute(sql: V1V20CapturesSchema.sql)
        }
        migrator.registerMigration("v1-v21-restore-state-provenance") { db in
            try db.execute(sql: """
                ALTER TABLE save_states ADD COLUMN restored_from_backup INTEGER NOT NULL DEFAULT 0
                CHECK (restored_from_backup IN (0, 1))
                """)
        }
        migrator.registerMigration("v1-v21-pending-save-migration") { db in
            try db.execute(sql: "ALTER TABLE save_profiles ADD COLUMN pending_migration_from_profile_id TEXT")
        }
        migrator.registerMigration("v1-v22-migrated-from-profile") { db in
            try db.execute(sql: "ALTER TABLE save_profiles ADD COLUMN migrated_from_profile_id TEXT")
        }
        migrator.registerMigration("v1-v23-recording-captures") { db in
            try db.execute(sql: V1V23RecordingCapturesSchema.sql)
        }
        migrator.registerMigration("v1-v24-screenshot-captures") { db in
            try db.execute(sql: V1V24ScreenshotCapturesSchema.sql)
        }
        migrator.registerMigration("v1-v25-safety-copy-kind") { db in
            try V1V25SafetyCopyKindSchema.migrate(db)
        }
        migrator.registerMigration("v1-v26-collections") { db in
            try db.execute(sql: V1V26CollectionsSchema.sql)
        }
        migrator.registerMigration("v1-v27-game-tags") { db in
            try db.execute(sql: "ALTER TABLE games ADD COLUMN tags_json TEXT NOT NULL DEFAULT '[]'")
        }
        return migrator
    }
}

/// Screen Colors moved from App Settings to each system's settings: the Game Boy palette to Game
/// Boy, color correction to Game Boy Color. A value chosen in App Settings before the move becomes
/// that system's value, unless the system already has one, and leaves App scope, where no screen
/// shows it anymore.
enum V1V12SystemScreenColorsSchema {
    static let sql = """
    INSERT OR IGNORE INTO settings_overrides (scope_type, scope_id, key, value_json)
    SELECT 'system', 'gb', key, value_json FROM settings_overrides
    WHERE scope_type = 'app' AND scope_id = 'app' AND key = 'dmgPalette';
    INSERT OR IGNORE INTO settings_overrides (scope_type, scope_id, key, value_json)
    SELECT 'system', 'gbc', key, value_json FROM settings_overrides
    WHERE scope_type = 'app' AND scope_id = 'app' AND key = 'colorCorrection';
    DELETE FROM settings_overrides
    WHERE scope_type = 'app' AND scope_id = 'app' AND key IN ('dmgPalette', 'colorCorrection');
    """
}

enum V1V11SaveCompatibilitySchema {
    static let sql = """
    CREATE TABLE build_save_declarations (
        first_build_id TEXT NOT NULL REFERENCES builds(id) ON DELETE CASCADE,
        second_build_id TEXT NOT NULL REFERENCES builds(id) ON DELETE CASCADE,
        compatibility TEXT NOT NULL CHECK (compatibility IN ('sharesSaves', 'doesNotShareSaves')),
        PRIMARY KEY (first_build_id, second_build_id),
        CHECK (first_build_id < second_build_id)
    );
    CREATE INDEX build_save_declarations_second ON build_save_declarations(second_build_id);
    """
}

/// Recently Deleted. A deleted Game, Build, Save Profile or state keeps its row, marked with the
/// deletion that hid it, until it is purged; a purged record leaves a tombstone for good.
///
/// A deleted Build keeps its ROM hash, so `builds` is rebuilt to let the one-ROM-per-Game rule and
/// the one-Base rule count only live Builds; SQLite can't drop a table constraint in place.
/// A Build's SHA-1, for matching No-Intro's data. Nullable: Builds imported before this are
/// filled at launch from their source files, and patched Builds have none.
enum V1V8ImageSHA1Schema {
    static let sql = """
    ALTER TABLE builds ADD COLUMN rom_sha1 TEXT;
    CREATE INDEX builds_rom_sha1 ON builds(rom_sha1);
    """
}

enum V1V7RecentlyDeletedSchema {
    private static let buildColumns = """
    id, game_id, system, display_name, rom_asset_id, rom_sha256, source_kind, parent_build_id,
    is_base, region, language, revision, version_string, version_sort_key,
    preferred_save_profile_id, pinned_core_id, pinned_core_version, core_pinned_at,
    created_at, modified_at, base_title, hack_title, author, translation, status
    """

    static let sql = #"""
    CREATE TABLE builds_new (
        id TEXT PRIMARY KEY NOT NULL,
        game_id TEXT NOT NULL REFERENCES games(id) ON DELETE CASCADE,
        system TEXT NOT NULL,
        display_name TEXT NOT NULL,
        rom_asset_id TEXT NOT NULL REFERENCES managed_assets(id),
        rom_sha256 TEXT NOT NULL,
        source_kind TEXT NOT NULL,
        parent_build_id TEXT REFERENCES builds(id) ON DELETE SET NULL,
        is_base INTEGER NOT NULL DEFAULT 0 CHECK (is_base IN (0, 1)),
        region TEXT,
        language TEXT,
        revision TEXT,
        version_string TEXT,
        version_sort_key TEXT,
        preferred_save_profile_id TEXT,
        pinned_core_id TEXT,
        pinned_core_version TEXT,
        core_pinned_at TEXT,
        created_at TEXT NOT NULL,
        modified_at TEXT NOT NULL,
        base_title TEXT,
        hack_title TEXT,
        author TEXT,
        translation TEXT,
        status TEXT,
        deletion_id TEXT
    );
    INSERT INTO builds_new (\#(buildColumns)) SELECT \#(buildColumns) FROM builds;
    DROP TABLE builds;
    ALTER TABLE builds_new RENAME TO builds;
    CREATE INDEX builds_game_id ON builds(game_id);
    CREATE INDEX builds_rom_sha256 ON builds(rom_sha256);
    CREATE UNIQUE INDEX builds_live_rom ON builds(game_id, rom_sha256) WHERE deletion_id IS NULL;
    CREATE UNIQUE INDEX builds_single_base ON builds(game_id) WHERE is_base = 1 AND deletion_id IS NULL;

    ALTER TABLE games ADD COLUMN deletion_id TEXT;
    ALTER TABLE save_profiles ADD COLUMN deletion_id TEXT;
    ALTER TABLE save_states ADD COLUMN deletion_id TEXT;

    CREATE TABLE library_deletions (
        id TEXT PRIMARY KEY NOT NULL,
        kind TEXT NOT NULL,
        title TEXT NOT NULL,
        game_id TEXT NOT NULL,
        deleted_at TEXT NOT NULL
    );

    CREATE TABLE tombstones (
        record_id TEXT PRIMARY KEY NOT NULL,
        record_kind TEXT NOT NULL,
        deleted_at TEXT NOT NULL,
        purged_at TEXT NOT NULL
    );
    """#
}

/// Version sort keys gained a suffix so a prerelease sorts before its release: "~" ends a release's
/// key. Keys stored before then were only ever a release's numbers, so each gains the "~".
enum V1V6ReleaseSortMarkerSchema {
    static let sql = #"""
    UPDATE builds SET version_sort_key = version_sort_key || '~'
    WHERE version_sort_key IS NOT NULL AND version_sort_key NOT GLOB '*[^0-9.]*';
    """#
}

enum V1V5SingleBaseSchema {
    static let sql = #"""
    UPDATE builds SET is_base = 0
    WHERE is_base = 1 AND id NOT IN (
        SELECT id FROM (
            SELECT builds.id,
                   ROW_NUMBER() OVER (
                       PARTITION BY game_id
                       ORDER BY CASE WHEN builds.id = games.preferred_build_id THEN 0 ELSE 1 END,
                                builds.created_at DESC, builds.id
                   ) AS base_rank
            FROM builds JOIN games ON games.id = builds.game_id
            WHERE is_base = 1 AND source_kind = 'importedROM'
        ) WHERE base_rank = 1
    );

    CREATE UNIQUE INDEX builds_single_base ON builds(game_id) WHERE is_base = 1;
    """#
}

enum V1V4NamingSchema {
    static let sql = #"""
    ALTER TABLE builds ADD COLUMN base_title TEXT;
    ALTER TABLE builds ADD COLUMN hack_title TEXT;
    ALTER TABLE builds ADD COLUMN author TEXT;
    ALTER TABLE builds ADD COLUMN translation TEXT;
    ALTER TABLE builds ADD COLUMN status TEXT;
    """#
}

enum MVPV1Schema {
    static let sql = #"""
    PRAGMA foreign_keys = ON;

    CREATE TABLE games (
        id TEXT PRIMARY KEY NOT NULL,
        primary_title TEXT NOT NULL,
        system_family TEXT NOT NULL,
        preferred_build_id TEXT,
        preferred_save_profile_id TEXT,
        created_at TEXT NOT NULL,
        modified_at TEXT NOT NULL
    );

    CREATE TABLE managed_assets (
        id TEXT PRIMARY KEY NOT NULL,
        kind TEXT NOT NULL,
        storage_class TEXT NOT NULL,
        content_sha256 TEXT NOT NULL,
        byte_length INTEGER NOT NULL CHECK (byte_length >= 0),
        relative_path TEXT NOT NULL UNIQUE,
        original_filename TEXT,
        provenance_json TEXT,
        integrity_status TEXT NOT NULL,
        created_at TEXT NOT NULL
    );

    CREATE UNIQUE INDEX managed_assets_dedup_source
    ON managed_assets(kind, content_sha256)
    WHERE storage_class = 'source';

    CREATE TABLE builds (
        id TEXT PRIMARY KEY NOT NULL,
        game_id TEXT NOT NULL REFERENCES games(id) ON DELETE CASCADE,
        system TEXT NOT NULL,
        display_name TEXT NOT NULL,
        rom_asset_id TEXT NOT NULL REFERENCES managed_assets(id),
        rom_sha256 TEXT NOT NULL,
        source_kind TEXT NOT NULL,
        parent_build_id TEXT REFERENCES builds(id) ON DELETE SET NULL,
        is_base INTEGER NOT NULL DEFAULT 0 CHECK (is_base IN (0, 1)),
        region TEXT,
        language TEXT,
        revision TEXT,
        version_string TEXT,
        version_sort_key TEXT,
        preferred_save_profile_id TEXT,
        pinned_core_id TEXT,
        pinned_core_version TEXT,
        core_pinned_at TEXT,
        created_at TEXT NOT NULL,
        modified_at TEXT NOT NULL,
        UNIQUE(game_id, rom_sha256)
    );

    CREATE INDEX builds_game_id ON builds(game_id);
    CREATE INDEX builds_rom_sha256 ON builds(rom_sha256);

    CREATE TABLE save_profiles (
        id TEXT PRIMARY KEY NOT NULL,
        game_id TEXT NOT NULL REFERENCES games(id) ON DELETE CASCADE,
        display_name TEXT NOT NULL,
        badge TEXT,
        battery_asset_id TEXT REFERENCES managed_assets(id) ON DELETE SET NULL,
        copied_from_profile_id TEXT REFERENCES save_profiles(id) ON DELETE SET NULL,
        rtc_context_json TEXT,
        total_playtime_seconds REAL NOT NULL DEFAULT 0,
        session_count INTEGER NOT NULL DEFAULT 0,
        last_played_at TEXT,
        created_at TEXT NOT NULL,
        modified_at TEXT NOT NULL
    );

    CREATE INDEX save_profiles_game_id ON save_profiles(game_id);

    CREATE TABLE save_states (
        id TEXT PRIMARY KEY NOT NULL,
        build_id TEXT NOT NULL REFERENCES builds(id) ON DELETE CASCADE,
        save_profile_id TEXT NOT NULL REFERENCES save_profiles(id) ON DELETE CASCADE,
        core_id TEXT NOT NULL,
        core_version TEXT NOT NULL,
        state_serialization_version TEXT NOT NULL,
        state_asset_id TEXT NOT NULL REFERENCES managed_assets(id),
        screenshot_asset_id TEXT REFERENCES managed_assets(id) ON DELETE SET NULL,
        kind TEXT NOT NULL,
        auto_sequence INTEGER,
        label TEXT,
        playtime_seconds REAL NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
    );

    CREATE INDEX save_states_context
    ON save_states(build_id, save_profile_id, created_at DESC);

    CREATE TABLE patch_recipes (
        id TEXT PRIMARY KEY NOT NULL,
        result_build_id TEXT NOT NULL UNIQUE REFERENCES builds(id) ON DELETE CASCADE,
        base_build_id TEXT NOT NULL REFERENCES builds(id) ON DELETE RESTRICT,
        expected_result_sha256 TEXT NOT NULL,
        created_at TEXT NOT NULL
    );

    CREATE TABLE patch_recipe_items (
        recipe_id TEXT NOT NULL REFERENCES patch_recipes(id) ON DELETE CASCADE,
        position INTEGER NOT NULL CHECK (position >= 0),
        patch_asset_id TEXT NOT NULL REFERENCES managed_assets(id) ON DELETE RESTRICT,
        enabled INTEGER NOT NULL DEFAULT 1 CHECK (enabled IN (0, 1)),
        PRIMARY KEY(recipe_id, position)
    );

    CREATE TABLE settings_overrides (
        scope_type TEXT NOT NULL,
        scope_id TEXT NOT NULL,
        key TEXT NOT NULL,
        value_json TEXT NOT NULL,
        PRIMARY KEY(scope_type, scope_id, key)
    );
    """#
}

/// Apply Anyway on patch recipes, and manually assigned Game artwork.
enum MVPV2Schema {
    static let sql = #"""
    ALTER TABLE patch_recipe_items
    ADD COLUMN ignores_base_mismatch INTEGER NOT NULL DEFAULT 0 CHECK (ignores_base_mismatch IN (0, 1));

    ALTER TABLE games
    ADD COLUMN artwork_asset_id TEXT REFERENCES managed_assets(id) ON DELETE SET NULL;
    """#
}

enum MVPV3Schema {
    static let sql = #"""
    CREATE TABLE build_toolchain_reports (
        build_id TEXT NOT NULL REFERENCES builds(id) ON DELETE CASCADE,
        detector TEXT NOT NULL,
        detector_version TEXT NOT NULL,
        corpus_revision TEXT NOT NULL,
        report_json TEXT NOT NULL,
        detected_at TEXT NOT NULL,
        PRIMARY KEY (build_id, detector)
    );

    ALTER TABLE save_profiles
    ADD COLUMN save_written_by_build_id TEXT REFERENCES builds(id) ON DELETE SET NULL;

    CREATE TABLE build_variable_maps (
        id TEXT PRIMARY KEY NOT NULL,
        build_id TEXT NOT NULL REFERENCES builds(id) ON DELETE CASCADE,
        asset_id TEXT NOT NULL REFERENCES managed_assets(id),
        format TEXT NOT NULL,
        source TEXT NOT NULL,
        original_filename TEXT NOT NULL,
        attached_at TEXT NOT NULL,
        UNIQUE (build_id, asset_id)
    );

    ALTER TABLE games
    ADD COLUMN lineage_source_game_id TEXT REFERENCES games(id) ON DELETE SET NULL;

    ALTER TABLE games
    ADD COLUMN lineage_source_title TEXT;
    """#
}


enum V1V9GameIdentitySchema {
    static let sql = """
    ALTER TABLE games ADD COLUMN has_player_title INTEGER NOT NULL DEFAULT 1 CHECK (has_player_title IN (0, 1));
    CREATE TABLE game_aliases (
        game_id TEXT NOT NULL REFERENCES games(id) ON DELETE CASCADE,
        title TEXT NOT NULL COLLATE NOCASE,
        PRIMARY KEY (game_id, title)
    );
    CREATE INDEX game_aliases_title ON game_aliases(title COLLATE NOCASE);
    ALTER TABLE builds ADD COLUMN base_game_reference_json TEXT;
    """
}

enum V1V10LibraryModelSchema {
    static let sql = """
    ALTER TABLE games ADD COLUMN is_favorite INTEGER NOT NULL DEFAULT 0 CHECK (is_favorite IN (0, 1));
    ALTER TABLE builds ADD COLUMN notes TEXT NOT NULL DEFAULT '';
    ALTER TABLE builds ADD COLUMN total_playtime_seconds REAL NOT NULL DEFAULT 0 CHECK (total_playtime_seconds >= 0);
    """
}

enum V1V14MetadataProvenanceSchema {
    static let sql = """
    CREATE TABLE game_metadata_provenance (
        game_id TEXT NOT NULL REFERENCES games(id) ON DELETE CASCADE,
        field TEXT NOT NULL CHECK (field = 'title'),
        source TEXT NOT NULL CHECK (source IN ('noIntro', 'romHeader', 'filename', 'patch', 'player')),
        confidence TEXT CHECK (confidence IN ('low', 'medium', 'high')),
        provided_value TEXT,
        recorded_at TEXT NOT NULL,
        PRIMARY KEY (game_id, field)
    );
    CREATE TABLE build_metadata_provenance (
        build_id TEXT NOT NULL REFERENCES builds(id) ON DELETE CASCADE,
        field TEXT NOT NULL CHECK (field IN ('displayName', 'region', 'language', 'revision', 'versionString',
            'baseTitle', 'hackTitle', 'author', 'translation', 'status')),
        source TEXT NOT NULL CHECK (source IN ('noIntro', 'romHeader', 'filename', 'patch', 'player')),
        confidence TEXT CHECK (confidence IN ('low', 'medium', 'high')),
        provided_value TEXT,
        recorded_at TEXT NOT NULL,
        PRIMARY KEY (build_id, field)
    );
    """
}


enum V1V15SaveStateSlotsSchema {
    static let sql = """
    ALTER TABLE save_states ADD COLUMN slot INTEGER;
    ALTER TABLE save_states ADD COLUMN is_pinned INTEGER NOT NULL DEFAULT 0 CHECK (is_pinned IN (0, 1));
    CREATE UNIQUE INDEX save_states_live_slot ON save_states(build_id, save_profile_id, slot)
    WHERE slot IS NOT NULL AND deletion_id IS NULL;
    """
}

enum V1V16ImageFingerprintsSchema {
    static let sql = """
    CREATE TABLE image_fingerprints (
        image_sha256 TEXT PRIMARY KEY NOT NULL,
        bank_size INTEGER NOT NULL CHECK (bank_size > 0),
        bank_hashes BLOB NOT NULL CHECK (length(bank_hashes) % 8 = 0),
        header_title TEXT NOT NULL,
        cartridge_type INTEGER NOT NULL CHECK (cartridge_type BETWEEN 0 AND 255),
        ram_size_code INTEGER NOT NULL CHECK (ram_size_code BETWEEN 0 AND 255),
        cgb_flag INTEGER NOT NULL CHECK (cgb_flag BETWEEN 0 AND 255)
    );
    CREATE TRIGGER remove_source_image_fingerprint AFTER DELETE ON managed_assets
    WHEN OLD.kind = 'sourceROM' AND NOT EXISTS (
        SELECT 1 FROM managed_assets WHERE kind = 'sourceROM' AND content_sha256 = OLD.content_sha256
    )
    BEGIN
        DELETE FROM image_fingerprints WHERE image_sha256 = OLD.content_sha256;
    END;
    """
}

/// The library's Manual sort: one row per Game the player has placed, by game ID and a position
/// counted from 0. A Game never placed has no row. Deleting a Game keeps its row, which goes only
/// when the Game itself is purged.
enum V1V17ManualOrderSchema {
    static let sql = """
    CREATE TABLE game_manual_positions (
        game_id TEXT PRIMARY KEY NOT NULL REFERENCES games(id) ON DELETE CASCADE,
        position INTEGER NOT NULL CHECK (position >= 0)
    );
    """
}

/// Each Build's cheats in the player's order, and the Build's Cheats On switch. A cheat's codes
/// are one per line. Cheats have no deletion mark of their own: they are hidden while their Build
/// is in Recently Deleted and go with it when it is purged.
enum V1V18BuildCheatsSchema {
    static let sql = """
    ALTER TABLE builds ADD COLUMN cheats_enabled INTEGER NOT NULL DEFAULT 1 CHECK (cheats_enabled IN (0, 1));
    CREATE TABLE build_cheats (
        id TEXT PRIMARY KEY NOT NULL,
        build_id TEXT NOT NULL REFERENCES builds(id) ON DELETE CASCADE,
        name TEXT NOT NULL,
        codes TEXT NOT NULL,
        is_enabled INTEGER NOT NULL DEFAULT 1 CHECK (is_enabled IN (0, 1)),
        position INTEGER NOT NULL CHECK (position >= 0),
        created_at TEXT NOT NULL,
        modified_at TEXT NOT NULL
    );
    CREATE INDEX build_cheats_build ON build_cheats(build_id, position);
    """
}

/// Captures take screenshots as well as prints and recordings. SQLite can't change a CHECK
/// constraint in place, so the table is rebuilt with every row kept.
enum V1V24ScreenshotCapturesSchema {
    private static let columns = """
    id, game_id, build_id, save_profile_id, kind, asset_id, is_pinned, created_at, modified_at, deletion_id
    """

    static let sql = #"""
    CREATE TABLE captures_new (
        id TEXT PRIMARY KEY NOT NULL,
        game_id TEXT NOT NULL REFERENCES games(id) ON DELETE CASCADE,
        build_id TEXT,
        save_profile_id TEXT,
        kind TEXT NOT NULL CHECK (kind IN ('print', 'recording', 'screenshot')),
        asset_id TEXT NOT NULL REFERENCES managed_assets(id),
        is_pinned INTEGER NOT NULL DEFAULT 0 CHECK (is_pinned IN (0, 1)),
        created_at TEXT NOT NULL,
        modified_at TEXT NOT NULL,
        deletion_id TEXT
    );
    INSERT INTO captures_new (\#(columns)) SELECT \#(columns) FROM captures;
    DROP TABLE captures;
    ALTER TABLE captures_new RENAME TO captures;
    CREATE INDEX captures_game ON captures(game_id, created_at);
    """#
}

/// Captures take recordings as well as prints. SQLite can't change a CHECK constraint in place, so
/// the table is rebuilt with every row kept.
enum V1V23RecordingCapturesSchema {
    private static let columns = """
    id, game_id, build_id, save_profile_id, kind, asset_id, is_pinned, created_at, modified_at, deletion_id
    """

    static let sql = #"""
    CREATE TABLE captures_new (
        id TEXT PRIMARY KEY NOT NULL,
        game_id TEXT NOT NULL REFERENCES games(id) ON DELETE CASCADE,
        build_id TEXT,
        save_profile_id TEXT,
        kind TEXT NOT NULL CHECK (kind IN ('print', 'recording')),
        asset_id TEXT NOT NULL REFERENCES managed_assets(id),
        is_pinned INTEGER NOT NULL DEFAULT 0 CHECK (is_pinned IN (0, 1)),
        created_at TEXT NOT NULL,
        modified_at TEXT NOT NULL,
        deletion_id TEXT
    );
    INSERT INTO captures_new (\#(columns)) SELECT \#(columns) FROM captures;
    DROP TABLE captures;
    ALTER TABLE captures_new RENAME TO captures;
    CREATE INDEX captures_game ON captures(game_id, created_at);
    """#
}

/// Prints kept in a Game's Captures. The Build and Save Profile have no foreign keys: a print stays
/// with its Game when either is deleted, and keeps naming it for the Build filter. A print goes to
/// Recently Deleted on its own or with its Game.
enum V1V20CapturesSchema {
    static let sql = """
    CREATE TABLE captures (
        id TEXT PRIMARY KEY NOT NULL,
        game_id TEXT NOT NULL REFERENCES games(id) ON DELETE CASCADE,
        build_id TEXT,
        save_profile_id TEXT,
        kind TEXT NOT NULL CHECK (kind IN ('print')),
        asset_id TEXT NOT NULL REFERENCES managed_assets(id),
        is_pinned INTEGER NOT NULL DEFAULT 0 CHECK (is_pinned IN (0, 1)),
        created_at TEXT NOT NULL,
        modified_at TEXT NOT NULL,
        deletion_id TEXT
    );
    CREATE INDEX captures_game ON captures(game_id, created_at);
    """
}

/// Marks the copies safety steps kept, which until then were known only by their name. A copy
/// named for one of those steps after its source is taken to be one. The pairs are fixed here, as
/// stored values and the names in use when this ran.
enum V1V25SafetyCopyKindSchema {
    static let suffixes: [(kind: String, suffix: String)] = [
        ("before_loading_state", " before loading state"),
        ("before_switching_builds", " before switching Builds"),
        ("before_import", " before import"),
        ("before_quick_play", " before Quick Play"),
        ("before_playing", " before playing"),
        ("before_restore", " before restore"),
    ]

    static func migrate(_ db: Database) throws {
        try db.execute(sql: "ALTER TABLE save_profiles ADD COLUMN safety_copy_kind TEXT")
        try markSafetyCopies(db)
    }

    static func markSafetyCopies(_ db: Database) throws {
        for (kind, suffix) in suffixes {
            try db.execute(
                sql: """
                    UPDATE save_profiles SET safety_copy_kind = ?
                    WHERE safety_copy_kind IS NULL AND copied_from_profile_id IS NOT NULL
                    AND length(display_name) > length(?) AND substr(display_name, -length(?)) = ?
                    """,
                arguments: [kind, suffix, suffix, suffix]
            )
        }
    }
}

/// The player's collections and the Games in them. Deleting a Game keeps its memberships, which go
/// only when the Game itself is purged, so restoring it puts it back in its collections.
enum V1V26CollectionsSchema {
    static let sql = """
    CREATE TABLE game_collections (
        id TEXT PRIMARY KEY NOT NULL,
        name TEXT NOT NULL,
        created_at TEXT NOT NULL,
        modified_at TEXT NOT NULL
    );
    CREATE TABLE game_collection_members (
        collection_id TEXT NOT NULL REFERENCES game_collections(id) ON DELETE CASCADE,
        game_id TEXT NOT NULL REFERENCES games(id) ON DELETE CASCADE,
        PRIMARY KEY (collection_id, game_id)
    );
    CREATE INDEX game_collection_members_game ON game_collection_members(game_id);
    """
}

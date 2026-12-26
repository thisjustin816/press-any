// swift-tools-version: 6.1
import PackageDescription

// The pinned SameBoy git submodule. Run `git submodule update --init` if this path is missing.
let sameBoyCorePath = "Dependencies/SameBoy/Core"
// The pinned mGBA git submodule.
let mGBASourcePath = "Dependencies/mGBA/src"
// The core and its bridge must agree on these, since they change the size of mGBA's structures.
let mGBASettings: [CSetting] = [
    .define("M_CORE_GBA"),
    .define("MINIMAL_CORE", to: "1"),
    .define("DISABLE_THREADING"),
    .define("ENABLE_VFS"),
    // The stdio backend; the other one calls fstat, which needs a declared reason on iOS. The
    // bridge only opens files in memory.
    .define("ENABLE_VFS_FILE"),
    // What the C library already has. mGBA declares its own copy of anything missing here, which
    // doesn't compile where Apple's headers define the name as a macro.
    .define("HAVE_STRDUP"),
    .define("HAVE_STRNDUP"),
    .define("HAVE_LOCALTIME_R"),
    .define("HAVE_LOCALE"),
    .define("HAVE_STRLCPY", .when(platforms: [.iOS, .macOS])),
    .define("HAVE_XLOCALE", .when(platforms: [.iOS, .macOS])),
    .define("HAVE_SNPRINTF_L", .when(platforms: [.iOS, .macOS])),
    .define("HAVE_STRTOF_L", .when(platforms: [.iOS, .macOS])),
    .define("_GNU_SOURCE", .when(platforms: [.linux])),
    // mGBA's clocks wrap past the largest signed integer, 128 seconds into a game. Its own build sets
    // this too; without it an optimizer may assume that never happens, and the link cable crashes.
    .unsafeFlags(["-fwrapv"]),
]

let package = Package(
    name: "EmulatorKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "EmulatorDomain", targets: ["EmulatorDomain"]),
        .library(name: "EmulatorApplication", targets: ["EmulatorApplication"]),
        .library(name: "AssetStorage", targets: ["AssetStorage"]),
        .library(name: "Importing", targets: ["Importing"]),
        .library(name: "Patching", targets: ["Patching"]),
        .library(name: "EmulationCore", targets: ["EmulationCore"]),
        .library(name: "EmulationSession", targets: ["EmulationSession"]),
        .library(name: "QuickPlay", targets: ["QuickPlay"]),
        .library(name: "GameplayInput", targets: ["GameplayInput"]),
        .library(name: "GameplayAudio", targets: ["GameplayAudio"]),
        .library(name: "SameBoyAdapter", targets: ["SameBoyAdapter"]),
        .library(name: "MGBAAdapter", targets: ["MGBAAdapter"]),
        .library(name: "ToolchainDetection", targets: ["ToolchainDetection"]),
        .library(name: "GameIdentity", targets: ["GameIdentity"]),
        .library(name: "PersistenceGRDB", targets: ["PersistenceGRDB"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "7.12.1"),
    ],
    targets: [
        .target(name: "EmulatorDomain"),
        .target(name: "EmulatorApplication", dependencies: ["EmulatorDomain", "EmulationCore"]),
        .target(name: "AssetStorage", dependencies: ["EmulatorDomain", "EmulatorApplication"]),
        // The system zlib, for reading zip archives and compressing gameplay recordings.
        .systemLibrary(name: "CZlib", path: "Sources/CZlib"),
        .target(name: "Importing", dependencies: ["EmulatorDomain", "EmulatorApplication", "ToolchainDetection", "GameIdentity", "CZlib"]),
        // Importing for its ROM header rules, so a patched image is classified the way an import is.
        .target(name: "Patching", dependencies: ["EmulatorDomain", "EmulatorApplication", "Importing", "ToolchainDetection"]),
        .target(name: "EmulationCore", dependencies: ["EmulatorDomain", "CZlib"]),
        .target(name: "EmulationSession", dependencies: ["EmulatorDomain", "EmulatorApplication", "EmulationCore"]),
        .target(name: "QuickPlay", dependencies: ["EmulatorDomain", "EmulatorApplication", "EmulationCore", "EmulationSession", "Importing", "GameIdentity"]),
        .target(name: "GameplayInput", dependencies: ["EmulationCore"]),
        .target(name: "GameplayAudio", dependencies: ["EmulationCore"]),
        // Test doubles shared by the test targets; not a product, so the app never links it.
        .target(name: "EmulatorKitTestSupport", dependencies: ["EmulatorDomain", "EmulatorApplication", "EmulationCore"]),
        .target(name: "ToolchainDetection", dependencies: ["EmulatorDomain"]),
        // No-Intro's known dumps, bundled as data; Scripts/generate-known-dumps.py writes the file.
        .target(name: "GameIdentity", dependencies: ["EmulatorDomain", "EmulatorApplication"], resources: [.process("Resources")]),
        // SameBoy's headers are not self-contained (apu.h uses GB_ENUM, which only save_state.h
        // defines), so a clang module over Core/ cannot build in Xcode. Only the C bridge includes
        // them, through the header search path below; Swift sees SameBoyBridge alone. SwiftPM needs
        // some public headers directory, so point it at graphics/, which holds no headers.
        .target(
            name: "SameBoyCoreSource",
            path: sameBoyCorePath,
            publicHeadersPath: "graphics",
            cSettings: [
                .define("GB_INTERNAL"),
                .define("GB_VERSION", to: "\"1.0.5\""),
                .define("GB_COPYRIGHT_YEAR", to: "\"2026\""),
                .define("_GNU_SOURCE", .when(platforms: [.linux])),
                .unsafeFlags(["-std=gnu11"]),
            ]
        ),
        .target(
            name: "SameBoyBridge",
            dependencies: ["SameBoyCoreSource"],
            publicHeadersPath: "include",
            cSettings: [.headerSearchPath("../../\(sameBoyCorePath)")]
        ),
        .target(
            name: "SameBoyAdapter",
            dependencies: ["EmulatorDomain", "EmulationCore", "SameBoyBridge"],
            resources: [.process("Resources")]
        ),
        // Only the Game Boy Advance core and what it links, never mGBA's frontends. As with SameBoy,
        // Swift sees the bridge alone, and the public headers directory holds no headers.
        .target(
            name: "MGBACoreSource",
            path: mGBASourcePath,
            sources: [
                "arm/arm.c", "arm/decoder.c", "arm/decoder-arm.c", "arm/decoder-thumb.c", "arm/isa-arm.c",
                "arm/isa-thumb.c",
                "core/bitmap-cache.c", "core/cache-set.c", "core/cheats.c", "core/config.c", "core/core.c",
                "core/interface.c", "core/log.c", "core/map-cache.c", "core/serialize.c", "core/sync.c",
                "core/tile-cache.c", "core/timing.c",
                "gb/audio.c",
                "gba/audio.c", "gba/bios.c", "gba/cheats.c", "gba/core.c", "gba/dma.c", "gba/gba.c",
                "gba/hle-bios.c", "gba/input.c", "gba/io.c", "gba/memory.c", "gba/overrides.c",
                "gba/savedata.c", "gba/serialize.c", "gba/sharkport.c", "gba/sio.c", "gba/timer.c",
                "gba/video.c", "gba/cart/ereader.c", "gba/cart/gpio.c", "gba/cart/matrix.c",
                "gba/cart/unlicensed.c", "gba/cart/vfame.c", "gba/cheats/codebreaker.c",
                "gba/cheats/gameshark.c", "gba/cheats/parv3.c", "gba/renderers/cache-set.c",
                "gba/renderers/common.c", "gba/renderers/gl.c", "gba/renderers/software-bg.c",
                "gba/renderers/software-mode0.c", "gba/renderers/software-obj.c",
                "gba/renderers/video-software.c", "gba/sio/gbp.c", "gba/sio/lockstep.c",
                "third-party/inih/ini.c",
                "util/audio-buffer.c", "util/audio-resampler.c", "util/circle-buffer.c",
                "util/configuration.c", "util/crc32.c", "util/formatting.c", "util/geometry.c", "util/hash.c",
                "util/image.c", "util/interpolator.c", "util/md5.c", "util/patch.c", "util/patch-fast.c",
                "util/patch-ips.c", "util/patch-ups.c", "util/sha1.c", "util/string.c", "util/table.c",
                "util/vector.c", "util/vfs.c", "util/gbk-table.c", "util/memory.c", "util/vfs/vfs-file.c",
                "util/vfs/vfs-mem.c",
            ],
            publicHeadersPath: "gba/test",
            cSettings: mGBASettings + [
                .headerSearchPath("../include"),
                .headerSearchPath("."),
                .unsafeFlags(["-std=gnu11"]),
            ]
        ),
        .target(
            name: "MGBABridge",
            dependencies: ["MGBACoreSource"],
            publicHeadersPath: "include",
            cSettings: mGBASettings + [.headerSearchPath("../../Dependencies/mGBA/include")]
        ),
        .target(name: "MGBAAdapter", dependencies: ["EmulatorDomain", "EmulationCore", "MGBABridge", "SameBoyAdapter"]),
        .target(
            name: "PersistenceGRDB",
            dependencies: [
                "EmulatorDomain",
                "EmulatorApplication",
                .product(name: "GRDB", package: "GRDB.swift"),
            ]
        ),
        .testTarget(name: "EmulatorDomainTests", dependencies: ["EmulatorDomain"]),
        .testTarget(name: "EmulatorApplicationTests", dependencies: ["EmulatorKitTestSupport", "EmulatorApplication", "EmulatorDomain", "AssetStorage", "Importing", "GameIdentity"]),
        .testTarget(name: "AssetStorageTests", dependencies: ["EmulatorKitTestSupport", "AssetStorage", "EmulatorApplication"]),
        .testTarget(name: "ImportingTests", dependencies: ["EmulatorKitTestSupport", "Importing", "AssetStorage", "GameIdentity"]),
        .testTarget(name: "PatchingTests", dependencies: ["EmulatorKitTestSupport", "Patching", "AssetStorage", "EmulatorApplication"]),
        .testTarget(name: "EmulationCoreTests", dependencies: ["EmulationCore", "EmulatorKitTestSupport", "EmulatorApplication"]),
        .testTarget(name: "EmulationSessionTests", dependencies: ["EmulationSession", "EmulationCore", "EmulatorKitTestSupport", "AssetStorage", "PersistenceGRDB"]),
        .testTarget(name: "QuickPlayTests", dependencies: ["QuickPlay", "EmulatorKitTestSupport", "AssetStorage", "Importing"]),
        .testTarget(name: "GameplayInputTests", dependencies: ["GameplayInput", "EmulationCore"]),
        .testTarget(name: "GameplayAudioTests", dependencies: ["GameplayAudio", "EmulationCore"]),
        .testTarget(name: "SameBoyAdapterTests", dependencies: ["SameBoyAdapter", "EmulatorKitTestSupport"]),
        .testTarget(name: "MGBAAdapterTests", dependencies: [
            "MGBAAdapter", "SameBoyAdapter", "EmulationSession", "Importing", "Patching", "PersistenceGRDB", "QuickPlay",
            "AssetStorage", "GameIdentity", "EmulatorKitTestSupport",
        ]),
        .testTarget(name: "GameIdentityTests", dependencies: ["GameIdentity", "EmulatorDomain", "EmulatorKitTestSupport", "AssetStorage"]),
        .testTarget(name: "ToolchainDetectionTests", dependencies: ["ToolchainDetection", "EmulatorDomain", "EmulatorKitTestSupport"]),
        .testTarget(
            name: "ArchitectureProofTests",
            dependencies: [
                "EmulatorDomain", "EmulatorApplication", "AssetStorage", "Importing",
                "Patching", "EmulationCore", "EmulatorKitTestSupport", "EmulationSession", "QuickPlay",
            ]
        ),
        .testTarget(
            name: "PersistenceGRDBTests",
            dependencies: [
                "PersistenceGRDB", "EmulatorApplication", "EmulatorDomain", "AssetStorage", "Importing", "EmulationSession",
                "QuickPlay", "EmulatorKitTestSupport",
                .product(name: "GRDB", package: "GRDB.swift"),
            ]
        ),
    ]
)

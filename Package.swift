// swift-tools-version: 6.4

import PackageDescription

/// Pure-Swift modules build in the Swift 6 language mode, with complete concurrency checking.
let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

/// Whether to build the `SceneKit` module. Every module a package builds shares one search path ahead of the SDK's, so
/// on a Mac even an empty `SceneKit` module would hide Apple's framework from `import SceneKit`, including in the tests
/// that render with it. There the `SceneKit` product is SceneSCN under its own name.
#if canImport(Darwin)
let buildsSceneKitModule = false
#else
let buildsSceneKitModule = true
#endif

/// Whether to build the `RealityKit` module, for the same reason: Apple ships RealityKit on a Mac, where the
/// `RealityKit` product is SceneReality under its own name.
let buildsRealityKitModule = buildsSceneKitModule

let package = Package(
    name: "swift-scene",
    platforms: [
        // swift-png's floor: Span, which its zlib uses, back-deploys no further.
        .macOS(.v15),
        .iOS(.v16),
        .tvOS(.v16),
        .watchOS(.v9),
        .visionOS(.v1),
    ],
    products: [
        .library(name: "SceneCore", targets: ["SceneCore"]),
        .library(name: "Physics3D", targets: ["Physics3D"]),
        .library(name: "SceneGraph", targets: ["SceneGraph"]),
        .library(name: "SceneReality", targets: ["SceneReality"]),
        .library(name: "SceneRealityPhysics", targets: ["SceneRealityPhysics"]),
        .library(name: "SceneRealityText", targets: ["SceneRealityText"]),
        .library(name: "SceneRealityUI", targets: ["SceneRealityUI"]),
        .library(name: "SceneRealityComputeGraph", targets: ["SceneRealityComputeGraph"]),
        .library(name: "SceneRealityUSD", targets: ["SceneRealityUSD"]),
        // Reads `.reality` files through Apple's RealityKit, on its platforms.
        .library(name: "SceneRealityAppleLoading", targets: ["SceneRealityAppleLoading"]),
        .library(name: "RealityKit", targets: buildsRealityKitModule ? ["RealityKit"] : ["SceneReality", "SceneRealityPhysics", "SceneRealityText", "SceneRealityUI", "SceneRealityComputeGraph", "SceneRealityUSD"]),
        .library(name: "SceneFormats", targets: ["SceneFormats"]),
        .library(name: "SceneUSD", targets: ["SceneUSD"]),
        .library(name: "USDKit", targets: ["USDKit"]),
        .library(name: "SceneUSDKit", targets: ["SceneUSDKit"]),
        .library(name: "SceneModel", targets: ["SceneModel"]),
        .library(name: "SceneModelGraph", targets: ["SceneModelGraph"]),
        .library(name: "SceneQuickDraw3D", targets: ["SceneQuickDraw3D"]),
        // QuickDraw 3D 1.6's C API, for programs written against Apple's headers. CMake builds the shipped library.
        .library(name: "QuickDraw3D", type: .dynamic, targets: ["SceneQuickDraw3DABI"]),
        .library(name: "SceneRAVE", targets: ["SceneRAVE"]),
        .library(name: "SceneRAVEGL", targets: ["SceneRAVEGL"]),
        .library(name: "ScenePhysics", targets: ["ScenePhysics"]),
        .library(name: "SceneGL", targets: ["SceneGL"]),
        // Draws with Metal, on Apple's platforms; empty elsewhere.
        .library(name: "SceneMetal", targets: ["SceneMetal"]),
        .library(name: "SceneArchive", targets: ["SceneArchive"]),
        .library(name: "SceneSDL", targets: ["SceneSDL"]),
        .library(name: "SceneSCN", targets: ["SceneSCN"]),
        .library(name: "SceneSCNPhysics", targets: ["SceneSCNPhysics"]),
        .library(name: "SceneKit", targets: [buildsSceneKitModule ? "SceneKit" : "SceneSCN"]),
        .executable(name: "scene-convert", targets: ["scene-convert"]),
        .executable(name: "scene-viewer", targets: ["scene-viewer"]),
    ],
    traits: [
        .trait(name: "SDL", description: "Draws SCNView, SCNRenderer and ARView offscreen with SDL's OpenGL contexts. Without it, SceneSCN and SceneReality need no SDL3, and take a render backend from their caller."),
        .trait(name: "QuartzCore", description: "Uses QuartzCore's animation classes in SceneSCN where there are any. Without it, SceneSCN has its own everywhere."),
        .default(enabledTraits: ["SDL", "QuartzCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/PureSwift/SDL.git", branch: "master"),
        // The Swift API is newer than the last tag.
        .package(url: "https://github.com/PureSwift/swift-png.git", branch: "master"),
        // Inflating OpenEXR's ZIP chunks; swift-png reads PNGs with it too.
        .package(url: "https://github.com/PureSwift/swift-zlib.git", from: "1.0.8"),
        // The 0.1.1 release preserves the macOS 15 deployment target.
        .package(url: "https://github.com/PureSwift/swift-jpeg.git", exact: "0.1.1"),
        // PureSwift's fork, which builds with swift-syntax 604, as swift-pef uses; it has
        // no tags of its own.
        .package(url: "https://github.com/PureSwift/swift-binary-parsing.git", branch: "main"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.8.0"),
        // Glyph outlines for generated text, and fonts found by name.
        .package(url: "https://github.com/PureSwift/swift-freetype.git", branch: "master"),
        .package(url: "https://github.com/PureSwift/FontConfig.git", branch: "master"),
        // Elementary functions without the C library, for Embedded builds.
        .package(url: "https://github.com/PureSwift/swift-math.git", branch: "master"),
    ],
    targets: [
        // Math, spatial primitives, ECS storage, mesh and material descriptors, and the renderer protocols.
        .target(
            name: "SceneCore",
            dependencies: [.product(name: "SwiftMath", package: "swift-math")],
            swiftSettings: swiftSettings
        ),
        // A software drawing engine for RAVE, QuickDraw 3D's accelerator interface.
        .target(
            name: "SceneRAVE",
            swiftSettings: swiftSettings
        ),
        // The same with OpenGL ES 2.0, in any current context or one of EGL's. It doesn't use SceneGL, so that a
        // program can have it beside libQuickDraw3D, which has SceneGL in it.
        .target(
            name: "SceneRAVEGL",
            dependencies: ["SceneRAVE"],
            swiftSettings: swiftSettings
        ),
        // The SceneKit-style retained scene graph.
        .target(
            name: "SceneGraph",
            dependencies: ["SceneCore"],
            swiftSettings: swiftSettings
        ),
        // RealityKit's API (Entity, Component, System, Scene, ModelEntity, MeshResource, materials, ARView) over
        // SceneCore's entity store, under its own module name so it builds on every platform, beside Apple's framework
        // too.
        .target(
            name: "SceneReality",
            // SceneGraph's primitives give generated meshes; SceneFormats and SceneUSD read files into entities;
            // SceneMetal draws ARView on Apple's platforms, and SceneSDL offscreen elsewhere.
            dependencies: [
                "SceneCore", "SceneGraph", "SceneFormats", "SceneUSD", .target(name: "SceneSDL", condition: .when(traits: ["SDL"])),
                .target(name: "SceneMetal", condition: .when(platforms: [.macOS, .macCatalyst, .iOS, .tvOS, .visionOS, .watchOS])),
            ],
            swiftSettings: swiftSettings
        ),
        // RealityKit's collision and physics over Physics3D, so SceneReality needs no physics.
        .target(
            name: "SceneRealityPhysics",
            dependencies: ["SceneReality", "SceneCore", "ScenePhysics", "Physics3D"],
            swiftSettings: swiftSettings
        ),
        // RealityKit's generated text, over FreeType and FontConfig, so SceneReality needs neither.
        .target(
            name: "SceneRealityText",
            dependencies: [
                "SceneReality",
                "SceneCore",
                .product(name: "FreeTypeSwift", package: "swift-freetype"),
                .product(name: "FontConfig", package: "FontConfig"),
            ],
            swiftSettings: swiftSettings
        ),
        // RealityKit's SwiftUI: RealityView and gestures on entities. Empty where there's no SwiftUI.
        .target(
            name: "SceneRealityUI",
            dependencies: ["SceneReality", "SceneRealityPhysics", "SceneCore"],
            swiftSettings: swiftSettings
        ),
        // RealityKit's compute graphs, over Apple's ComputeGraph framework. Empty where there's none.
        // USD stages in RealityKit scenes, as Apple's USDKit adds to RealityKit.
        .target(
            name: "SceneRealityUSD",
            dependencies: ["SceneReality", "SceneUSDKit", .target(name: "SceneRealityPhysics", condition: .when(platforms: [.linux, .macOS, .macCatalyst, .iOS, .tvOS, .visionOS]))],
            swiftSettings: swiftSettings
        ),
        // `.reality` files, read through Apple's RealityKit into SceneReality's entities. Empty where there's none.
        .target(
            name: "SceneRealityAppleLoading",
            dependencies: ["SceneReality", "SceneRealityPhysics", "SceneCore"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "SceneRealityComputeGraph",
            dependencies: ["SceneReality", "SceneCore"],
            swiftSettings: swiftSettings
        ),
        // Asset codecs, XML scenes, animation, skinning, and shared resource loading: 3DMF, OBJ, glTF, Collada, SCN.
        .target(
            name: "SceneFormats",
            dependencies: [
                "SceneCore",
                "SceneGraph",
                .product(name: "PNG", package: "swift-png"),
                .product(name: "Zlib", package: "swift-zlib"),
                .product(name: "JPEG", package: "swift-jpeg"),
                .product(name: "BinaryParsing", package: "swift-binary-parsing"),
            ],
            swiftSettings: swiftSettings
        ),
        // OpenUSD: .usda, .usdc and .usdz.
        .target(
            name: "SceneUSD",
            dependencies: [
                "SceneCore", "SceneGraph", "SceneFormats",
                .product(name: "BinaryParsing", package: "swift-binary-parsing"),
            ],
            swiftSettings: swiftSettings
        ),
        // Apple's USDKit API (USDLayer, USDStage, USDPrim) on SceneUSD, under its own module name so it builds on
        // every platform, beside Apple's framework too.
        .target(
            name: "SceneUSDKit",
            dependencies: ["SceneFormats", "SceneUSD"],
            swiftSettings: swiftSettings
        ),
        // USDKit on platforms without Apple's framework: SceneUSDKit, re-exported. Empty on Apple platforms, where
        // `import USDKit` is Apple's framework.
        .target(
            name: "USDKit",
            dependencies: [.target(name: "SceneUSDKit", condition: .when(platforms: [.linux, .windows, .android, .wasi, .openbsd]))],
            swiftSettings: swiftSettings
        ),
        // Model I/O, Swift-first: assets, meshes, materials, textures and animation with Model I/O's conventions. Perry's
        // Model I/O provider is built on it, so it and everything it links use FoundationEssentials at most.
        .target(
            name: "SceneModel",
            dependencies: ["SceneCore", "SceneFormats", "SceneUSD"],
            swiftSettings: swiftSettings
        ),
        // Conversions between SceneModel's assets and SceneGraph's scenes.
        .target(
            name: "SceneModelGraph",
            dependencies: ["SceneModel", "SceneGraph"],
            swiftSettings: swiftSettings
        ),
        // SceneKit's API (SCNScene, SCNNode, SCNGeometry, SCNMaterial, SCNLight, SCNCamera) on SceneGraph, under its own
        // module name so it builds on every platform, beside Apple's framework too.
        .target(
            name: "SceneSCN",
            // SceneSDL draws SCNView and SCNRenderer offscreen.
            dependencies: ["SceneCore", "SceneGraph", "SceneFormats", "SceneUSD", .target(name: "SceneSDL", condition: .when(traits: ["SDL"]))],
            swiftSettings: swiftSettings
        ),
        // SceneKit's physics (SCNPhysicsBody, SCNPhysicsShape, SCNPhysicsWorld, its joints) on ScenePhysics: a module
        // of its own, so SceneKit's API doesn't need Box3D. Empty where ScenePhysics is.
        .target(
            name: "SceneSCNPhysics",
            dependencies: ["SceneCore", "SceneGraph", "SceneSCN", "ScenePhysics"],
            swiftSettings: swiftSettings
        ),
        // QuickDraw 3D, Swift-first: its object model, geometry, attributes, styles, views and interactive renderer,
        // drawing through any render backend. A C ABI provider is built on it, so it uses FoundationEssentials at most.
        .target(
            name: "SceneQuickDraw3D",
            dependencies: ["SceneCore", "SceneGraph", "SceneFormats"],
            swiftSettings: swiftSettings
        ),
        // QuickDraw 3D 1.6's headers, from Quesa's with Quesa's own functions taken out and the classic Mac API added.
        // Tools/quickdraw3d-abi generates them and the export lists.
        .target(
            name: "CQuickDraw3D",
            exclude: ["QuickDraw3D.exp", "QuickDraw3D.vers"]
        ),
        // QuickDraw 3D's C functions over SceneQuickDraw3D, one `@c @implementation` each. SceneSDL's offscreen
        // OpenGL draws pixmap draw contexts.
        .target(
            name: "SceneQuickDraw3DABI",
            dependencies: ["CQuickDraw3D", "SceneQuickDraw3D", "SceneSDL", .product(name: "SDL3Swift", package: "SDL")],
            swiftSettings: swiftSettings
        ),
        // Rigid body physics over Physics3D, Box3D ported to Swift.
        .target(
            name: "ScenePhysics",
            dependencies: ["SceneCore", "SceneGraph", "Physics3D"],
            swiftSettings: swiftSettings
        ),
        // Box3D (github.com/erincatto/box3d), built with CMake and found by pkg-config.
        .systemLibrary(
            name: "CBox3D",
            pkgConfig: "box3d"
        ),
        // Pure Swift: Box3D ported to Swift, for 3D rigid-body physics without Box3D's C library, in Embedded Swift
        // too. Ported in phases; Sources/Physics3D/PHASES.md says which.
        .target(
            name: "Physics3D",
            dependencies: [.product(name: "SwiftMath", package: "swift-math")],
            exclude: ["PHASES.md"],
            swiftSettings: swiftSettings
        ),
        // Declarations of Box3D's internal functions, for checking Physics3D against them.
        .target(
            name: "CBox3DInternal",
            dependencies: ["CBox3D"]
        ),
        // The SDL3 host and OpenGL render backend, shared by the asset inspector.
        // The OpenGL renderer: draws SceneCore's frames in any current GL context, loading GL by name through the
        // context's own lookup.
        .target(
            name: "SceneGL",
            dependencies: ["SceneCore"],
            swiftSettings: swiftSettings
        ),
        // SceneGL's renderer drawing with Metal, its GLSL translated.
        .target(
            name: "SceneMetal",
            dependencies: ["SceneCore", "SceneGL"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "SceneArchive",
            dependencies: ["SceneCore", "SceneGraph", .product(name: "BinaryParsing", package: "swift-binary-parsing")],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "SceneSDL",
            dependencies: [
                "SceneCore",
                "SceneGL",
                .product(name: "SDL3Swift", package: "SDL"),
            ],
            swiftSettings: swiftSettings
        ),
        .executableTarget(
            name: "scene-convert",
            dependencies: ["SceneCore", "SceneGraph", "SceneFormats", "SceneUSD", "SceneArchive",
                           .product(name: "ArgumentParser", package: "swift-argument-parser")],
            path: "Tools/scene-convert",
            swiftSettings: swiftSettings
        ),
        .executableTarget(
            name: "scene-viewer",
            dependencies: [
                "SceneCore",
                "SceneGraph",
                "SceneFormats",
                "SceneUSD",
                "SceneSDL",
                .product(name: "SDL3Swift", package: "SDL"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            path: "Tools/scene-viewer",
            swiftSettings: swiftSettings
        ),
        // An underwater scene built with SceneReality, shared by its window tool and the tests that draw it.
        .target(
            name: "UnderwaterScene",
            dependencies: ["SceneCore", "SceneReality"],
            path: "Tools/reality-underwater/UnderwaterScene",
            // The fish, octopus, rock and coral, made with Meshy.
            resources: [.copy("Models")],
            swiftSettings: swiftSettings
        ),
        .executableTarget(
            name: "reality-underwater",
            dependencies: [
                "SceneCore",
                "SceneFormats",
                "SceneReality",
                "SceneSDL",
                "UnderwaterScene",
                .product(name: "SDL3Swift", package: "SDL"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            path: "Tools/reality-underwater/App",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SceneCoreTests",
            dependencies: ["SceneCore"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SceneRAVETests",
            dependencies: ["SceneRAVE"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SceneRAVEGLTests",
            dependencies: ["SceneRAVE", "SceneRAVEGL", "SceneSDL", .product(name: "SDL3Swift", package: "SDL")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SceneFormatsTests",
            dependencies: ["SceneCore", "SceneGraph", "SceneFormats"],
            resources: [.copy("Fixtures")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SceneUSDTests",
            dependencies: [
                "SceneUSD",
                "SceneFormats",
                // Renders imported USD through the OpenGL backend, for comparison with SceneKit's own USD import.
                "SceneSDL",
                .product(name: "SDL3Swift", package: "SDL"),
            ],
            resources: [.copy("Fixtures")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SceneModelTests",
            dependencies: ["SceneModel", "SceneModelGraph"],
            resources: [.copy("Fixtures")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SceneQuickDraw3DTests",
            dependencies: [
                "SceneQuickDraw3D",
                // Draws submitted models through the OpenGL backend.
                "SceneSDL",
                .product(name: "SDL3Swift", package: "SDL"),
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SceneQuickDraw3DABITests",
            dependencies: ["SceneQuickDraw3DABI", "CQuickDraw3D", "SceneQuickDraw3D", "SceneSDL",
                           .product(name: "SDL3Swift", package: "SDL")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SceneUSDKitTests",
            dependencies: ["SceneCore", "SceneFormats", "SceneUSDKit"],
            resources: [.copy("Fixtures")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "Physics3DTests",
            dependencies: ["Physics3D", "CBox3D", "CBox3DInternal"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "ScenePhysicsTests",
            dependencies: ["SceneCore", "SceneGraph", "ScenePhysics"],
            swiftSettings: swiftSettings
        ),
        // What Metal draws, against what OpenGL does.
        .testTarget(
            name: "SceneMetalTests",
            dependencies: ["SceneCore", "SceneGL", "SceneMetal", "SceneReality", "SceneSDL", .product(name: "SDL3Swift", package: "SDL")],
            // A shader library compiled against RealityKit's headers.
            resources: [.copy("Fixtures")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SceneSDLTests",
            dependencies: [
                "SceneCore",
                "SceneGraph",
                "SceneFormats",
                "SceneSDL",
                .product(name: "SDL3Swift", package: "SDL"),
            ],
            resources: [.copy("Fixtures")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SceneViewerTests",
            dependencies: [
                "scene-viewer", "SceneCore", "SceneGraph", "SceneFormats",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SceneSCNTests",
            dependencies: [
                "SceneSCN", "SceneCore", "SceneGraph",
                // Draws SceneKit scenes through the OpenGL backend, shader modifiers included.
                "SceneSDL",
                .product(name: "SDL3Swift", package: "SDL"),
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SceneSCNPhysicsTests",
            dependencies: ["SceneSCNPhysics", "SceneSCN", "SceneCore", "SceneGraph", "ScenePhysics"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SceneRealityTests",
            dependencies: [
                "SceneReality", "SceneRealityPhysics", "SceneRealityText", "SceneRealityUI", "SceneRealityComputeGraph", "SceneRealityUSD", "SceneRealityAppleLoading", "SceneUSDKit", "SceneCore", "SceneGraph", "SceneUSD",
                // Draws RealityKit scenes through the OpenGL backend.
                "SceneSDL",
                // The underwater demo's scene, drawn whole.
                "UnderwaterScene",
                .product(name: "SDL3Swift", package: "SDL"),
            ],
            resources: [.copy("Fixtures")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SceneGraphTests",
            dependencies: ["SceneCore", "SceneGraph"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SceneArchiveTests",
            dependencies: ["SceneCore", "SceneGraph", "SceneArchive", "SceneFormats"],
            swiftSettings: swiftSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)

if buildsSceneKitModule {
    // SceneKit on platforms without Apple's framework: SceneSCN, re-exported.
    package.targets.append(.target(
        name: "SceneKit",
        dependencies: [.target(name: "SceneSCN", condition: .when(platforms: [.linux, .windows, .android, .wasi, .openbsd]))],
        swiftSettings: swiftSettings
    ))
}

if buildsRealityKitModule {
    // RealityKit on platforms without Apple's framework: SceneReality, re-exported.
    package.targets.append(.target(
        name: "RealityKit",
        dependencies: [
            .target(name: "SceneReality", condition: .when(platforms: [.linux, .windows, .android, .wasi, .openbsd])),
            // Physics, where there's Box3D.
            .target(name: "SceneRealityPhysics", condition: .when(platforms: [.linux])),
            // Text, where there's FreeType and FontConfig.
            .target(name: "SceneRealityText", condition: .when(platforms: [.linux])),
            // USD stages, whose hit testing needs physics.
            .target(name: "SceneRealityUSD", condition: .when(platforms: [.linux])),
        ],
        swiftSettings: swiftSettings
    ))
}

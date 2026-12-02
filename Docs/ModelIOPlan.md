# Plan: a Swift-first Model I/O for swift-scene, under Perry's provider

Status: Phases 0 to 7 done (2026-12-02): every `MDL*` family in Perry runs on SceneModel.

Phase 0 delivered:
- **FoundationEssentials port.** SceneFormats, SceneUSD and USDKit import FoundationEssentials on Linux and Foundation
  on Darwin. The rest of the Foundation use is replaced:
  - `JSONSerialization` with `JSONWriter`;
  - percent-encoding, trimming and substring search with `PortableText`;
  - C math with `Elementary`'s new Double overloads.
- **CI check.** `Tools/check-foundation-free.sh` runs on Linux CI, over the engine's modules and its three
  dependencies.
- **Targets.** `SceneModel` and `SceneModelGraph` exist.
- **Oracle.** `Tools/modelio-oracle` is written, with 12 recorded cases (generators and an OBJ/MTL cube), checked
  by `OracleReferenceTests`.

Phase 1 delivered the data model, in `Sources/SceneModel`:
- **Vertex data:** `VertexFormat`, `VertexAttribute`, `VertexBufferLayout` and `VertexDescriptor`; the buffer,
  allocator and zone protocols, with `ModelDataBuffer` and `ModelDataAllocator`.
- **Meshes:** `ModelSubmesh` and `ModelSubmeshTopology`, and `ModelMesh` with attribute data and conversion.
- **Objects:** `ModelObject`, components, `ModelObjectContainer` and `ModelAsset` as a container.
- **Transforms and animation:** `ModelTransform`, and `AnimatedValue` and `AnimatedArray`.
- **Materials:** `ModelMaterial`, `ModelMaterialProperty`, the scattering functions, the texture sampler and filter,
  and the property graph.
- **Cameras and lights:** `ModelCamera`, `ModelStereoscopicCamera`, `ModelLight`, `PhysicallyPlausibleLight` and
  `AreaLight`.
- **Oracle:** a second script, `Tools/modelio-oracle/data-model.swift`, records eight families of data-model behavior,
  and four test suites compare against them. Mesh oracle schema 2 adds topology and real color values.

Phase 2 delivered mesh operations, checked against 88 new recorded cases:
- **Generators:** all eight, plus the seven `new…` class methods, matching Model I/O vertex for vertex and index for
  index, its slips included (cone normals, capsule axes, the bottom-only cylinder's center).
- **Operations:**
  - adding, removing, replacing and updating attributes;
  - relayout through the descriptor;
  - unique vertices;
  - normals with a crease threshold;
  - the three tangent bases;
  - flipped texture coordinates;
  - Catmull–Clark subdivision to any level, matching Model I/O's points and indices.
- **UV unwrapping:** a chart-and-pack implementation of its own, checked for validity, as planned.

Phase 3, first part, delivered OBJ, PLY and STL, each read once into a SceneFormats document:
- **Documents:** `OBJDocument` and `MTLDocument`, which `WavefrontOBJDecoder` and `MTLDecoder` now map; and the new
  `PLYDocument` and `STLDocument`, ASCII and binary.
- **Scene loading:** new `PLYDecoder` and `STLDecoder`, registered in `SceneAssetFile`, so the scene viewer and
  `scene-convert` read them.
- **Import:** `ModelAsset(url:vertexDescriptor:bufferAllocator:preserveTopology:resolver:)` and `canImport` and
  `canExport`, with Model I/O's lists. OBJ, PLY and STL map exactly as Model I/O loads them, across 17 recorded
  imports.
- **Resolvers:** relative, path and bundle.
- **Export:** OBJ with MTL, PLY and STL, written through the same documents; every recorded file matches Model I/O's.

Phase 3, second part, delivered USD:
- **SceneUSD time samples:** USDA `.timeSamples` and Crate `TimeSamples` are read, composed and kept on each
  property. The `Scene` mapper still takes static values.
- **Shared schema readers:** `USDMeshTopology`, `USDPrimvar` and `USDTransformOperation` now serve both the `Scene`
  mapper and the new `ModelAsset` mapper.
- **Import:** USDA, USDC and USDZ load as Model I/O loads them, matching 8 recorded imports and the recorded
  timing, transforms over time and cameras. That includes:
  - `ModelTransformStack`, Model I/O's transform stack;
  - vertex numbering, ear clipping and `preserveTopology`;
  - Preview Surface materials.
- **Writers:** `USDLayerWriter` writes any layer as USDA text or as Crate 0.8.0. Every SceneUSD fixture reads back
  the same from both, and `usdcat` reads the Crate files.
- **Export:** `usda`, `usdc` and `usd`, laid out as Model I/O lays them out. Six recorded exports match after
  reading back. Model I/O numbers mesh vertices in a hash table's order, so meshes are compared face by face.
- **`ModelUtility.convertToUSDZ`:** saves the layer as Crate `<stem>.usdc` in a package that matches Model I/O's and
  passes `usdchecker`.

Phase 3 gaps:
- Light prims load as plain objects, as in Model I/O. `ModelLight`s are exported as Scopes.
- UsdSkel arrived in Phase 5. Layer offsets, value clips, inherits, specializes and instancing arrived with the USD
  wrap-up, in SceneUSD's composer.
- Textures inside a USDZ package are named `<package>[<member>]`, as Model I/O names them, and `loadTextures`
  reads them from the package.
- A hardening pass (2026-11-30) checked SceneUSD's scene import against the USD Working Group's sample assets
  and OpenUSD: list-edited targets, purposes, collection and preview bindings, subsets, implicit surfaces, point
  instancers and blend shapes. `ModelAsset` import shares the composer and schema readers, so it reads those files'
  layers too; what Model I/O itself makes of purposes, subsets and instancers isn't recorded yet.

Phase 4 delivered textures, against 643 records of Model I/O's:
- **`ModelTexture`:** a class, with Model I/O's channel encodings, storage from the top left, both origins, cube
  maps, `imageFromTexture` as an `ImageBuffer`, `write(to:)` as PNG, and mip levels made on request exactly as
  Model I/O makes them.
- **`ModelURLTexture`:** PNG and JPEG through SceneFormats, loaded when first read, bottom row first and
  premultiplied as in Model I/O.
- **Made textures:**
  - checkerboards and color gradients, exact;
  - color temperatures, within 5 steps from 1250 K;
  - noise, deterministic, of the same kinds;
  - normal maps, exact below smoothness 0.2;
  - sky cubes, with Model I/O's layout and properties.
- **Materials:** MTL maps and USD UsdUVTexture inputs become paths with samplers, as Model I/O names them, and
  `ModelAsset.loadTextures()` turns them into textures. Each matches Model I/O's before and after loading.

Phase 4 gaps:
- Noise values aren't Model I/O's, which doesn't describe its algorithm. The kinds, sizes, repeatability and the
  effect of smoothness match.
- Normal maps at smoothness 0.2 and above don't follow Model I/O's steps. Heights from color are within 19 steps.
- The sky is Preetham's analytic model, not Hosek–Wilkie, whose published coefficient tables aren't added yet.
  The layout, properties and shape of the light match; the values don't.
- Black-body colors differ by up to 14 steps at 1000 K.
- Radiance HDR and OpenEXR aren't read, as planned, until something needs them.

Phase 5 delivered skeletons, joint animation and transform stacks, against 369 records of Model I/O's:
- **Transform stacks:** `ModelTransformStack` builds op by op as Model I/O does (`addTranslateOp`, the rotations
  with `TransformRotationOrder`, scale, orient and matrix, each optionally inverse). Rotations are in degrees, as
  in Model I/O and USD. Every rotation order, inverse op, op name and `setLocalTransform` matches.
- **Data:** `Matrix4x4Array` in double precision, `ModelSkeleton`, `ModelPackedJointAnimation` (with
  `ModelJointAnimation`) and `ModelAnimationBindComponent`, with Model I/O's defaults. The asset has
  `animations`.
- **SceneUSD:** `USDSkeleton`, `USDSkelAnimation` and `USDSkinBinding` read UsdSkel as values. `USDPrimvar` reads
  primvars grouped by `elementSize`.
- **USD import:** skeletons, their animations and bindings, and joint indices and weights load as Model I/O loads
  them, and export as it exports them.

Phase 5 gaps:
- Joint animations no skeleton plays follow the recorded case but aren't recorded themselves. A skeleton without
  `skel:animationSource` has no bind component, as recorded.
- `setLocalTransform(_:at:)` keys a stack's matrix op; Model I/O raises an exception.
- Bind components keep the geometry bind transform in single precision.

Phase 6 delivered baking, voxels and probes, against 18 recorded bakes and 498 records of Model I/O's:
- **Ray tracing:** `TriangleBVH` in SceneCore, a median-split hierarchy over triangles, with closest-hit and any-hit
  queries that don't allocate.
- **Baking:**
  - ambient occlusion to vertex colors and to textures, by ray count, attenuation or quality;
  - light maps to vertex colors and to textures, exact. Each vertex adds up the physically plausible lights'
    irradiance where it isn't shadowed, times the cosine, plus ambient color and 0.7 of each plain light.
  - `PhysicallyPlausibleLight.irradiance(at:)` follows Model I/O's attenuation and spot cone.
- **`VoxelArray`:**
  - voxelizing meshes onto Model I/O's grid, its origin, voxel size and index mapping included;
  - shells inside and out, by count or width, and signed shell fields;
  - arrays from index data, set operations and added voxels;
  - the voxel mesh, the coarse mesh and the signed field's surface.
- **`LightProbe`:**
  - spherical harmonics from an irradiance cube map to level 3, matching Model I/O's coefficients, its texel
    directions and weights included;
  - probes made from a reflective cube map;
  - uniform-grid placement through `LightProbeIrradianceDataSource`.
- **`PhotometricLight`:** `IESProfile` parses LM-63 profiles, skipping any tilt data. A light from one has Model I/O's
  lumens, cone angles, irradiance and cube map; its texture matches for profiles the same all around.

Phase 6 gaps:
- Ambient occlusion matches within a few hundredths, since its rays are random.
- Voxel shells beyond the first outer one: Model I/O rounds them at edges and corners, and they contain its
  voxels but aren't the same set. The plain mesh isn't smoothed as Model I/O smooths it, the signed field's surface
  comes from marching tetrahedra and is checked for shape, and the coarse mesh shares no vertices.
- A probe's irradiance cube is a resample of the reflective one; Model I/O renders it on the GPU, so only its
  layout and constant term are compared. The `irradianceDistribution` heuristic places probes on the uniform grid.
- A photometric light's texture for a profile that varies around the axis has Model I/O's size, but not its
  mapping of angles to texels. One-row textures and cube maps are within one step, where Model I/O's rounding tips
  a value over.
- Picking doesn't use `TriangleBVH` yet.

Phase 2 gaps:
- Normals at zero-area triangles, and normals and tangents next to a sphere's nearly degenerate bottom pole, aren't
  reproduced, since float noise decides them.
- Replace and update with a hand-built attribute data object, which changes nothing in Model I/O, copy the values
  here.

Phase 1 known gaps, documented where they apply:
- Model I/O's luminance of float3 and float4 properties follows a formula not yet identified.
- Color temperatures match within 0.015 from 2,000 K up.
- `frameBoundingBox` doesn't copy Model I/O, whose result isn't finite.
- Graphs of property nodes can't be compared, because Model I/O can't make one.
- Unnamed objects stay unnamed; Perry gives them Model I/O's `Obj` names.
- Double-precision quaternions and matrices aren't animatable yet.

## Goal

A pure-Swift implementation of [Model I/O](https://developer.apple.com/documentation/modelio) in swift-scene, with a
Swift-first API (value types, typed `throws`, generics, `SIMD`), that:

1. Swift programs on Linux and macOS can use directly, with or without SceneGraph.
2. Perry's `PerryModelIO` provider can sit on, so that its Objective-C `MDL*` peers become thin adapters over
   swift-scene and Darwin apps run on Perry get Apple's behavior, not an approximation of it.

It is not a binary-compatible `ModelIO` module. The Objective-C ABI, selectors, simd calling conventions and the Swift
overlay stay in Perry (`Sources/PerryModelIO`, `Sources/CPerryModelIO`, `Darwin/ModelIO`).

## Decisions

| Question | Decision |
| --- | --- |
| Foundation | Engine and the codecs it links may use **FoundationEssentials** only, never full Foundation |
| Naming | **`Model` prefix** for graph and clashing types (`ModelAsset`, `ModelObject`, `ModelMesh`, `ModelSubmesh`, `ModelTexture`, `ModelTransform`, `ModelTextureSampler`, and `ModelMaterial`, `ModelMaterialProperty`, `ModelTextureFilter`, which SceneCore and SceneGraph already name); plain names where nothing clashes (`VertexDescriptor`, `VertexFormat`, `MaterialSemantic`, `AnimatedValue`) |
| Scope | Core (data model, mesh operations, USD/OBJ/PLY/STL I/O) **plus** textures, skeletons and animation, baking, voxels and light probes |
| Alembic (`.abc`) | **Out of scope**; import and export throw an explicit `unsupported` error |
| Format parsing | **One parser per format, one mapper per output.** Each file format is read once into a document that keeps what the file says (indices, polygons, groups, file UVs). SceneGraph and SceneModel each map that document to their own model; neither reads files the other already reads |
| Perry rollout | **Family by family**: each group of `MDL*` peers moves onto the engine once it passes the reference tests through the peers, and Perry's own code for it is removed then |

## Where things stand

### Perry today (`Perry/Sources/PerryModelIO`, about 4,100 lines)

The provider defines 36 `MDL*` classes as Swift peers whose stored properties are their state. Each item below is
measured from the source:

| Area | State in Perry |
| --- | --- |
| Vertex descriptors, attributes, layouts, buffers, allocators, zones, maps | Implemented, including external allocators (MetalKit's `MTKMeshBufferAllocator`, reached by messages from `PerryUIKit/MetalKitModel.swift`) |
| `MDLMesh`, `MDLSubmesh`, `MDLSubmeshTopology` | Implemented: attribute data, format conversion, `makeVerticesUnique`, normals with crease threshold, tangent bases, UV flip |
| Generators | Box, sphere, hemisphere, cylinder, capsule, cone, plane, icosahedron |
| `initMeshBySubdividingMesh` | **Copies the mesh; no subdivision** |
| `addUnwrappedTextureCoordinates` | **Box-projection approximation** |
| AO and light-map baking (6 methods) | **Return `false`** |
| Materials, scattering functions, texture sampler and filter | Implemented as data |
| Transform, animated values, `MDLMatrix4x4Array` | Implemented |
| Camera, light, area and physically plausible lights | Implemented as data |
| `MDLAsset` import/export | **Wavefront OBJ only**; every other format fails |
| Textures (`MDLTexture` and its 6 subclasses) | **Missing** |
| `MDLSkeleton`, `MDLPackedJointAnimation`, `MDLAnimationBindComponent`, transform stack and its 9 ops | **Missing** |
| `MDLVoxelArray`, `MDLLightProbe`, `MDLPhotometricLight`, `MDLStereoscopicCamera` | **Missing** |
| Asset resolvers (`MDLRelative/Path/BundleAssetResolver`), material graphs, `MDLUtility` | **Missing** |

### swift-scene today

- **Reusable:** USD (USDA, Crate USDC, USDZ, composition of sublayers, references, payloads and variants), PNG and JPEG
  decoding, `Triangulation`, `BoundingBox`, `Quaternion` and `Matrix4x4`, and the OBJ/MTL decoder.
- **Validated:** USD import of the Cyber Warrior asset matches OpenUSD values exactly.
- **Not a Model I/O data model yet:** importers produce a SceneGraph `Scene` with de-indexed, triangulated,
  top-origin-UV `MeshBuffer`s. Model I/O keeps indexed vertices, optional polygon topology and file UV conventions,
  so the Model I/O layer can't go through `Scene` without losing what it must report.
- **Where the two would duplicate each other:** USD already has a shared document, the composed `USDStage`, that
  SceneUSD maps to `Scene`. OBJ does not: `WavefrontOBJDecoder` reads and maps to `Scene` in one pass, keeping its
  corners and groups internal (`OBJCorner`, `OBJGroup`). Writing a second OBJ reader, or a second USD reader, for
  Model I/O would duplicate parsing that already exists and is validated.

### Foundation footprint

SceneCore and SceneGraph import no Foundation. The modules the engine needs use very little of it:

| File | Foundation API used | FoundationEssentials route |
| --- | --- | --- |
| `SceneFormats/GLTFStorage.swift` | `Data`, `JSONDecoder` | Both in FoundationEssentials |
| `SceneFormats/SceneAssetFile.swift` | `URL`, `Data`, percent-encoding | `URL`/`Data` in Essentials; percent-encoding to verify, else a small hand-written encoder |
| `SceneFormats/SceneAssetConverter.swift` | `URL`, `Data`, `FileManager` | All in Essentials |
| `SceneFormats/SCNArchiveDecoder.swift` | `URL`, percent-encoding and decoding | As above |
| `SceneFormats/GLBEncoder.swift` | `JSONSerialization` | Not in Essentials: switch to `JSONEncoder` or a small JSON writer |
| `SceneUSD/USDMaterialReader+Textures.swift` | `CharacterSet` percent-encoding | Verify in Essentials, else hand-written |
| `USDKit/USDStage.swift`, `USDLayer.swift` | `URL`, `Data` | In Essentials |
| 6 more files (Collada, glTF codecs, XML, plist, `USDDistantLight`) | No named API: imported for C math (`pow`, `sin`, …) or by habit | Import the platform C library (`Glibc`/`Musl`/`Darwin`) or nothing |

So no module split is needed. Each file switches to a conditional import:

```swift
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
```

Darwin takes the `Foundation` branch, where FoundationEssentials isn't imported on its own.

## Architecture

```
            Perry (Linux)                              swift-scene
  ┌───────────────────────────────┐
  │ Darwin app ── objc_msgSend ──▶ │
  │ PerryModelIO  (MDL* peers,    │      ┌──────────────────────────────┐
  │  selectors, simd ABI shims,   │ ───▶ │ SceneModel  (Swift-first)  │
  │  allocator/resolver adapters) │      │  data model · mesh ops ·     │
  └───────────────────────────────┘      │  textures · animation ·      │
                                         │  baking · voxels · I/O       │
  SceneGraph users ── adapters ────────▶ └──────┬───────────┬───────────┘
                                                │           │
                                          SceneUSD    SceneFormats
                                       (USDStage,     (OBJDocument, PLY and
                                        Crate,         STL documents, PNG,
                                        composition)   JPEG, errors)
                                                └── SceneCore ──┘

  Per format:   file ──▶ parser ──▶ document ──┬──▶ Scene mapper      (SceneUSD / SceneFormats)
                                               └──▶ ModelAsset mapper (SceneModel)
                        all on FoundationEssentials or no Foundation
```

| Target | Contents |
| --- | --- |
| `SceneModel` | The Model I/O engine (below). Depends on SceneCore, SceneUSD (for `USDStage` and the Crate reader) and SceneFormats (the OBJ, PLY and STL documents, images, text helpers). Its importers are mappers from those documents; it contains no file parser of its own except for formats only Model I/O needs |
| `SceneModelGraph` | Adapters between `ModelAsset` and SceneGraph's `Scene`, the counterpart of `SCNScene(mdlAsset:)` and `SCNGeometry(mdlMesh:)`. The `Scene`-to-`ModelAsset` direction also lets Model I/O users open the formats only SceneFormats reads (glTF, COLLADA, SceneKit archives, 3MF), with `Scene`'s de-indexed geometry |

The modules stay separate because their outputs can't be merged: `Scene` is shaped for rendering (triangulated,
de-indexed, top-origin UVs), and `ModelAsset` must keep what Model I/O reports and lets apps edit (indices, polygons,
submeshes per group, any vertex layout). Sharing happens one level down, at the parsed document.

**CI enforces the Foundation rule on Linux.** A step builds `SceneModel` and checks:
- no linked binary or module names `Foundation` (as opposed to `FoundationEssentials`), using `readelf -d` on a test
  executable;
- no `import Foundation` outside a `#else` branch, using a grep.

If package size becomes a concern for Perry, the USD stage and Crate reader can later move into their own
SceneGraph-free target. That's an optimization, not a requirement.

### API shape

Model I/O is a reference-type object graph over value-like data. The Swift-first version keeps identity where Model
I/O's semantics depend on it, and uses values everywhere else.

| Kind | Swift-first type | Why |
| --- | --- | --- |
| Formats and layout | `VertexFormat` (enum), `VertexAttribute`, `VertexBufferLayout`, `VertexDescriptor` (structs) | Pure data; `setPackedOffsets`/`setPackedStrides` become methods |
| Buffers | `protocol ModelMeshBuffer: AnyObject` (`length`, `type`, `withUnsafeBytes`, `withUnsafeMutableBytes`), `protocol ModelMeshBufferAllocator`, default `ModelDataBuffer` | Perry and MetalKit hand out storage the engine must write into and never copy |
| Object graph | `final class ModelAsset`; `class ModelObject` with `ModelMesh`, `ModelCamera`, `ModelLight`, `ModelSkeleton` subclasses; components by protocol | Parent links, shared children and `objectAtPath:` need identity |
| Mesh data | `ModelSubmesh` and `ModelSubmeshTopology` (classes) holding a `ModelMeshBuffer` | Meshes share submeshes, and apps change a submesh's material in place |
| Materials | `ModelMaterial`, `ModelMaterialProperty` and the `ScatteringFunction` hierarchy (classes); `MaterialSemantic` and `ModelTextureFilter` (values) | The oracle shows a material lists its scattering function's own property objects, and graph connections join property objects |
| Textures | `ModelTexture` class; URL, checkerboard, color swatch, noise, normal map and sky cube types; `ModelTextureSampler`, `ModelTextureFilter` | Lazy texel generation behind one class, as Model I/O subclasses `MDLTexture` |
| Animation | `AnimatedValue<Value>` generic over scalar, vector, quaternion, matrix and their arrays; `ModelTransform`, `ModelTransformStack` of `ModelTransformOp`s; `Matrix4x4Array`, `ModelPackedJointAnimation` | One generic replaces 10 Objective-C classes; Perry's peers specialize it |
| Errors | `ModelIOError` with typed throws | No `NSError` in the engine |

**Conventions follow Model I/O, not SceneCore.** Texture coordinates stay as the file stores them, indices stay
indexed, and polygons survive with `preserveTopology`. The flip to SceneCore's top-origin UVs happens only in
`SceneModelGraph`. Attribute names are Model I/O's string constants (`"position"`, `"normal"`,
`"textureCoordinate"`, `"tangent"`, `"bitangent"`, `"color"`, `"jointIndices"`, `"jointWeights"`, and so on).

## Conformance: an independent Model I/O oracle

The same method that validated Cyber Warrior against OpenUSD: real Model I/O produces committed reference data, and
tests on every platform compare against it. No Apple code or binaries ship.

- `Tools/modelio-oracle` is a macOS-only Swift script that runs Apple's Model I/O over a fixture corpus and every
  operation under test. It writes JSON per case:
  - vertex descriptor, vertex and index counts;
  - buffer hashes plus sampled values;
  - submesh topology, bounds, material properties;
  - transforms at sample times, generator outputs at several segment counts.
- Fixtures:
  - generated primitives;
  - small authored OBJ/MTL, PLY (ASCII and binary), STL (ASCII and binary) and USDA/USDC/USDZ files;
  - the existing Cyber Warrior and Arcade Cruiser assets.
- Tolerances are exact for topology, counts and passthrough data. Derived data (normals, tangents, generated UVs,
  AO, subdivision) is bounded and measured, with each tolerance documented next to its measured value.
- Each feature lands with an omission check: a deliberately broken variant must fail the comparison.
- Perry reuses the corpus. A Perry test target loads the same fixtures through the `MDL*` peers and diffs them
  against the same JSON. That suite is the gate for each family's migration (Phase 7).

## Phases

Each phase ends with:
- the oracle comparisons for its scope passing on macOS and Linux CI;
- the Foundation check passing;
- the README documenting what is and isn't supported.

### Phase 0: Foundation and oracle (small)
- Move every `import Foundation` in SceneFormats, SceneUSD and USDKit to the conditional FoundationEssentials import.
- Replace `JSONSerialization` in `GLBEncoder`, and percent-encoding if Essentials lacks it.
- Import the C library directly where Foundation only supplied math.
- Add the Linux CI Foundation check.
- Write `Tools/modelio-oracle` and the first reference JSON (generators and an OBJ cube).
- Create empty `SceneModel` and `SceneModelGraph` targets with test targets.

### Phase 1: Data model (medium)
- Vertex formats, including packed formats and normalized integer and half types, plus descriptors, attributes, layouts,
  packing, and format conversion (`vertexAttributeData(forAttributeNamed:as:)`).
- Mesh buffers, the allocator protocol, zones and the default data allocator.
- `ModelObject` graph, components, `ModelObjectContainer`, paths, `childObjects(of:)`, bounding boxes at time.
- `ModelMesh`, `ModelSubmesh`, topology (face counts, holes, creases), `ModelTransform`, `AnimatedValue<Value>`.
- Material, material property, scattering functions, property graph (connections and nodes as data), camera,
  stereoscopic camera, the light family as data.
- Done when every Phase 1 type round-trips the oracle's descriptors and Perry's existing unit expectations. Done:
  Perry has no Model I/O unit tests, so the oracle families are the standard.

### Phase 2: Mesh operations (medium to large)
- Port Perry's generators, then validate them against the oracle: box, sphere, hemisphere, cylinder, capsule, cone,
  plane, icosahedron, with segments, inward normals and geometry types.
- Normals with crease threshold, tangent bases (both variants plus the orthogonal one), `makeVerticesUnique`, UV flip,
  attribute add, replace and remove.
- Catmull-Clark subdivision (`init(subdividing:submeshIndex:levels:)`), which Perry only copies today.
- UV unwrapping (`addUnwrappedTextureCoordinates`), which Perry box-projects today: a chart-and-pack implementation in
  the manner of xatlas, written fresh. Expected to match the oracle only on validity measures (no overlaps, no
  out-of-range coordinates, bounded stretch), not texel-for-texel.

### Phase 3: Asset import and export (large)
- `ModelAsset.canImport(extension:)` and `canExport(extension:)` follow Model I/O's lists, except `abc`, which reports
  unsupported.
- Import from each format's shared document, not through `Scene` and not with a second parser:
  - **OBJ/MTL:** split `WavefrontOBJDecoder` in SceneFormats into a parser that produces an `OBJDocument` (positions,
    texture coordinates, normals, faces as corner index triples, groups, `usemtl` ranges, MTL materials) and the
    existing mapper to `Scene`, now written over the document. The `Scene` output must not change: the existing OBJ
    tests and asset comparisons are the check. SceneModel adds a `ModelAsset` mapper over the same document and fixes
    it against the oracle (corner de-duplication, groups to submeshes, MTL to material properties). Perry's OBJ loader
    is deleted, not moved.
  - **PLY:** new, ASCII and binary, in SceneFormats: a `PLYDocument` (elements and typed properties, so vertex colors
    and custom properties survive) with mappers to `Scene` and to `ModelAsset`.
  - **STL:** new, ASCII and binary, in SceneFormats, in the same shape.
  - **USD (USDA, USDC, USDZ):** a `ModelAsset` mapper over SceneUSD's composed `USDStage`, alongside the existing
    `Scene` mapper, covering Xform stacks, meshes with topology, primvars, materials, cameras and lights. Schema reading
    that both mappers need (material networks, primvar interpolation, light and camera attributes) moves into shared
    SceneUSD readers that return values, so the two mappers differ only in what they build.
  - **glTF, COLLADA, SceneKit archives, 3MF:** not Model I/O formats, so `canImport` reports them unsupported, matching
    Apple. `SceneModelGraph` can still convert their `Scene`s.
- New format work lands once: PLY and STL reach the scene viewer and `scene-convert` through their `Scene` mappers in
  the same change.
- Asset resolvers: relative, path and bundle (bundle as a directory-or-package resolver), and the `vertexDescriptor`
  and `bufferAllocator` load options.
- Export to OBJ/MTL, USDA, USDC (needs a Crate writer, new), USDZ, PLY and STL. `MDLUtility.convertToUSDZ`. Exporters
  write the same documents the parsers produce (an `OBJDocument` serializer, a USD layer writer in SceneUSD), so
  `scene-convert` can use them for `Scene` export too.

### Phase 4: Textures (medium)
- The `ModelTexture` class: dimensions, channel encoding, mip levels, cube maps, `texelDataWithTopLeftOrigin`,
  `texelDataWithBottomLeftOrigin`, `imageFromTexture` equivalents as `ImageBuffer`.
- URL textures loaded lazily through the resolver, from PNG and JPEG via SceneFormats. Radiance HDR and OpenEXR
  decoders are added only if a fixture or a Perry app needs them for sky boxes or probes.
- Procedural textures:
  - checkerboard and color swatch (color temperature and gradients);
  - noise (vector, scalar, cellular, smooth);
  - normal map from height;
  - sky cube, using an implementation of the Hosek–Wilkie sky model written from the paper.
- Material properties gain texture values, and the USD and MTL importers attach them.

### Phase 5: Skeletons and animation (medium to large)
- `ModelTransformStack` and USD time samples arrived in Phase 3, with the translate, rotate, scale, orient and matrix
  ops USD authors. Still to come: the remaining ops, keyed animation sampling, `PackedJointAnimation`, `ModelSkeleton`,
  `AnimationBindComponent`, joint attribute handling.
- USD import of `UsdSkel` and time samples. This depends on adding time samples and skeleton reading to SceneUSD,
  which is also the outstanding SceneUSD roadmap item, so it is planned jointly. The reading is written once, in
  SceneUSD, and both the `Scene` and `ModelAsset` mappers consume it.

### Phase 6: Baking, voxels and probes (large, done)
- A CPU BVH ray tracer in SceneCore, shared with picking.
- Ambient occlusion to vertex colors and to textures, light maps to vertex colors and to textures (the 6 methods
  Perry returns `false` for).
- `VoxelArray`: voxelize meshes, set operations, shell and interior, signed distance, mesh extraction (marching cubes).
- `LightProbe` irradiance via spherical harmonics, with a data-source protocol.
- `PhotometricLight` with IES profile parsing.

### Phase 7: Perry integration, family by family (in the Perry repository)

Add swift-scene to Perry's `Package.swift` and make `PerryModelIO` depend on `SceneModel`. The provider keeps:
- selectors, the simd ABI shims and Objective-C collections;
- `NSError` bridging;
- adapters from `MDLMeshBufferAllocator` and `MDLAssetResolver` (any app or MetalKit object reached by messages) to the
  engine's protocols.

Then each family moves on its own, gated by the shared oracle suite passing through the peers. A family's Perry
implementation is deleted in the same change that moves it:

| Order | Family | Engine phase it needs |
| --- | --- | --- |
| 1 | Vertex descriptors, attributes, layouts, buffers, allocators, zones, maps | 1 |
| 2 | Animated values, `MDLMatrix4x4Array`, `MDLTransform` | 1 |
| 3 | Materials, scattering functions, texture sampler and filter | 1 |
| 4 | Objects, containers, cameras, lights | 1 |
| 5 | `MDLMesh`, `MDLSubmesh`, topology, generators and mesh operations | 2 |
| 6 | `MDLAsset` and resolvers: USD, PLY and STL become available to apps | 3 |
| 7 | New peers: textures | 4 |
| 8 | New peers: skeleton, joint animation, transform stack and ops | 5 |
| 9 | New peers: voxels, light probes, photometric light; baking methods stop returning `false` | 6 |

Progress (2026-12-02), each change gated by Perry's Sculptor fixture matching Apple's output on Linux:
- Families 1 to 6 moved in Perry #523, which deleted Perry's own implementations.
- The transform stack and its eight ops (family 8) moved in Perry #529.
- Textures (family 7) and the three asset resolvers (the rest of family 6) moved in Perry #530.
  - Apple's resolvers check no file, unlike the engine's. Perry's peers answer as Apple's do, and the engine reaches
    them through their messages.
  - The engine's `write(to:)` now divides colors by alpha, as Model I/O does.
- The skeleton, packed joint animation and the animation bind component (the rest of family 8) moved in Perry #531.
- Voxels, light probes and photometric lights (family 9) moved in Perry #532. Baking had moved with family 5 in #523.
  - `-[MDLLight irradianceAtPoint:]` now returns a CGColor, as Apple declares it, and plausible lights gained `color`.
  - The engine now keeps a voxel's shell when it's set again, and gives an array that has never had voxels the
    extent and box Model I/O does (swift-scene #45).
- Gaps found:
  - double-precision values are kept as floats;
  - there is no stereoscopic camera;
  - `apply` drops an app's own submesh objects;
  - the engine has no irradiance cube or cube from images;
  - Perry's CoreGraphics makes no float images, so a float texture has no CGImage;
  - converting a voxel array without shells to a signed shell field doesn't add the shell inside and out that Model
    I/O does;
  - the default 6500 K light color is within a hundredth of Model I/O's, not exact;
  - voxel indices come in z, y, x order, not Model I/O's own.

Optional, later: `SceneModelGraph` lets PerrySceneKit implement `SCNScene(mdlAsset:)` and `SCNGeometry(mdlMesh:)`.

Phases 1–3 are the core: they turn Perry's OBJ-only `MDLAsset` into USD/OBJ/PLY/STL with Apple's semantics. Phases
4–6 can proceed in parallel once Phase 1 lands. Perry's migration begins after Phase 1 and follows the table.

## Risks

- **Undocumented Model I/O behavior.** OBJ de-duplication, default vertex descriptors, USD UV conventions, generator
  vertex order and tangent algorithms are known only by observation. The oracle exists for exactly this. Where Apple's
  output is not reproducible (UV unwrapping, AO noise), tests use validity measures and documented tolerances
  instead of equality.
- **FoundationEssentials coverage.** Percent-encoding and any API Essentials lacks needs a small replacement. Phase 0
  finds these by building on Linux with the CI check in place.
- **Swift version and toolchain alignment.** Both packages use tools version 6.4. Perry builds providers for x86_64
  and arm64 Linux, so swift-scene's Linux CI must cover both, as it already does.
- **Binary size and startup.** Providers load into every app that links Model I/O. Keep the engine free of eager
  global state, and make procedural textures and baking lazy.
- **Refactoring validated importers.** Splitting the OBJ decoder and sharing USD schema readers touches code the
  Cyber Warrior and Arcade Cruiser comparisons already validate. Each split lands on its own, before the Model I/O
  mapper that uses it, with the existing `Scene` tests unchanged and passing.
- **Scope creep in USD.** The Model I/O mapper must fail explicitly on unsupported schemas (the existing SceneUSD
  rule) rather than drop data silently.
- **No Apple code.** Everything is implemented from documentation, observation and published papers. The oracle
  produces reference data only.

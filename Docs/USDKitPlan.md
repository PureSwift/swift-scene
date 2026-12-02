# Plan: USDKit on SceneUSD

Status: all five phases done: values, layers, reading stages, authoring stages and export, and the schema registry
(2026-12-01).

## Goal

`USDKit` is today a stub of Apple's USDKit for platforms that don't ship it: the vocabulary types work, and the 41
calls that would read, compose, author or write USD throw `USDKitError.unimplemented` or return empty handles. This
plan makes it a working USDKit on Linux (and anywhere else without Apple's framework), built on SceneUSD's pure-Swift
reader, composer and writer, and checked against Apple's USDKit itself.

The reference is the macOS 27.2 SDK's `USDKit.swiftinterface` (5,827 lines), not the documentation the stub followed.
The WWDC26 session "Discover USDKit and what's new in OpenUSD" (285) shows the intended use: open or create a stage,
traverse `descendants`, `definePrim`, `references.add`, `addTransformOperation` with the typed subscript,
`applyAPISchema` and `makeAttribute`, and `exportPackage`. Its snippets become source-compatibility tests.

## What USDKit is

- **Handles over shared state.** `USDLayer`, `USDStage`, `USDPrim` and the property types are structs whose setters
  are `nonmutating`: they are handles to a layer or stage that every copy sees. Layers are registered by identifier
  (`USDLayer.find`). Missing objects are invalid handles (`isValid == false`), not errors; only file access, parsing
  and schema application throw.
- **Sdf below, Usd above.** A layer is specs at paths, each with fields, plus time samples (`fields(at:)`,
  `setField`, `timeSample`, `traverse`, `USDPrim.Spec`, `USDLayer.Spec`). A stage composes layers and authors into its
  edit target (`editTarget`, `definePrim`, `overridePrim`, `removePrim`, `makeAttribute`, `setValue(_:at:)`).
- **Typed values.** `USDValue` holds any USD value, `USDValueProtocol` and `USDPrim.Attribute.Value` let Swift types
  (`Bool`, the integers, `Float16`/`Float`/`Double`, `String`, `USDToken`, paths, asset paths, the `USDValue.Vec*`,
  `Matrix*`, `Quat*` types and `USDArray<T>`) be read and written, and `USDPrim.Attribute.ValueType` names them.
- **Composition arcs as collections.** `references`, `payloads`, `inherits`, `specializes`, variant sets and API
  schemas are edited with list positions (`USDPrim.ListPosition`), as `SdfListOp`s.
- **Metadata.** `USDStage.Object.MetadataCollection` (custom data, asset info, documentation, display name, hidden).
- **Notices.** `addObserver(for: USDStage.ObjectsDidChange.self)` reports resynced and changed paths after edits.
- **Out of scope here.** `USDPlayer` and `USDStageComponent` (RealityKit), Spatial Preview, and the mesh and
  texture compression of `exportPackage`'s options, which are preferences: the package is written uncompressed.
  Apple's USDKit compresses meshes into its own codec (each mesh references a `<layer>.aaplmeshcodec/N.pmc` file in
  a private `GCL24` format that only Apple's runtime reads), and on macOS 27.0.1 its packages leave textures out, so
  there's no open format to match.

## Architecture

- **`SceneUSDKit`** (new target, every platform): the implementation, with USDKit's API and type names. Because its
  module name differs, it builds and is tested on macOS too.
- **`USDKit`** (existing target): on platforms without Apple's framework, `@_exported import SceneUSDKit`, so
  `import USDKit` works unchanged; still empty on Apple platforms.
- **Mutable layers in SceneUSD.** A layer store (`USDLayerData`, a class): specs by path with ordered children and
  properties, fields, list ops and time samples. It loads from SceneUSD's USDA and Crate readers and saves through
  `USDLayerWriter`. A registry maps identifiers to open layers.
- **Composition.** The stage composes its layers itself (`UsdStageData`, `UsdComposer`), as OpenUSD's Pcp does: a
  prim index per prim, its specs strongest first, each with how its paths and times map to the stage's. The
  ordering rules (LIVRPS, implied inherits, variant selections that settle, layer offsets) are SceneUSD's composer's,
  ported; SceneUSD's composer itself flattens a stage into values and leaves out classes and `over`s, which a USDKit
  stage keeps. Prims are composed as they're asked for and cached; an edit to one of the stage's layers drops the
  cache (later per changed subtree), and an authoring call posts `ObjectsDidChange`.
- **Authoring.** Edits go to the edit target's layer: defining a prim creates `def` specs and `over`s for missing
  ancestors, as OpenUSD does; property edits create the property spec with its type and variability.

## Conformance

- **Scenarios.** Each scenario (`Tests/SceneUSDKitTests/Scenarios`) is Swift that compiles against both
  `SceneUSDKit` and Apple's USDKit, recording what it observes as text: prim paths, types and specifiers, properties
  and their values at times, metadata, composed results, and the layers it writes (read back, not byte for byte).
- **Recorded results.** `Tools/usdkit-oracle/run.sh` builds the scenarios against Apple's USDKit with `swiftc`, outside
  SwiftPM (where the package's own empty `USDKit` module would shadow Apple's), runs them on macOS 27 and records
  their observations to JSON. The tests run the same scenarios on `SceneUSDKit`, on every platform, and compare.
- **Apple's defects.** On macOS 27.0.1 (26A434) Apple's value type registry fails to set up its static types
  (`.float3` …), which are invalid, and `ValueType.type(named:)` crashes until one is touched. The oracle touches one
  first, scenarios name types with `type(named:)`, and `SceneUSDKit`'s statics are tested against the named types.
- **Fixtures.** The USD Working Group samples (already fetched in CI) and SceneUSD's OpenUSD-written fixtures.

## Phases

1. **Values (done).** `USDValue` with OpenUSD's C++ type names, `USDArray`, the vector, quaternion and matrix types,
   asset paths, time codes and offsets, path expressions, and `Attribute.ValueType`, matching 939 observations of
   Apple's. `USDValue`s holding arrays (from layer fields) and the `Permission`, `Specifier`, `Variability` and
   `ListOperation` values followed with layers, and the `simd` and `Spatial` matrix conversions with handles (below).
2. **Layers (done).** In memory, matching Apple's observations: anonymous layers and the registry,
   `SdfData`-style specs with their fields (children lists, specifiers, variability and list operations with the
   C++ type names Apple reports), every spec handle (`USDLayer.Spec`, prim, pseudo-root, property, attribute,
   relationship, variant set and variant), time samples, post-order traversal, `ListOperation`, and `USDLayer.Path`
   (378 observations of paths' kinds, names, depths and algebra). Reading USDA (`SdfTextReader`, on SceneUSD's lexer)
   and Crate (`SdfCrateReader`, on SceneUSD's spec tables and value decoder) into specs, keeping list-op kinds, and
   writing USDA (`SdfTextWriter`) and Crate (`SdfCrateWriter`: version 0.8.0, or 0.9.0 with time codes), for `open`,
   `save`, `reload`, `export` and `importContents`: 23 layers read into the specs and fields OpenUSD 26.11 reads
   (`generate-sdf-reference.py`), read back the same once written as USDA or Crate, and OpenUSD reads the Crate
   SceneUSDKit writes as SceneUSDKit does. On macOS 27.0.1 Apple's USDKit can't parse USDA with typed values, so
   OpenUSD's Python API is the reference for reading. A USDZ package reads as its first file's layer; as in OpenUSD,
   creating, saving or exporting a layer as `.usdz` is refused, and Phase 5's `exportPackage` writes packages.
3. **Reading stages (done).** Opening from a URL, file path, string, `Data` (with a `UTType` stand-in where
   UniformTypeIdentifiers is missing) or layers, with a session layer and load rule; the root layer stack with
   sublayers and their offsets, references, payloads, inherits, specializes and variants across files and USDZ
   packages; prims with their specifiers, type names and flags (defined, abstract, active, loaded, model, group,
   component, instance), children, traversal with predicates, default prim, up axis, units, time codes per second and
   time range; authored properties in dictionary order, attribute types, variability and values at time codes
   (samples retimed by layer offsets, held or interpolated as USD does, blocks, and value clips), relationship
   targets and attribute connections mapped through arcs, and composed metadata (dictionaries merged, list
   operations applied): 13 stages compose as OpenUSD 26.11 composes them, with payloads loaded and not
   (`generate-stage-reference.py`). Schema-defined properties came with the schema registry, and prototypes with
   instancing (below), and stage objects and their metadata after them (below).
4. **Authoring stages (done).** Stages compose again after edits to their layers (each layer counts its
   edits); the edit target (the root layer, or a variant in a layer through `VariantSet.withEditTarget`);
   `definePrim` (typeless `def`s for ancestors the stage doesn't define, stopping at a prim that doesn't come out
   valid), `overridePrim` and `removePrim`; `makeAttribute`, `makeRelationship`, values at the default and at times
   (checked against the attribute's type), `clear`, targets and connections (with their specs), and prim metadata
   (documentation, hidden, custom data by key path); references, payloads, inherits and specializes (add at a list
   position, remove into the deleted list, clear, set), variant sets (names, selections, variants, adding them,
   selecting, clearing and blocking, and authoring inside a variant); API schemas (applied at the back of the
   prepended list, removed into the deleted list); transform operations (adding and clearing them, and each
   operation's and the prim's local transform as `UsdGeomXformOp` and `GetLocalTransformation` compute them, the
   `orient` through `GfRotation`); layer muting; and the up axis and units: 15 scenarios author what OpenUSD 26.11
   authors (`authoring/scenarios.json`, `generate-authoring-reference.py`), and 21 prims' transforms match OpenUSD's
   in the stage reference. Change notices: each authoring call posts one `ObjectsDidChange` (OpenUSD may send
   several) with the paths it resynced (new prims, property specs added or removed, composition fields, prims whose
   composition reads a resynced one) and the paths whose information only changed (values, other metadata, targets,
   stage metadata), matching OpenUSD's notices for every scenario's calls taken together. A stage composes again
   only after edits to its own layers (each layer counts its edits). Edits made directly through `USDLayer` are
   notified too: each public layer call, like each stage call, is a change block, as OpenUSD's `SdfChangeBlock`s
   make them, and when the outermost one ends every stage with observers that has opened an edited layer posts one
   notice (`layerEdits` matches OpenUSD's notices call by call). The stage making the edits keeps the prims composed
   before them; another stage classifies against the prims it last composed, reading only what it keeps, so stages
   on other threads aren't composed from under them. Replacing a layer's contents (`importContents`, `reload`)
   reports the specs removed and added and the fields that differ, as OpenUSD does.
5. **Export (done).** `save` writes every edited, non-anonymous layer the stage uses outside the session layer's
   stack (each layer knows whether it has unsaved edits), `saveSessionLayers` those in it, and `reload` reads them
   all again. `exportFlattened` (and the `FilePath` overload) writes the stage as `UsdStage::Export` does: one layer
   with the root and session layers' metadata (not sublayers) and a `doc` naming the root layer; every active prim
   in composed order with its composed specifier, type and metadata (list operations applied); its authored
   properties in dictionary order with their metadata, the strongest default (a block included) and the value at
   each sample time in stage time (layer offsets and value clips applied), targets and connections in the stage's
   namespace, and `./` and `../` asset paths made absolute; instances as `append references` to
   `Flattened_Prototype_N` overs at the root, written first, composed from the instance's arcs without its own
   opinions on its descendants. `exportPackage` writes the root layer first under its own name, then the layers
   and files its sublayers, references, payloads, clips and asset values name, below the root layer's directory
   where they are, else (and for search paths) in a directory numbered per source directory, as
   `UsdUtils.CreateNewUsdzPackage` lays them out; each layer is written as the stage holds it (Crate unless
   `.usda`) with its asset paths renamed, and other files are copied. 13 stages flatten (payloads loaded and not)
   and 5 package as OpenUSD 26.11 does (`generate-export-reference.py`), except that OpenUSD's packager drops the
   offsets of sublayers it renames, which the package keeps. Reading USDA now makes relative inherits,
   specializes, targets and connections absolute, as OpenUSD's parser does. Left for later: texture and mesh
   compression (the options are accepted and ignored) and the session layer in packages (OpenUSD leaves it out).

**Schema registry (done, after Phase 5).** OpenUSD 26.11's 135 schemas, with their kinds and ancestors, and the prim
definitions of its 114 concrete typed and applied API schemas, are generated into `UsdSchemaDefinitions.swift`
(`Tools/generate-usd-schemas.py`, from `UsdPrimDefinition::FlattenTo`, without documentation) and read once, when
first needed. A prim's definition composes from its type's and each applied API schema's in order (a multiple-apply
schema's properties named for its instance), the first definition of a property winning; it is the weakest opinion of
each property it defines. So `propertyNames`, `properties` and `attributes` include schema-defined properties (and
`authoredPropertyNames`, `authoredProperties` and `authoredAttributes` don't), which are valid and resolve to their
fallback values unless authored or blocked, take their type and variability from the schema, and are never custom;
`appliedSchemas` and `hasAPISchema` include the API schemas types and schemas build in, leaving out names OpenUSD
doesn't register; `isSchema` follows schema inheritance; and `applyAPISchema` and `removeAPISchema` refuse anything
but a single-apply API schema, or a multiple-apply one with an instance name. Flattening writes authored opinions only,
and `transform(at:)` stays nil unless `xformOpOrder` is authored. The schema scenario (`SchemaScenarios.swift`)
observes what OpenUSD observes (`generate-schema-reference.py`), and each of the 114 definitions composes the
properties, types, variability and applied schemas OpenUSD's does. Apple's USDKit on macOS 27.0.1 knows the schema
types (inheritance and which schemas apply match it) but loads no definitions, since it can't parse the USDA they're
written in, so OpenUSD is the reference for the rest.

**Instancing (done, after the schema registry).** As OpenUSD's `Usd_InstanceCache`: an instance's key is the sites its
own arcs bring in (not those its ancestors' arcs do, nor its own opinions on its descendants), with their time
offsets, and the variants it selects; instances with the same key share a prototype, `/__Prototype_N` at the root, an
untyped `def` without properties or metadata whose children compose from the first instance's sites alone.
Prototypes nest: an instance inside a prototype shares the prototype of the stage's instances like it. New prototypes
are numbered as OpenUSD numbers them with `USD_ASSIGN_PROTOTYPES_DETERMINISTICALLY` set (by their first instance's
path, the stage's instances before those in prototypes), and a prototype keeps its number while it has instances, as
OpenUSD's counter does; by default OpenUSD numbers them in its hash table's order, so the scenario names prototypes
by their first instance. The prims below an instance are instance proxies, its prototype's prims at its paths, which
the stage's traversals visit as `UsdPrimRange` does with instance proxies off (they don't reach a prototype or below
an instance), and nothing is authored on them or in a prototype, as both OpenUSD and Apple refuse. `prototype` and
`isPrototype` report them. The instancing scenario (`InstanceScenarios.swift`) observes what Apple's USDKit observes,
and `InstancingTests` what OpenUSD 26.11 does on stages Apple's can't read (variants, `instanceable` in USDA). Flattening
shares instance keys with the stage. Apple's API has nothing more for instancing: no list of a stage's prototypes,
and no predicate that traverses instance proxies.

**Stage objects and metadata (done, after instancing).** `USDStage.Object` is a prim or property: `object(at:)` gives
a prim (invalid, with an empty path, where the stage has none) or a property of a prim the stage has, and objects
convert to and from `USDPrim`, `Property`, `Attribute` and `Relationship`. Every stage object reads and writes its
metadata through `MetadataCollection`, as `UsdObject` does: typed reads take the strongest opinion holding the type
(nothing converts), key paths reach into dictionaries, and `allMetadata` and `allAuthoredMetadata` compose every
field but those holding children, arcs and values. A dictionary opinion merges weaker dictionaries in but resolves to a
weaker opinion that isn't one, as OpenUSD's composer does. A property a schema defines counts its definition's
`custom`, `typeName` and `variability` as authored and takes its other fields as fallbacks (a dictionary only beneath
an authored one), with `default`; the pseudo-root's metadata is the session and root layers' (not their sublayers').
Writes go to the edit target's spec, values as given; only fields OpenUSD's schema registers for the object's spec
type are written or cleared (others throw), and clearing a key path drops the dictionaries it empties. `USDValue`
prints as Apple's does, `USDValue(core: …)` with OpenUSD's `VtValue` text. The metadata scenario
(`MetadataScenarios.swift`) observes what Apple's USDKit observes (it ends the process reading an invalid prim's
metadata, so the scenario reads none), the stage reference compares each prim's and property's authored metadata with
OpenUSD's `GetAllAuthoredMetadata`, and `MetadataTests` checks schema properties, the pseudo-root and dictionary
composition against OpenUSD 26.11.

**Handles (done, after stage objects).** What was left of Apple's interface once the phases were done. Prims,
properties, attributes and relationships are `Hashable`, equal when they name the same path on the same stage, and
describe themselves as OpenUSD's `UsdDescribe` does (`'Xform' instance prim </Inst> with prototype <…> on stage with
rootLayer @…@, sessionLayer @…@`, or `null prim`); their `init()` is an empty handle on no stage. Stages are equal when
they're the same stage, and a stage's session layer is named after its root layer, as OpenUSD names it. Properties
convert to attributes and relationships (`nil` for the other kind) and back, and give their `baseName` and
`namespace`. Predicates, time codes (with `safeStep`), references and payloads print as Apple's do; references keep
their `customData`, which their equality includes. A stage's `defaultPrim`, `timeCodesPerSecond` and
`timeCodeRange` (`0...0` when none is authored) are settable. `ExportOptions` are `Hashable`. Prim specs' children
and properties are settable (dropping those left out and moving in those from elsewhere), as are their default
values, substitutions and `relocates`, which OpenUSD 26.11 no longer has on prims but Apple's USDKit keeps: they're
read and written in USDA (relative to the prim, as Apple writes them) and Crate (value type 58), and, as in Apple's,
they don't move what the prim composes.
Half-precision values are metadata values, `Vec2h`…`Vec4h` give their `simd` vectors, and `Matrix3d`/`3f` and
`Matrix4d`/`4f` convert to and from `simd` and `Spatial`, a row becoming a column as in Apple's. The objects scenario
(`ObjectScenarios.swift`) observes what Apple's USDKit observes; Apple's USDKit can't reopen the USDA it exports and
drops relocates from Crate on macOS 27.0.1, so those observations aren't compared. The scenario also observes that
a package leaves out the stage's session layer, as both Apple's and OpenUSD's do. `USDLayer.ChangeList` and its
entries and flags are declared as Apple declares them, but Apple's API hands one out nowhere, so nothing makes one
and their descriptions are ours.

Each phase ends with its differential tests passing on macOS, its recorded tests on Linux, and the Foundation check.

## Risks

- **API breadth.** The interface is large; each phase lists what it leaves unimplemented, which still throws
  `unimplemented` or returns an invalid handle.
- **Recomposition cost.** Whole-stage recomposition after every edit is simple but slow for large stages; incremental
  recomposition follows once behavior is right.
- **Foundation.** USDKit's API uses `URL`, `Data` and `UTType` (Foundation) and `FilePath` (System). On Linux these come
  from FoundationEssentials and swift-system where possible; `UTType` needs a small stand-in.

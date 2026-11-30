# Model I/O reference data

`oracle/*.json` is reference data recorded from Apple's Model I/O by the two scripts in `Tools/modelio-oracle`. It is
the independent standard SceneModelIO is tested against (see `Docs/ModelIOPlan.md`). The scripts record data only: no
Apple code or binaries are copied, and the tests run on every platform without Model I/O.

- `main.swift` records meshes: the generators and the OBJ cube, one file per case.
- `data-model.swift` records how the data model behaves, one `model-<family>.json` file per family.

To regenerate, on macOS, from the repository root:

```sh
xcrun swift Tools/modelio-oracle/main.swift Tests/SceneModelIOTests/Fixtures
xcrun swift Tools/modelio-oracle/data-model.swift Tests/SceneModelIOTests/Fixtures
```

Each file records the operating system it came from. The current files come from macOS 27.

## Cases

| Case | Model I/O call |
| --- | --- |
| `generator-box` | `MDLMesh(boxWithExtent: [1, 2, 3], segments: [1, 1, 1], …)` |
| `generator-box-segments` | Box with segments `[2, 3, 1]` |
| `generator-box-inward` | Box with inward normals |
| `generator-sphere` | `sphereWithExtent: [1, 1, 1], segments: [8, 6]` |
| `generator-hemisphere` | `hemisphereWithExtent: [1, 1, 1], segments: [8, 4], cap: true` |
| `generator-cylinder` | `cylinderWithExtent: [1, 2, 1], segments: [8, 2]`, both caps |
| `generator-capsule` | `capsuleWithExtent: [1, 2, 1], cylinderSegments: [8, 2], hemisphereSegments: 3` |
| `generator-cone` | `coneWithExtent: [1, 2, 1], segments: [8, 2], cap: true` |
| `generator-plane` | `planeWithExtent: [2, 0, 1], segments: [2, 3]` |
| `generator-icosahedron` | `icosahedronWithExtent: [1, 1, 1]` |
| `asset-cube-obj` | `MDLAsset(url: assets/cube.obj, preserveTopology: false)` |
| `asset-cube-obj-topology` | The same with `preserveTopology: true` |

Every generator uses `geometryType: .triangles`, outward normals unless stated, and no allocator. The exact call is
in each file's `operation`.

`assets/cube.obj` and `cube.mtl` were written for these tests: a unit cube with shared positions, per-face texture
coordinates and normals, two groups (`sides`, `caps`) and two materials (`red` and a half-transparent `blue`).

## Mesh schema (version 2)

- `source`: `tool`, `schemaVersion` and `operatingSystem`.
- `name` and `operation`: the case and the Model I/O call it records.
- `objects`: every object, depth first. Each has `path`, `className`, `name`, an optional column-major `transform`
  and an optional `mesh`.
- `mesh`:
  - `vertexCount`, and `layouts` (strides, trailing unused slots dropped).
  - `vertexBuffers`: `length` and an FNV-1a 64-bit hash `fnv1a64` of the bytes.
  - `attributes`: `name`, raw `format` (`MDLVertexFormat`), `offset`, `bufferIndex`, `componentCount`, and every
    vertex's components as floats in `values`. Normalized integers map to [0, 1] or [-1, 1].
  - `submeshes`: `name`, raw `geometryType` and `indexType`, `indexCount`, every index, the `material`, and the
    `topology` when there is one: `faceCount`, each face's corner count in `faceTopology`, and the crease and hole
    counts.
  - `boundingBoxMin` and `boundingBoxMax`: Model I/O's `boundingBox`.
- `material`: `name` and every property's `name`, raw `semantic` and `type`, and its value as `float`, `float2`,
  `float3`, `float4`, `string`, `url` (the last path component) or `color` (sRGB red, green, blue and alpha).

Version 2 added `topology` and `color`. Version 1 recorded colors through `float3Value`, which is zero for a color.

## Data model families (version 2)

Each `model-<family>.json` has `source`, `name`, `operation` and `records`. A record is a `label` with `values`
(numbers) or `text` (strings), or both. The labels are what the tests look up, and the script shows what each one
measures. Numbers JSON can't hold are written as the strings `inf`, `-inf` and `nan`.

| Family | What it records |
| --- | --- |
| `vertex-formats` | Every named format's raw value, and the size `setPackedOffsets` and `setPackedStrides` give it |
| `vertex-descriptor` | Default slots, `addOrReplaceAttribute`, removal, packing across buffers, copying, reset |
| `mesh` | Submesh conversion and topology, `indexBufferAsIndexType:`, bounds of made and empty meshes, and attribute data in its own format and converted |
| `materials` | The scattering functions' properties, lookup, replacement and removal, property conversions, texture filter and sampler defaults, nodes and the empty graph |
| `transform` | Composition, decomposition, keyed sampling, key times, global transforms |
| `animated-values` | Scalars, vectors, quaternions, matrices and arrays: keys, sampling and precision |
| `objects` | Paths, lookup, enumeration, containers, object and asset bounds |
| `camera-light` | Camera defaults and derived values, projection, look-at, rays, stereo matrices, light defaults and color temperatures |


Attribute values are read from the vertex buffers with each attribute's own offset, stride and format.
`vertexAttributeData(forAttributeNamed:as:)` is not used: converting texture coordinates to `float4` with it returned
data that isn't (u, v, 0, 1).

## Model I/O behavior the data shows

- All generators and the OBJ loader produce one interleaved buffer: position (`float3`, offset 0), normal (`float3`,
  offset 12), texture coordinate (`float2`, offset 24), stride 32.
- **Bounding boxes cover only referenced vertices.** The hemisphere generator leaves 18 of its 45 vertices
  unreferenced, below the cut, and `boundingBox` excludes them.
- **OBJ loading.** The cube becomes one mesh named after its first group and material (`sides_red`), with 24
  vertices: one per distinct position, texture coordinate and normal. Submeshes are named `<group>_<material>`.
  Without `preserveTopology` the quads are triangulated (24 and 12 indices). With it, the geometry type is quads (raw
  value 4), the quads are kept (16 and 8 indices), and each submesh has a topology of four-corner faces.
- **MTL loading.** Materials become physically plausible scattering functions. `Ns 32` gives roughness 0.9, and sheen
  defaults to 0.05.

- **Vertex formats and packing.** `setPackedOffsets` gives every slot an offset, unused ones too. `setPackedStrides`
  sets a buffer's stride to the sum of its attributes' sizes, whatever their offsets. Both treat the normalized 8-bit
  formats as taking no space. The 10-10-10-2 formats carry the 32-bit integer element types.
- **Descriptors.** A new descriptor has 31 empty attribute and layout slots; an empty `MDLMesh()` has none. Adding an
  attribute replaces one with the same name and time, or fills the first empty slot. Removing one empties its slot.
- **Submeshes.** Quads convert to triangles as fans and keep their name, material and topology. Model I/O has no other
  conversion: quads to lines gives a submesh with no indices. A converted index buffer is sized at the index count
  times the bit depth, as if bits were bytes.
- **Attribute data.** Converting to another format writes only the components both formats have, one after another
  with no gap, but reports the new format's stride. So converting to a format with more components scrambles the
  layout. This is why `main.swift` reads buffers directly.
- **Materials.** A material lists its scattering function's own property objects. The plain function's `specular`
  and `normal` are empty properties. The physically plausible function's `anisotropic` is the property named
  `anisotropicRotation`, and its `anisotropicRotation` is empty. `removeAllProperties` keeps the function's
  properties. Lookup by semantic finds the last match. A new property is a float of 0, and setting `floatValue`
  changes only the first of four shared components. A color is stored apart from them and keeps its own type.
  Luminance is the float's value, a float2's mean, or a color's Rec. 709 luma; for float3 and float4 it follows a
  formula not yet identified.
- **Property graphs.** A graph of any node raises "input cannot be assigned to multiple nodes" on macOS 27, so only a
  single node and the empty graph are recorded.
- **Transforms.** Translation × rotation × shear (upper triangle) × scale, with Euler angles applied z, then y, then x. A mirroring
  matrix decomposes to three negative scales. A value set without a time is kept at the largest double, which shows in
  `keyTimes`. The untimed getters give the first key, the matrix the last. Global transforms ignore
  `resetsTransform`.
- **Animated values.** Linear by default, clamped at both ends. A single quaternion slerps the short way, but in an
  array quaternions interpolate component by component, and matrices always do. Keys reset out of order stay as
  given, and sampling checks the last key before the first. An array of the wrong length is ignored.
- **Bounds.** An object's bounds take each child's bounds through the object's transform and then the child's own
  again. An asset's take each mesh's through the transforms on its path in reverse order. An empty mesh's box counts as
  its two corners.
- **Cameras and lights.** The field of view follows from the focal length and the 24 mm aperture. An orthographic
  camera still gives the perspective projection. Stereo eyes are a hundredth of the interpupillary distance apart and
  unaffected by vergence. `frameBoundingBox` on an untransformed camera gives values that aren't finite. A
  physically plausible light is a 6500 K spot; color temperatures are close to, but not exactly, a Planckian locus
  conversion.

`OracleReferenceTests` checks that every mesh case is present, uses the current schema, and is self-consistent: value
counts, index ranges, buffer lengths and the referenced-vertex bounding box. `VertexDataTests`, `MaterialTests`,
`TransformTests` and `ObjectTests` compare SceneModelIO with all of it, including rebuilding each recorded mesh from
its values and matching the buffer hashes.

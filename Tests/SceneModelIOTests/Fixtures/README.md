# Model I/O reference data

`oracle/*.json` is reference data recorded from Apple's Model I/O by `Tools/modelio-oracle/main.swift`. It is the
independent standard SceneModelIO is tested against (see `Docs/ModelIOPlan.md`). The tool records data only: no
Apple code or binaries are copied, and the tests run on every platform without Model I/O.

To regenerate, on macOS, from the repository root:

```sh
xcrun swift Tools/modelio-oracle/main.swift Tests/SceneModelIOTests/Fixtures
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

## Schema (version 1)

- `source`: `tool`, `schemaVersion` and `operatingSystem`.
- `name` and `operation`: the case and the Model I/O call it records.
- `objects`: every object, depth first. Each has `path`, `className`, `name`, an optional column-major `transform`
  and an optional `mesh`.
- `mesh`:
  - `vertexCount`, and `layouts` (strides, trailing unused slots dropped).
  - `vertexBuffers`: `length` and an FNV-1a 64-bit hash `fnv1a64` of the bytes.
  - `attributes`: `name`, raw `format` (`MDLVertexFormat`), `offset`, `bufferIndex`, `componentCount`, and every
    vertex's components as floats in `values`. Normalized integers map to [0, 1] or [-1, 1].
  - `submeshes`: `name`, raw `geometryType` and `indexType`, `indexCount`, every index, and the `material`.
  - `boundingBoxMin` and `boundingBoxMax`: Model I/O's `boundingBox`.
- `material`: `name` and every property's `name`, raw `semantic` and `type`, and its value as `float`, `float2`,
  `float3` (also used for colors), `float4`, `string` or `url` (the last path component).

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
  Without `preserveTopology` the quads are triangulated (24 and 12 indices). With it, the geometry type is variable
  topology (raw value 4), and the quads are kept (16 and 8 indices).
- **MTL loading.** Materials become physically plausible scattering functions. `Ns 32` gives roughness 0.9, and sheen
  defaults to 0.05.

`OracleReferenceTests` checks that every case is present, uses the current schema, and is self-consistent: value
counts, index ranges, buffer lengths and the referenced-vertex bounding box. It also pins down the behaviors above.

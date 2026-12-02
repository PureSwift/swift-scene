# Model I/O reference data

`oracle/*.json` is reference data recorded from Apple's Model I/O by the two scripts in `Tools/modelio-oracle`. It is
the independent standard SceneModel is tested against (see `Docs/ModelIOPlan.md`). The scripts record data only: no
Apple code or binaries are copied, and the tests run on every platform without Model I/O.

- `main.swift` records meshes: the generators and the OBJ cube, one file per case.
- `data-model.swift` records how the data model behaves, one `model-<family>.json` file per family.

To regenerate, on macOS, from the repository root:

```sh
xcrun swift Tools/modelio-oracle/main.swift Tests/SceneModelTests/Fixtures
xcrun swift Tools/modelio-oracle/data-model.swift Tests/SceneModelTests/Fixtures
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

Files of several cases record each with a `label`; `main.swift` shows each label's call.

| File | Cases |
| --- | --- |
| `generators-box`, `-sphere`, `-cylinder`, `-capsule`, `-cone`, `-plane`, `-icosahedron` | Each generator's segment counts, elliptical extents, inward normals, caps, and the lines and quads geometry types |
| `generators-class-methods` | `newBox`, `newEllipsoid`, `newCylinder`, `newCapsule`, `newEllipticalCone`, `newPlane`, `newIcosahedron` |
| `operation-normals` | `addNormals(withAttributeNamed:creaseThreshold:)` on spheres, boxes, the OBJ cube and an icosahedron |
| `operation-tangents` | The two `addTangentBasis` calls and `addOrthTanBasis` on a box and a sphere |
| `operation-unique` | `makeVerticesUnique` on triangles, quads and lines |
| `operation-attributes` | Flipping texture coordinates, adding, removing and replacing attributes, setting the descriptor and the vertex count |
| `operation-subdivide` | Catmull–Clark subdivision of quads and triangles, one and two levels |
| `operation-unwrap` | `addUnwrappedTextureCoordinates`, into a new attribute and over an existing one |
| `operation-bake` | Ambient occlusion baked onto a plane under a box, at several ray counts, attenuations and a quality, and to a texture; light maps from point, spot, directional, ambient and plain lights, two lights, none, and a light the box shadows, and to a texture |
| `import-<file>` and `import-<file>-topology` | `MDLAsset(url:)` of each file in `assets`, without and with `preserveTopology` |
| `import-cube-obj-descriptor` | Loading `cube.obj` with a vertex descriptor of separate buffers and other formats |
| `model-usd` | Each USD file's asset times, up axis, objects, transform stacks sampled at 0, 1 and 2 seconds, global transforms and camera; the files `export(to:)` writes for `hierarchy.usda` (as `usda`, `usdc` and `usd`), the OBJ cube with and without topology, and `shapes.obj`; and `MDLUtility.convertToUSDZ` of `hierarchy.usda` |
| `model-io` | `canImportFileExtension:`, `canExportFileExtension:`, and every file `export(to:)` writes for boxes, the OBJ cube with and without topology, the PLY pyramid and a moved box |

Every generator uses `geometryType: .triangles`, outward normals unless stated, and no allocator. The exact call is
in each file's `operation`.

The other assets were written for Phase 3:
- `shapes.obj` and `shapes.mtl`: objects and groups, faces without normals or texture coordinates, a pentagon,
  negative indices, vertex colors, a missing material, and texture maps.
- `bare.obj`: a triangle with nothing else.
- `pyramid-*.ply`: one square pyramid as ASCII, binary little endian and binary big endian, with normals, colors,
  texture coordinates and a quad face.
- `tetrahedron-*.stl`: one tetrahedron as ASCII and binary.
- `hierarchy.usda`, and `hierarchy.usdc` and `hierarchy.usdz` made from it with `usdcat` and `usdzip`:
  - Xforms with translate, rotateXYZ and scale, and one with translate time samples;
  - a mesh of a quad, a triangle and a pentagon, with face-varying normals, indexed texture coordinates and a
    constant display color, bound to a Preview Surface material;
  - a triangle with vertex normals;
  - a camera and two lights.
- `zup.usda`: a Z-up layer in centimeters with a Catmull–Clark quad.

Phase 4 added images and textured materials:
- `rgba.png` (4×3, varying alpha), `rgb.png` (5×4), `gray.png` (3×3) and `height.png` (8×8, a bowl), written as PNG
  for these tests, and `photo.jpg`, `rgb.png` saved as JPEG by `sips`.
- `textured.obj` and `textured.mtl`: a triangle whose material maps every texture keyword Model I/O reads, some
  over a number, one missing file, and keywords it ignores.
- `textured.usda`: a triangle bound to a Preview Surface whose diffuse color, roughness and normal are UsdUVTexture
  outputs, one of a missing file.

Phase 5 added `skinned.usda`, which passes `usdchecker`:
- a skeleton root holding a three-joint skeleton with bind and rest transforms, playing a `SkelAnimation` with
  sampled translations and rotations and unsampled half-precision scales;
- two skinned meshes: one of two quads with two vertex influences per point and a bind transform, one triangle with
  one constant influence;
- an Xform whose operations include a sampled `rotateX`, an inverted translate and a `rotateZYX`;
- a second skeleton root that binds its skeleton itself, whose mesh inherits that binding and has five
  influences per point, and whose skeleton plays no animation.

The USD wrap-up added `textured.usdz`, `usdzip`'s package of `textured.usda` with `rgba.png` and `gray.png`.

`assets/cube.obj` and `cube.mtl` were written for these tests: a unit cube with shared positions, per-face texture
coordinates and normals, two groups (`sides`, `caps`) and two materials (`red` and a half-transparent `blue`).

The IES profiles in `assets` were written for these tests too: `spot.ies`, lit to 40° and brighter toward 90° around
the axis; `narrow.ies`, lit to 10° the same all around; `doubled.ies`, with a candela multiplier of 2; `uniform.ies`,
the same in every direction; and `dark.ies`, with no light at all. Model I/O hangs given a file that isn't a profile,
so none is recorded.

## Mesh schema (version 2)

- `source`: `tool`, `schemaVersion` and `operatingSystem`.
- `name` and `operation`: the case and the Model I/O call it records.
- `objects`: every object, depth first. Each has an optional `label` (in files of several cases), `path`,
  `className`, `name`, an optional column-major `transform`
  and an optional `mesh`.
- `mesh`:
  - `vertexCount`, and `layouts` (strides, trailing unused slots dropped).
  - `vertexBuffers`: `length` and an FNV-1a 64-bit hash `fnv1a64` of the bytes.
  - `attributes`: `name`, raw `format` (`MDLVertexFormat`), `offset`, `bufferIndex`, `componentCount`, and every
    vertex's components as floats in `values`, for as many vertices as the buffer holds. Normalized integers map to
    [0, 1] or [-1, 1].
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
| `skeletons` | Matrix arrays, new skeletons, packed joint animations and bind components; transform stacks built op by op, every rotation order and `setLocalTransform`; `skinned.usda` and `hierarchy.usda`'s objects, components, operations, skeletons, joint attributes and animations; and `skinned.usda` exported |
| `voxels` | Boxes voxelized at several sizes, divisions and positions, with shells and shell widths; voxel locations, bounds, existence and extents; arrays from index data; set operations, added voxels and signed shell fields; and the meshes, coarse meshes and signed-field surfaces Model I/O makes of them |
| `probes` | Spherical harmonics of constant, single-face and gradient cube maps at each level; probes without textures and made from a cube map; probes placed on a uniform grid at several densities; and photometric lights from `assets/*.ies`: their properties, irradiance at several points, cube maps, harmonics and textures |
| `textures` | Channel encodings; textures of data from both origins, their mip levels and cubes; image files; checkerboards, color and temperature swatches, noise, normal maps and sky cubes; and `textured.obj` and `textured.usda`'s materials before and after `loadTextures` |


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
`TransformTests` and `ObjectTests` compare SceneModel with all of it, including rebuilding each recorded mesh from
its values and matching the buffer hashes.

## Phase 2 behavior the data shows

**Generators.** Model I/O raises an exception for a box of any geometry type but lines, triangles and quads, and an
ellipsoid of any but triangles and lines.

- **Inward normals.** Only the box rewinds its faces; quads become `a, b, d, c`. Every other shape just negates its
  normals.
- **Ellipsoid.** A hemisphere is the full sphere's rows, plus one past the pole when the row count is odd, with only
  the upper half indexed. `cap` changes nothing. Lines outline each quad of the grid.
- **Cylinder.** Side normals point away from the axis, `normalize(x, 0, z)`, which isn't the ellipse's normal. With a
  bottom cap and no top, the bottom fan's center index is the second-to-last vertex, which is the wrong one. Lines
  draw the side's quads and each cap's spokes.
- **Capsule.** The ring's x radius is `extent.z` and its z radius `extent.x`, and the ends are `extent.z` tall. The
  cylinder between them can be negative, in which case its rows run downward. Normals point away from each end's
  center, and texture v runs linearly from the top. When `extent.y` is no more than `extent.z`, the result is an
  ellipsoid of radii `(extent.x, extent.y / 2, extent.z)` with `hemisphereSegments` rows, named as an ellipsoid.
- **Cone.** Always has its base. Side normals are `normalize(x, -extent.x / (4 extent.y), z)`, so they point down at
  the tip. Side texture u is `(1 + cos θ) / 4`, and each row's v is 3 ÷ radial segments below the last.
- **Plane.** Lies flat along the smallest dimension, ties going to the first axis. Its normal is −(u × v). Lines
  draw each cell's two edges from its first corner, then the far row and column.
- **Icosahedron.** Normals point along the position, and lines draw each of the 30 edges once.
- **Class methods.** Each is one of the extent generators with its parameters rearranged. `newEllipticalCone` takes
  its radii as diameters.

**Operations.**

- **Unique vertices.** `makeVerticesUnique` gives each index its own vertex, numbering on across submeshes, and
  keeps index types and topology.
- **Normals.** `addNormals` makes vertices unique and turns quads into triangles. Each corner then gets the mean, not
  renormalized, of its face's normal and those of the faces at the same position whose dot product with it exceeds
  the threshold. Positions match within a small tolerance, since generated seams differ in the last bits.
  Zero-area triangles take neighboring normals by a rule not yet identified.
- **Tangents.** The tangent and bitangent are each triangle's directions of increasing u and v. The last triangle to
  touch a vertex sets them rather than an average, and a zero tangent becomes (1, 0, 0). The normal-aware form
  removes the normal's part. The orthogonal form stores handedness in w as the sign of (n × t) · b.
- **Attributes.** Adding one puts it in a buffer of its own, with a stride of the format's packed size, so the
  normalized 8-bit formats get an empty buffer. Adding data names the attribute after its `type` argument. Removing
  only empties the slot.
- **Replace and update.** Both copy values from another mesh's attribute data, but not from a hand-built
  `MDLVertexAttributeData`.
- **Descriptor and vertex count.** Setting the descriptor lays the data out anew. Setting the vertex count resizes
  nothing.
- **Bounds.** `boundingBox` is computed whenever it's read.
- **Subdivision.** Catmull–Clark over index connectivity, positions only, into triangles with 32-bit indices, named
  `<name>_subd<levels>`. Each level lists all input vertices first, then face points, then edge points. Level 1
  numbers edges in first-seen order; deeper levels use the order the previous step built them in: face edges, then
  each old edge's halves. Boundaries use the smooth rules, corners included.
- **Unwrapping.** Makes vertices unique, and overwrites an existing attribute of that name in place.

`GeneratorTests` and `MeshOperationTests` compare SceneModel's results with every case. Two kinds of corner aren't
compared, because float noise decides them:
- the zero-area triangles at a sphere's top pole;
- the nearly degenerate ones at its bottom pole, along with the band whose smoothing takes those in.

Unwrapping is checked for validity rather than equality: coordinates in [0, 1], no zero-area triangles, and no
overlaps.

## Phase 3 behavior the data shows

**Formats.** Model I/O imports `obj`, `ply`, `stl`, `usd`, `usda`, `usdc`, `usdz` and `abc`, in any case. It
exports the same formats except `usdz`.

**OBJ import.**
- **One mesh.** The whole file is one mesh, with a submesh for each group and material in the order they first
  appear. Submeshes are named `<group>_<material>`, or `MDL_OBJ` without a group, and the mesh takes the first
  submesh's name.
- **Vertices.** A vertex is each distinct position, texture coordinate and normal, in the order faces meet them,
  32-bit indexed. Layout: position, normal, a float4 color when positions have colors, and texture coordinate,
  packed in one buffer. Only the attributes the file has are present.
- **Defaults.** A face without a normal gets (0, 1, 0), and one without a texture coordinate gets (0, 0).
- **Polygons.** Quads are cut in two, and larger polygons are silently dropped. With `preserveTopology`, a
  submesh of triangles or quads only takes that type, and a mixed one becomes variable topology, each with a
  topology.
- **Materials.** Physically plausible, with the loader's own property names (`anisotropicMapRotation`,
  `clearCoat`, `indexOfRefraction`, `ao`). `Kd` is the base color, `Ka` the emission and `Ks` the specular. `Ns`,
  `d`, `bump` and `disp` add `specularExponent`, `opacity`, `bump` and `displacement`, in the order their keywords
  first appear. A texture map wins over its number: see Phase 4.
  A material missing from the libraries takes the last one found, and faces before any `usemtl` get an unnamed
  default material.

**PLY import.**
- **Contents.** One mesh named after the file, with positions, then normals and float3 colors when present.
  Texture coordinates aren't read.
- **Faces.** One unnamed submesh of 32-bit triangles, with a quad `a b c d` cut as `a b c` and `d a c`, and a
  `PLY Material`. Topology is never kept.

**STL import.**
- **Contents.** A vertex per facet corner, with the facet's normal, and one unnamed 16-bit submesh with an
  `STL material`.
- **Name.** The mesh is named after the solid, or after a binary file's header.
- **Path.** Spaces and slashes in that name become underscores in its path.

**Load options.** A vertex descriptor given to the loader lays each mesh out as it says.

**Export.**
- **OBJ.** `# Apple ModelIO OBJ File: <stem>` and `mtllib <stem>.mtl`. Each submesh gets `g`, its distinct
  positions, normals and texture coordinates in face order, `usemtl`, its faces, and `s off`.
- **MTL.** Statements are tab-indented, in a fixed order (`Kd`, `Ka`, `Ks`, `d`, `ao`, `Ns`, then the physically
  plausible values).
- **PLY.** ASCII, beginning `ply ` with a trailing space. Each submesh gets a file of all the mesh's vertices
  (positions, and colors as uchar) and that submesh's triangles.
- **STL.** Binary, with the name as its header and zero normals.
- **Transforms.** Every format applies each mesh's global transform to positions, but not to normals.
- **Colors in OBJ.** When a PLY mesh with colors is exported as OBJ, Model I/O writes the colors out of step with
  their vertices. `AssetExportTests` compares only the positions there.

`AssetImportTests` and `AssetExportTests` compare SceneModel with all of these. Every import matches, every exported
file matches line for line or byte for byte, and each exported format reads back.

**USD import.**
- **Objects.** Every prim but materials and shaders is an object, children sorted by name. Meshes are `MDLMesh`
  and cameras `MDLCamera`. Xforms, scopes and lights are plain `MDLObject`s.
- **Transforms.** Xforms, meshes and cameras get an `MDLTransformStack`, with no key times when nothing is
  authored. A static op has one key at 0, and sampled ops are keyed at time code ÷ time codes per second. The
  stack composes its ops in order, the first outermost. Other prims have no transform.
- **Asset.** Start and end times are the time codes in seconds, and the frame interval is 1 ÷ time codes per
  second. The up axis follows `upAxis`. Positions are left in their authored units and axis, and subdivision
  schemes are ignored.
- **Vertices.** Each point keeps its index the first time a corner uses it. A corner whose normal, texture
  coordinate or color comes from another element of that primvar gets a new vertex after the points.
- **Faces.** Quads are cut `0 1 2`, `0 2 3`. Larger polygons are ear-clipped from the first corner, each ear
  written previous, current, next.
- **Topology.** With `preserveTopology` a mesh is one variable-topology submesh, its vertices in corner order.
- **Layout.** A buffer per attribute: position, normal (only when authored), texture coordinate from `st`, and the
  display color as a float4 with alpha 1. One submesh named `submesh`.
- **Materials.** A bound Preview Surface becomes a physically plausible material named after its prim, with Preview
  Surface's defaults. Metallic and roughness are set in place. Other authored inputs are added under their own
  names with a semantic: `diffuseColor` base color, `emissiveColor` emission, `ior` index of refraction,
  `opacity`. An unbound mesh gets a basic material named `material`.
- **Cameras.** Clipping range, focal length and vertical aperture are read, and the aspect is horizontal ÷
  vertical aperture. Focus distance and f-stop are 0.
- **Formats.** USDC and USDZ load exactly as USDA does.

**USD export.**
- **Layer.** A default prim `def Xform "<stem>"` with asset info naming it and kind `component`, holding
  `Scope "Geom"` with the objects and `Scope "Materials"`. The header has Model I/O's `creator`, the up axis, and
  the time codes when the asset has a time range.
- **Objects.** Objects with a transform are Xforms and the rest Scopes. A transform is written as
  `xformOp:transform`, sampled at its key times.
- **Meshes.** A mesh with one submesh is a Mesh with its extent, bound to its material. One with several submeshes
  is an Xform, bound to the last submesh's material, holding a Mesh per submesh. Every submesh's material is
  written.
- **Vertices.** Each Mesh holds the vertices its faces use, or all of them when the submesh keeps its topology.
  Normals are written, and texture coordinates and colors are `vertex` primvars. The vertices come in a hash
  table's order, so `USDExportTests` compares each face's corners rather than indices.
- **Materials.** Preview Surfaces with the diffuse and emissive colors in their own types (`float3` or `color4f`).
  Physically plausible materials add clearcoat, metallic, roughness and any opacity. A texture path becomes a
  UsdUVTexture reading `st`.
- **Crate.** `.usdc` and `.usd` are Crate 0.8.0.
- **USDZ.** `convertToUSDZ` saves the layer as Crate `<stem>.usdc` and packages it. Model I/O can't export `usdz`
  itself.

## Phase 4 behavior the data shows

**Textures of data.**
- **Storage.** Texels are kept from the top left. A texture made with a bottom-left origin turns its rows over, and
  bottom-left data turns the whole image over, all six faces of a cube together.
- **Alpha.** `hasAlphaValues` is true for four eight-bit channels when a texel isn't opaque.
- **Empty.** `MDLTexture()` has no size, channels, encoding or texels.

**Mip levels.** A level is made when asked for with `create`, along with those before it, each half the last,
down to 1. Each texel of a new level is its parent's texel at `row × 4 × width + 2 × column`, counting through the
parent with the new level's `width`. That point-samples even widths and drifts across odd ones. A cube's faces are
made one by one. Only four eight-bit channels are sampled: other layouts get zeros. Making levels of a texture with
a bottom-left origin crashes Model I/O, so none is recorded.

**Image files.** `MDLURLTexture` loads when its size or texels are first read, always as four eight-bit channels.
- **Rows.** It takes the file's rows from the bottom up, so its top-left data starts with the image's last row.
- **Color.** Colors are premultiplied by alpha, rounded. Grey becomes three equal channels.
- **JPEG.** ImageIO and SceneFormats decode JPEG within 3 steps of each other.

**Made textures.** Each makes its texels when first read, so it has no mip levels before. Colors become eight-bit
channels by truncation, and none report alpha. A generated texture whose first read is from the bottom left comes
back unflipped, so the oracle reads from the top left first.
- **Checkerboard.** Only four eight-bit channels; others raise an exception. The square at the top left is
  `color2`, and column `x` of `width` is in square `x × divisions / width`.
- **Swatches.** The top row is the end color, and the row `i` up from the bottom is `(i + 1) / height` of the way.
  Colors interpolate in hue, lightness and saturation, straight through the hues between, with opaque alpha.
- **Color temperatures.** Black below 1000 K, then black-body colors that `TextureTests` matches within 14 steps
  at 1000 K and 5 from 1250 K up, with Planck's law and the CIE 1931 observer.
- **Noise.** The same each time. Scalar noise is white at smoothness 0 and nearly a linear ramp at 1. Model I/O
  doesn't describe its noise, so `TextureTests` compares the description and how smoothness changes it, not
  values.
- **Normal maps.** Below smoothness 0.2, the normal is `normalize(-contrast × ∂h/∂x, -contrast × ∂h/∂y, 1)` from
  central differences halved, at the edges as at the opposite edge, stored as `(n + 1) / 2`, exactly. From grey
  heights that's exact; for color, the channels' mean is within 19 steps. Smoothness from 0.2 makes gradients
  about 8 times larger, from 0.4 about 100 times, and from 0.6 blurs them, steps SceneModel doesn't copy.
- **Sky cubes.** Six faces from top to bottom (+X, -X, +Y, -Y, +Z, -Z), one mip level, `highDynamicRangeCompression`
  of `(1 + 3 × turbidity, 7.499349)` and a `gamma` of 0.298437. With the sun's azimuth at 0, the ±X faces mirror
  each other.

**Materials that name textures.**
- **MTL.** `map_Kd`, `map_Ka`, `map_Ks`, `map_Ns`, `map_d`, `map_bump` or `bump`, and `disp` give their property the
  path as written, as text, over any number. The path is the statement's last word. Each has a sampler that
  repeats in s and t, filters linearly, and has an identity transform. `map_Bump`, `map_Ke`, `map_Pr`, `map_Pm` and
  `norm` aren't read.
- **USD.** An input connected to a `UsdUVTexture` becomes text: the file's absolute path, or empty if the file is
  missing. Its sampler's filter is there only when the shader sets `wrapS` or `wrapT`. Metallic and roughness
  stay in place; others are added under their own names. Inside a USDZ package, the text is
  `<package path>[<member>]`, and `loadTextures` reads the member from the package.
- **`loadTextures`.** Each path that resolves becomes a texture property, its sampler holding an `MDLTexture` with
  no name, four eight-bit channels, premultiplied, rows from the top. Unlike `MDLURLTexture`, the rows aren't
  turned over. A missing file keeps its path.

`TextureTests` and `MaterialTextureTests` compare SceneModel with all of these.

## Phase 5 behavior the data shows

**Matrix arrays.** `MDLMatrix4x4Array` starts with its count of zero matrices and no precision. Setting arrays
of another length is ignored with a log message. Setting floats makes the precision float, and setting doubles
makes it double and keeps doubles. `clear` gives zeros and no precision again.

**Skeletons and joint animation.**
- **New ones.** A new `MDLSkeleton` has a zero matrix for each joint, bind and rest, and no components. A new
  `MDLPackedJointAnimation` has empty arrays of one element per joint, linear and without precision.
- **Bind components.** A new `MDLAnimationBindComponent` has no skeleton, animation or joint paths and a zero bind
  transform. Setting a skeleton doesn't set its joint paths.

**Transform stacks.**
- **Ops.** Rotations are in degrees. An op with no keys holds its initial value. An inverse op applies its matrix's
  inverse. `animatedValueWithName:` returns the op's own animated value.
- **Rotation orders.** `XYZ` (1) to `ZYX` (6) name the axes in the order they turn: `XYZ` is `Rz × Ry × Rx`.
- **Setting.** `setLocalTransform:` replaces the ops with one matrix op named `transform`, keyed at 0.
  `setLocalTransform:forTime:` raises an exception, so it isn't recorded.
- **The stack.** The local transform is the ops' product in order. `matrix` is its value at time 0.

**USD skeletons.**
- **Objects.** A `Skeleton` is an `MDLSkeleton` with its joints as written and its bind and rest transforms in
  double precision. Skeleton roots and skeletons get transform stacks.
- **Animations.** A `SkelAnimation` isn't in the hierarchy. It's an `MDLPackedJointAnimation` in the asset's
  `animations`, named by its prim's path, so its path is that path with underscores. A channel's samples are its
  keys in seconds. A channel with only a default is keyed at 0. Rotations are float quaternions, interpolated
  component by component.
- **Binding.** A skeleton that plays an animation gets a bind component naming it, with an identity bind
  transform; one that plays none gets no bind component. A skinned mesh gets one naming its skeleton, its own or
  an ancestor's, with its `geomBindTransform` or identity.
- **Joint attributes.** `jointIndices` as `uShort` and `jointWeights` as `float` times the element size, five
  included (raw formats `0x50005` and `0xC0005`, which Model I/O doesn't name), each in its own buffer after the
  mesh's other attributes. Constant influences are repeated for each vertex.
- **Ops.** Ops are named without `xformOp:`, such as `translate` or `rotateZYX`.
- **Export.** Skeletons are written as plain Xforms, and joint attributes, bind transforms and animations aren't
  written. Repeated material names are numbered from 0: `material`, `material0`.

`SkeletonTests` compares SceneModel with all of these.

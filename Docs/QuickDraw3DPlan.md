# Plan: a Swift-first QuickDraw 3D for swift-scene

Status: Phases 1 to 3 done, and the renderer gaps closed (2026-12-02); what remains is below.

QuickDraw 3D's object model and rendering semantics, written in Swift, the way `SceneModel` is Model I/O's. The new
`SceneQuickDraw3D` module keeps the API's shape: objects, shared objects with reference counts and edit indices,
shapes, geometries, attribute sets, transforms, styles, shaders, groups, cameras, lights, draw contexts, renderers
and views with their submit loop. It draws through SceneCore's `RenderBackend`, so a model submitted to a view
reaches the screen through the SDL/OpenGL backend, or a recorded frame in tests. A later C ABI provider (Perry's)
exports `Q3…` functions over these types; the Swift API is the engine, not a wrapper around one.

References:
- **Apple's QuickDraw 3D documentation** (ADC reference library, July 2009: `documentation/QuickTime/QD3D` and
  `qa/qd3d`): the API's contract, its defaults and error codes.
- **Quesa** (BSD): the reference implementation. Its math, camera matrices, view state stack, attribute
  precedence and OpenGL renderer are followed where the documentation leaves things open, and its existing port in
  `SceneFormats/ThreeDMF` reads and writes 3DMF.
- **Pomme**: a game-port subset (TriMesh-only 3DMF, Quesa-exact row-vector math, no object system or views).
  It confirms what games depend on: TriMesh groups with per-mesh diffuse colour, transparency and texture, vertex
  normals, UVs and colours, and math that matches bit for bit.

## Conventions

- **Row vectors.** `p' = p · M`, as QuickDraw 3D and Quesa compute it. `Q3Matrix4x4` stores `value[row][column]`;
  `Multiply(a, b)` is `a · b`, applying `a` first. Points divide by `w` unless it is 0 or 1. Rotations follow
  `Q3Matrix4x4_SetRotate_X` (m11 = c, m12 = s, m21 = −s, m22 = c), and `SetRotate_XYZ` is `Rx · Ry · Rz`.
  `Normalize` divides by `length + kQ3MinFloat`. `Invert` is Gauss–Jordan with full pivoting, with a fast path for affine matrices.
- **Engine bridge.** A row-vector matrix's elements read column-major are the column-vector `Matrix4x4`
  (`Matrix4x4(quickDraw3D:)`), so the renderer hands SceneCore the transposes without reordering.
- **Errors.** API failures throw `Q3Error`, whose cases carry QuickDraw 3D's error codes. Error and warning
  callbacks are out of this milestone.
- **Foundation.** The module imports nothing beyond the package's engine modules, so it runs where they do.

## Phase 1: objects, geometry, attributes, transforms, styles, groups

- **Object system.** `Q3Object` (type, elements), `Q3SharedObject` (reference count, edit index), `Q3Shape` (its
  set), and the class tree's leaf types each with QuickDraw 3D's four-character type. Swift's ARC owns memory; the
  QuickDraw 3D reference count is the API's own, as `Q3Shared_GetReferenceCount` reports it, and the C provider
  keeps an object alive while it is above zero.
- **Math.** Points, vectors, colours, parameters, bounding boxes and spheres, `Q3Matrix3x3` and `Q3Matrix4x4` and
  quaternions, with the `Q3…` functions' semantics.
- **Attributes.** `Q3AttributeSet` with the built-in attributes (surface and shading UV, normal, ambient
  coefficient, diffuse, specular, specular control, transparency, surface tangent, highlight state, surface shader,
  and Quesa's emissive colour and metallic) and `inherit`: the child's values win, the parent's fill the gaps.
- **Geometry.** Box, Cone, Cylinder, Disk, Ellipse, Ellipsoid, General Polygon, Line, Marker, Mesh, NURB Curve,
  NURB Patch, Pixmap Marker, Point, Polygon, Polyhedron, PolyLine, Torus, Triangle, TriGrid and TriMesh, each with its data
  struct as `TQ3…Data` lays it out, an attribute set, and per-part attribute sets. Each decomposes to triangles,
  lines or points the way Quesa's `cacheNew` does, under the subdivision style; quadrics and NURBS reuse
  SceneGraph's tessellators.
- **Transforms.** Matrix, Scale, Translate, Rotate, Rotate About Point, Rotate About Axis, Quaternion and Reset.
- **Styles.** Backfacing, Interpolation, Fill, Highlight, Subdivision, Orientation, Cast and Receive Shadows,
  Pick ID and Parts, Antialias and Fog.
- **Shaders.** Phong, Lambert, NULL and Nondirectional illumination; texture shaders over pixmap textures, with UV
  boundaries and UV transform.
- **Groups.** Group, Display Group (state flags, bounding box), Ordered Display Group (kept in QuickDraw 3D's type
  order), Light Group and Info Group, with positions; and the Push and Pop state operators.

## Phase 2: 3DMF

`Q3Metafile` reads `Q3Object`s from and writes them to `Metafile3D` through the existing codec: every Phase 1 type,
in binary (either byte order) or text. `Metafile3D`'s payload reader is `package` so this module parses with it, and
`BinaryMetafileData` has a `package` initializer for the bytes a payload writer makes; the payload writer produces
either encoding. Reading and writing a file gives back the same objects, and every Quesa sample model reads, writes
back as the same object types and draws.

Not carried: view hints, surface tangents in attribute sets, custom elements, and mipmap
levels past the first (Quesa reads only that one). Quesa neither reads nor writes polyhedra, so a polyhedron is
`TQ3PolyhedronData`'s fields in order, with its vertex, triangle and edge sets as vertex, face and geometry attribute
set lists. TriMesh attribute arrays are written without use arrays, their unused values written all the same.

## Phase 3: views and the interactive renderer

- **View.** Camera, light group, renderer, draw context and default attribute set. `startRendering`,
  `endRendering` (with retraversal), `submit`, push and pop, and `Q3View_NewWithDefaults`'s camera and lights.
  View state is a stack of value-type snapshots, as Quesa's stack items are; geometry attribute sets apply per
  geometry, and face and vertex attributes over those.
- **Cameras.** Orthographic, View Plane and View Angle Aspect, with placement, range and viewport, giving Quesa's
  world-to-view and view-to-frustum matrices (frustum z from 0 at hither to −1 at yon), converted to OpenGL's clip
  space as Quesa's OpenGL renderer converts them.
- **Lights.** Ambient, Directional, Point and Spot with their data (on, brightness, colour), attenuation and
  fall-off, in world space and unaffected by local transforms.
- **Draw contexts.** A draw context wraps any `RenderBackend` and its target: the SDL window, or the headless
  backend for tests. Clear method and colour, pane and double buffering are kept.
- **Renderers.** The interactive renderer encodes each decomposed geometry as `DrawCall`s with the material its
  attributes, illumination shader and styles make; the generic renderer draws nothing. Unlit until an illumination
  shader is submitted, as QuickDraw 3D is.

## Oracle

QuickDraw 3D itself no longer runs, so Quesa stands in for it:
- **Math.** `SDK/Extras/Math Test/QD3D_1.6.txt` is real QuickDraw 3D 1.6 output for the vector, matrix, quaternion
  and bounding-box functions; tests check the same inputs.
- **Models.** Quesa's `SDK/Models/Test` 3DMF files read, write back and render.
- **Camera and state.** Matrices and state values are checked against values worked from Quesa's sources.

## Gaps in the renderer

Closed since: light attenuation and spot fall-off follow Quesa's OpenGL renderer (1 ÷ (c + l·d + q·d²), and
none, linear, exponential, cosine or smooth cubic between the hot angle and the cut-off); markers and pixmap
markers draw their images on top of the scene, pixel for pixel, their top-left corners offset from where their
locations fall; NURB patch trim loops cut the patch, read and written as 3DMF's `TrimLoop` and `NURBCurve2D`; and
fog fades surfaces by distance through a fragment shader modifier, in linear, exponential and exponential-squared
modes.

- Quesa never applies trim loops, and Apple's documentation doesn't say which side is kept: the patch keeps what
  lies left of each loop (counter-clockwise loops keep their inside, clockwise ones cut holes), and all of it but
  the holes when no loop runs counter-clockwise.
- Alpha fog draws none, as in Quesa. Anti-aliasing, cast and receive shadows and pick styles are kept in the view
  state but don't change drawing.

## Not in this milestone

Picking, custom classes, error and warning callbacks, shadows, storage objects beyond memory, the wireframe and
cartoon renderers, and the C ABI.

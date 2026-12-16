# Plan: a Swift-first QuickDraw 3D for swift-scene

Status: Phases 1 to 7 done, the renderer gaps closed, and the wireframe renderer, view hints and custom attributes added; the C ABI begun, its system, Error Manager, math, object, group, storage and file functions done, then its sets and attributes, geometry, transforms, styles, shaders and textures, then its cameras, lights, draw contexts, renderers, views and picks (2026-12-02); then the rest of it, controllers and trackers, plug-in renderers and their draw regions, Unix storage, the name, URL and wire elements, compressed pixmap textures and 1.5's registration (2026-12-15). What isn't planned is below.

QuickDraw 3D's object model and rendering semantics, written in Swift, the way `SceneModel` is Model I/O's. The new
`SceneQuickDraw3D` module keeps the API's shape: objects, shared objects with reference counts and edit indices,
shapes, geometries, attribute sets, transforms, styles, shaders, groups, cameras, lights, draw contexts, renderers
and views with their submit loop. It draws through SceneCore's `RenderBackend`, so a model submitted to a view
reaches the screen through the SDL/OpenGL backend, or a recorded frame in tests. Its C ABI, `libQuickDraw3D`,
exports QuickDraw 3D 1.6's `Q3…` functions over these types, for classic programs rebuilt for Linux and for Perry;
the Swift API is the engine, not a wrapper around one.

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
- **Errors.** API failures throw `Q3Error`, whose cases carry QuickDraw 3D's error codes; warnings and notices,
  which don't fail a call, are posted to the Error Manager (Phase 5).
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

Not carried: surface tangents in attribute sets, custom elements of types not registered (Phase 7), and mipmap
levels past the first (Quesa reads only that one). Quesa neither reads nor writes polyhedra, so a polyhedron is
`TQ3PolyhedronData`'s fields in order, with its vertex, triangle and edge sets as vertex, face and geometry attribute
set lists. TriMesh attribute arrays are written without use arrays, their unused values written all the same.
A mesh's edge attribute sets are a `MeshEdges` child, its vertex pairs with an attribute set after it for each, as
`MeshCorners` carries corners; one whose sets come as a list is read too.

## Phase 3: views and the interactive renderer

- **View.** Camera, light group, renderer, draw context and default attribute set. `startRendering`,
  `endRendering` (with retraversal), `submit`, push and pop, bounding box and sphere loops, and
  `Q3View_NewWithDefaults`'s camera and lights.
  View state is a stack of value-type snapshots, as Quesa's stack items are; geometry attribute sets apply per
  geometry, and face and vertex attributes over those.
- **Cameras.** Orthographic, View Plane and View Angle Aspect, with placement, range and viewport, giving Quesa's
  world-to-view and view-to-frustum matrices (frustum z from 0 at hither to −1 at yon), converted to OpenGL's clip
  space as Quesa's OpenGL renderer converts them.
- **Lights.** Ambient, Directional, Point and Spot with their data (on, brightness, colour), attenuation and
  fall-off, in world space and unaffected by local transforms.
- **Draw contexts.** A draw context wraps any `RenderBackend` and its target: the SDL window, or the headless
  backend for tests. Clear method and colour, pane and pane state, and double buffering are kept. A pixmap draw
  context draws each frame with a snapshot backend into an image the pane's size, and writes it into a pixmap in its
  owner's memory, in any of QuickDraw 3D's pixel types and byte orders. Every draw context's target is in the
  display color space: colours, textures and the clear colour are drawn as they are, with no gamma, as QuickDraw 3D
  draws them, where SceneKit's are linear and written as sRGB.
- **Renderers.** The interactive renderer encodes each decomposed geometry as `DrawCall`s with the material its
  attributes, illumination shader and styles make; the generic renderer draws nothing. Unlit until an illumination
  shader is submitted, as QuickDraw 3D is.

## Oracle

QuickDraw 3D itself no longer runs, so Quesa stands in for it:
- **Math.** `SDK/Extras/Math Test/QD3D_1.6.txt` is real QuickDraw 3D 1.6 output for the vector, matrix, quaternion
  and bounding-box functions; tests check the same inputs.
- **Models.** Quesa's `SDK/Models/Test` 3DMF files read, write back and render, and so do the models in Apple's
  QuickDraw 3D sample code from the July 2009 ADC Reference Library, but for the DistanceProxyGroup plug-in's,
  which hold everything in a group of the plug-in's own class.
- **Documentation.** The ADC Reference Library's QuickDraw 3D and 3D Metafile references, and its sample code:
  MarkerPick's marker, for one, is picked in the tests.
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
- Alpha fog draws none, as in Quesa.
- **Anti-aliasing.** The anti-alias style has the frame drawn with 2, 4 or 8 samples a pixel by its quality, the most
  any asks for. Its mode says whether lines, points and surfaces drawn as their edges are smoothed, or filled surfaces,
  or both; what doesn't ask isn't, but on OpenGL ES and with Apple's software renderer, which can't leave a draw out.
  Markers never are, with the same exceptions. A frame in which nothing asks is drawn as the draw context draws: a
  pixmap's with one sample, a window's with those it was opened with, which the style can't add to.
- **Texture filter.** `Q3InteractiveRenderer_SetRAVETextureFilter` filters as Quesa does: `kQATextureFilter_Fast` takes
  the nearest pixel, `_Mid` blends those of the nearest mipmap, and `_Best` blends between mipmaps too. The renderer
  starts with the best, where Quesa's starts in the middle.

**Constructive solid geometry** is drawn by the interactive renderer, where Quesa keeps its settings and draws none.
Apple's drew it only with Apple's accelerator; here an equation and geometries with IDs are asking enough.

- Filled geometries with a solid geometry ID, A to E, of their own or passed down by a group or the view, are cut to
  what `Q3InteractiveRenderer_SetCSGEquation`'s equation makes of them. Its 32 bits are Apple's table: the bit at
  A + 2B + 4C + 8D + 16E says whether the points inside just those solids are solid. Any equation draws, not only
  those with names. With 0, where a renderer starts, or no ID, a geometry is drawn as any other is.
- Apple's documentation doesn't say what becomes of solids that share an ID, or that aren't closed. Here those that
  share one are a single solid, inside wherever any of them is, and geometries that don't close by themselves, such as
  a cylinder and its disks, are closed together. What's never closed has no certain inside.
- A cut's sides are the surface of the solid that made them, with its colours and texture, turned to face out of what's
  left. Cut geometry is drawn as other geometry is, so it's lit, seen through, smoothed, fogged and shadowed the same.
- `Q3SolidCutter` does it by splitting triangles on the processor at the end of a pass, so it draws with any render
  backend, and again only when a solid, its place or the equation changes. Picking takes the solids whole.

**Old graphics hardware.** The C library draws with the first there is of OpenGL 3.3, OpenGL ES 3.0 and OpenGL ES 2.0,
or the one `QUICKDRAW3D_OPENGL` names (`3.3`, `es3` or `es2`). On OpenGL ES 2.0 it draws with SceneGL's simple shading.

- It's made for ATI's R300, such as an iBook G4's, where Mesa allows a fragment program 64 arithmetic instructions, a
  vertex program 256, and neither a branch, and draws black what's over. Each kind of draw has its own short program.
- Lights are worked out at the vertices, so a highlight on large triangles is coarser than full shading's. There are up
  to eight, and fewer when several are spots. Fog is worked out at each pixel, in the same three modes.
- There are no shadows or anti-aliasing, and depth has 16 bits.
- It hasn't been run on an R300, nor on a big-endian machine. The instruction counts are estimates.

**Shadows** are the engine's shadow maps: the first eight directional and spot lights that cast shadows draw them, not
on OpenGL ES 2.0, and point lights draw none.

- They're off until asked for, though the default view's light and a metafile's lights cast them. Apple's
  documentation has the interactive renderer draw them only with Apple's accelerator, and Quesa's has a property for
  them that starts off. `Q3InteractiveRenderer.drawsShadows` turns them on in Swift; in C,
  `Q3InteractiveRenderer_SetPreferences` does, with `kQAVendor_Apple` and any of its engines but the software one.
  `kQAVendor_BestChoice` doesn't, as it left the choice to the machine.
- The receive shadows style says what they fall on, and Quesa's cast shadows style what casts them. Points, lines,
  markers and what's seen through cast none, as in Quesa.
- A display group left out for being out of view still casts its shadows into it.

## Phase 4: picking

- **Picks.** Window point, window rectangle and world ray picks, with Apple's pick data: sorting near to far or far
  to near, the details to report and how many hits to keep. `startPicking` and `endPicking` run a picking loop as
  rendering's runs; hits add to a pick's list until `emptyHitList`, holding references to their objects.
- **Hits.** As the "Pick Objects" chapter's tables have them: a window point is in a triangle's projection, within
  the edge tolerance of a line's or the vertex tolerance of a point's, in pixels, and on a set pixel of a marker's
  image; a rectangle crosses or holds a projection, or covers a set pixel; a world ray meets a triangle, or passes
  within the tolerances, in world units, of a line or a point. Each geometry is hit at most once, nearest first.
- **Details.** The pick ID style, the path of group positions, the object, its local-to-world matrix and, for
  window points and world rays, the world point, the distance from the camera (or from the hither plane for an
  orthographic camera, or the ray's origin), the normal and UV of a surface, and Quesa's TriMesh face and
  barycentric coordinates. Window point picks are sorted by the distance along the ray, so a point or a line sorts
  where the ray passes it, as Apple's figures show. Display groups without `isPicked` are left out.
- **Mesh parts.** With the pick parts style asking for faces, edges or vertices, a mesh is hit only by those
  parts: `Q3MeshFacePart`, `Q3MeshEdgePart` and `Q3MeshVertexPart`, shape parts that hold their mesh, reported as
  the `shapePart` detail, and their kind as `pickPart`. Faces are hit as the mesh triangulates them, edges within
  the edge tolerance and vertices within the vertex tolerance. A window point or a ray hits the nearest part; where
  parts are about as near, or one lies on the nearest, vertices win over edges and edges over faces, the order
  Apple's chapter gives. A rectangle hits each part in or across it. Quesa never made mesh parts, so Apple's
  documentation is the only reference.
- **Mesh components.** A mesh's `edges`, each once, and its `components`, as Apple defines them: vertices joined by
  unbroken paths of edges, with their edges and faces, a vertex on no edge being one of its own. A part's
  `component`, a component's bounding box, and whether a component or the whole mesh is orientable, its faces
  turnable so that every shared edge runs opposite ways in the two. They are worked out from the mesh as it is, so
  `Q3Mesh_DelayUpdates` has nothing to delay.
- **Mesh editing.** A vertex or face added, a vertex deleted with the faces it's in, a face deleted leaving its
  vertices, a face made a hole in another and a hole made a face, as Apple's "Creating and Editing Meshes" gives
  them; each renumbers the parts after it, and corners and edges' attribute sets follow their vertices and faces.
  A corner's set is shared by the faces given the same set at a vertex. A face's plane is fitted to its outline by
  Newell's method, as ax + by + cz + d = 0 with a unit normal. `topology` works out once what meets what: the faces
  along each edge (an edge on fewer than two is on the boundary), the faces and edges at each vertex, and the
  components. Iterators that Apple orders counterclockwise around a vertex or face run in the mesh's order.
- **The hither plane.** Window picks test only what lies beyond the hither plane, as only that is drawn: lines and
  polygons reaching behind it are cut where they cross it, and points behind it are missed.

## Phase 5: the Error Manager

- **Codes.** `Q3Error`, `Q3Warning` and `Q3Notice` carry every code and description of Quesa's QuesaErrors.h, but
  for the seven QuickDraw 3D never used.
- **The manager.** `Q3ErrorManager`, as Apple's "Error Manager" chapter has it: for errors, warnings and notices,
  the first code posted since the last clearing and the latest, handlers told both at each post (closures, which
  capture what the C API's reference carried), `error()`, `warning()` and `notice()` to report them, and
  `isFatal`, true for an internal error or no recovery, or after an error posted as fatal. What was reported is
  cleared at the start of the next call, which the C ABI marks with `bottleneck()`, as Quesa's
  `E3System_Bottleneck` does. A platform's own error codes, an `OSErr` on the Mac, are kept the same way beside
  the error that carries them (`post(platformError:as:)`, `platformError()`), for `Q3MacintoshError_Get`. The state
  is the process's, behind a mutex.
- **What posts.** Calls in Swift throw their errors; the C ABI posts what they throw. Warnings are posted
  where Quesa posts them: a number that isn't finite read from a 3DMF file, read as 1 (by SceneFormats' reader, for
  its own 3DMF decoder too); a TriMesh edge naming a triangle the mesh hasn't, let go by `Q3TriMeshData.validated()`,
  which, as `Q3TriMesh_New` does, fails on a triangle or edge naming a point it hasn't; and, in debug builds, the
  inverse of a quaternion that isn't of unit length.
- **Not carried.** Quesa's other warnings are for what this module doesn't have: plug-in registration, platform file storage,
  the OpenGL renderer's shaders, unsupported subdivision (screen space subdivision is supported here).

## Phase 6: storage and file objects

- **Storage.** `Q3Storage`, read and written by offset, opened and closed by the file using it. `Q3MemoryStorage`
  holds bytes, growing as it's written, or as far as a fixed buffer's capacity, as Quesa's storage over a caller's
  buffer does; reading at its end fails, as in Quesa, and opening it for writing starts it empty. `Q3PathStorage`
  is Quesa's storage of a file named by its path, opened for reading or made afresh for writing through the C
  library; its path changes, and it's copied, only while it's closed.
- **Files.** `Q3File`, as Apple's "File Objects" chapter and Quesa's E3IO have it: a storage, set while closed;
  `openRead`, which reports the file's mode (normal, stream or database, and text); `nextObjectType`,
  `isNextObject(ofType:)`, `readObject`, `skipObject` and `isEndOfFile`; the version; `close` and `cancel`.
  Objects are read as `Q3Metafile` reads them. Reading objects in groups, a group comes empty, with its state, and
  its contents follow one by one, up to a `Q3EndGroup`, while the read group state reports being inside it. The
  file is parsed whole when it opens rather than as it's read.
- **Unknown objects.** An object the reader doesn't make is read as `Q3UnknownBinary` (its type code or custom
  class name, its data and byte order) or `Q3UnknownText` (its class name and values), with the dirty flag, and is
  written back as it was read: a binary one to a binary file of its byte order, a text one to a text file. Inside
  groups, and through `Q3Metafile.read`, they're still left out.
- **Strings.** `Q3CString`, a shared object of the `Q3String` class, as Apple's "String Objects" chapter gives it,
  holding text read as UTF-8. An info group holds string objects and nothing else, as in 1.6; its `strings` are
  theirs. A file's top-level `CString` is read as one, and one is written back as a `CString`.
- **Writing.** `openWrite` and a view's writing loop, `startWriting` and `endWriting`: a shared object submitted is
  written whole, a group with its contents, and the loop's end writes every object written so far to the storage.
  Binary files are written in the machine's byte order, or the other with the swap mode, as Quesa writes them, or
  in text; stream and database files aren't written, as Quesa doesn't write them.
- **Not carried.** Macintosh, Windows, Unix `FILE` and handle storage, which belong to the C provider; Quesa's
  external references, idle methods and end-of-container and end-of-data tests, which serve custom readers.

## View hints

`Q3ViewHints`, as Apple's "File Objects" chapter and Quesa's E3IOData have them: a renderer, camera, light group and
attribute set, each held by reference; the image's dimensions and a mask, each with a state saying whether it's
given; and the clear image method and colour. Made with no view, it holds the interactive renderer and nothing
else; made from a view, it takes the view's renderer, camera, lights and default attributes, and its draw context's
clearing. Nothing applies them to a view: an application reads them from a file
and uses what it likes.

3DMF carries them as Quesa does: the camera, the lights (written loose, read loose or in a light group), the
attribute set, an `ImageClearColor` when clearing with a colour, and `ImageDimensions` when they're given. Quesa
neither writes nor reads the renderer or the mask, so neither travels: a view hints object read holds the
interactive renderer.

## Phase 7: custom classes

- **The class tree.** `Q3ObjectHierarchy`, as Apple's "QuickDraw 3D Objects" chapter and Quesa's E3ClassTree have it:
  every class's type, name and parent, QuickDraw 3D's own named as Quesa names them; a type's name and a name's
  type, whether either is registered, a type's hierarchy and the classes derived directly from it. The tree is the
  process's, behind a mutex.
- **Custom classes.** A Swift subclass declares its own type at the end of its `typeHierarchy` and is registered
  with a name and a way to make one (`Q3XObjectHierarchy_RegisterClass`), below a parent that's in the tree; a type
  or name is registered once. `newObject(ofType:)` makes one, and a custom class nothing derives from can be taken
  out again. QuickDraw 3D's classes can be neither made through the tree nor taken out.
- **Custom elements.** A value type conforming to `Q3CustomElement`, registered as `Q3XElementClass_Register`
  registers one, which gives it a type of its own below `Element`. `Q3Set`, the base of `Q3AttributeSet`, holds one
  element of each type (`Q3Set_Add`, `_Get`, `_Contains`, `_Clear`, `_Empty` and the types in order), and a shape
  holds them in its set (`Q3Shape_AddElement` and its kin), which it makes when it has none. Copies of sets and
  shapes copy their elements, each as it says (`duplicate()`); inheriting attributes keeps the child's elements
  that aren't attributes, and an attribute passes down when it says so (`passesDown`). An element type can also be
  registered by its name alone, for elements whose kind is known only when the program runs; a metafile leaves out
  an element that says it isn't written. A class can be registered the same way, below a class in the tree, with a
  closure that reads its objects; its objects answer its type as their leaf type. Custom data reads and writes
  every width of number QuickDraw 3D's primitives have, and objects inside its own (`subObject`,
  `readSubObject()`).
- **3DMF.** A custom element is carried by its name, as a child of its attribute set, or of its shape for a shape's
  set, with the data it writes through `Q3MetafileWriter` and reads through `Q3MetafileReader` (`Q3Uns32_Write`,
  `Q3String_Read` and their kin). A custom class conforming to `Q3MetafileCodable` is read and written the same
  way, with its shape's name and elements. Objects and elements of names not registered are still left out, or
  read as unknown objects by a file object.
- **Custom attributes.** A custom element conforming to `Q3CustomAttribute`, which registering puts below
  `Attribute` ('eatt'), as `Q3XAttributeClass_Register` does. Its inherit method says whether it passes down
  (true unless the type says otherwise), and its copy-inherit method makes the copy that does (itself unless the
  type says otherwise). Inheriting a set (`Q3AttributeSet_Inherit`) passes each attribute that inherits, from the
  parent or the child, as its inherited copy, the child's winning; one that doesn't inherit stays behind, even the
  child's, as in Quesa. Submitting a set to a view does the same into the view's attribute state, which the push
  and pop stack keeps; `Q3AttributeState.custom(_:)` reads one back, as `Q3View_GetAttributeState` does. 3DMF
  carries them as it carries any custom element.
- **Not carried.** The default and is-default methods of custom attributes, which serve only the C provider's
  attribute set copies, and the method tables, instance data and element sizes of the C API, which belong to the C
  provider.

## The wireframe renderer

`Q3WireFrameRenderer`, made by `Q3Renderer.new(ofType: .wireFrameRenderer)`, as Apple's "Renderer Objects" chapter
describes it: it draws with lines, and ignores lights and the illumination shaders. It draws what the interactive
renderer draws, through the same backend, but unlit, in the geometries' colours, and with surfaces drawn as the
edges of the triangles they're split into, as the edges fill style draws them; the points fill style still draws
points. Quesa has no wireframe renderer, so Apple's documentation is the only reference.

## The C ABI

`libQuickDraw3D`: QuickDraw 3D 1.6's C API, for programs written against Apple's headers. First, classic Mac games
rebuilt for Linux; then Perry, which calls it directly. Tools/quickdraw3d-abi holds the scripts that make and check it.

- **Headers.** `Sources/CQuickDraw3D/include` under Apple's names (`QD3D.h`, `QD3DMath.h` and the rest), made from
  Quesa's BSD headers by `generate-headers.py`, with Quesa's extensions taken out
  (`QUESA_ALLOW_QD3D_EXTENSIONS=0`), and by name the 36 functions Quesa added without that switch, none of which
  Apple's `QuickDraw3DLib` exports. They add the classic Mac API Quesa lacks, from Apple's documentation:
  `Q3MacDrawContext_*`, handle, Macintosh and `FSSpec` storage, `Q3MacintoshError_Get`, `Q3XMacintoshError_Post` and
  the renderer dialog's `TQ3DialogAnchor`. They give Apple's names for the constants Quesa renamed
  (`kQ3PickDetailMaskPart`, `kQ3CSGEquationnAaBorCanD`, `kQAVendor_Mentor`) and 1.6's `kQ3AttributeTypeNumTypes`,
  12, where Quesa counts its own attributes too. Its Mac types are Apple's when their headers come first, `MacTypes.h`'s on
  Apple platforms, or declared; an includer that declares its own, as Perry does, defines `QD3D_HAS_MAC_TYPES`.
  Apple's 32-bit `long`s are `TQ3Int32` and `TQ3Uns32`. `TQ3MacOSDialogEventHandler`'s signature, which the
  documentation doesn't give, is assumed to be `TQ3Boolean (*)(const EventRecord *)`. One header isn't 1.6's:
  `QD3DHost.h`, whose functions are how a program's own Toolbox gives Mac draw contexts its windows' and ports'
  pixels (`Q3Host_SetPortMethods`), and the Viewer its events, cursors, menus and clipboard
  (`Q3Host_SetViewerMethods`). `check-headers.sh` compiles them as GNU C89, C99, C++98 and C++17 with every
  warning an error.
- **Every function exported.** All 1,211 functions the headers declare, every one implemented. `generate-abi.py`
  writes `symbols.txt` and the Mach-O and ELF export lists, and stops at a function `SceneQuickDraw3DABI` doesn't
  implement.
- **Implemented.** `SceneQuickDraw3DABI`, one `@c @implementation` per function, which the compiler checks against
  its declaration in the header: the system functions (`Q3Initialize` counted, as Quesa counts it; version 1.6,
  release `0x01608000`), the Error Manager's, and all 133 math functions; objects, the class tree and whether a
  metafile can hold an object, shared objects and their edit tracking, shapes' sets and state operators; groups, display, ordered display, I/O proxy display, light and info groups, and every way of walking their
  positions; storage and memory storage; file objects, opened, read object by object and closed, the unknown
  objects and view hints they read, and C string objects; sets and
  attribute sets, with every built-in attribute, and custom elements and attributes a C program registers, in sets
  and shapes, with the attribute set access a renderer uses; geometries' attribute sets, and points, lines, polylines,
  triangles, polygons, ellipses, TriMeshes, boxes, disks, ellipsoids, cones, cylinders, tori, general polygons,
  polyhedra, trigrids, NURB curves and patches, bitmap markers with the bitmap functions, and pixmap markers,
  retained and immediate; meshes, edited a part at a time and walked with every iterator;
  every transform and every style 1.6 has;
  the color utilities; shaders' UV transforms and boundaries, illumination and texture shaders; mipmap and pixmap textures; orthographic, view
  plane and view angle cameras; ambient, directional, point and spot lights; draw contexts, pixmap draw
  contexts and Mac draw contexts, and the validation flags a renderer reads of them; renderers by type and their nicknames, with the interactive renderer's settings; extensions' shared library
  registration; and classes a C program registers, its objects' private data, and the primitives their read and
  write methods read and write 3DMF with (`Q3Uns32_Read` and its kin), with the objects written inside them, an
  idle method while a file is read, and the objects marked as external references; views, their rendering, bounding and
  picking loops, and the matrices and styles of their state; and window point, window rectangle and world ray
  picks, their hit lists and every detail 1.6 has, and shape and mesh parts. Each but the Error Manager's `_Get` and `_Post`
  starts by clearing what was last reported, and a function given an object of the wrong class posts
  `kQ3ErrorInvalidObjectType` and fails.
- **Controllers and trackers.** `QD3DController.h`, which Quesa hasn't, is written from Apple's reference. A controller is
  never freed: decommissioned, it leaves the list and does nothing, so a stale reference is harmless. The list's and
  each tracker's serial numbers say what has changed. Until it's given a tracker, a controller moves the cursor
  tracker, whose position is kept but moves no cursor: that's the program's to do.
- **Plug-in renderers.** A class registered below `kQ3SharedTypeRenderer` draws a view's frames through its own methods,
  in passes. Before each submit it's sent the state it has update methods for, and only what has changed. With push and
  pop methods it keeps its own stack; without, what a pop puts back is sent again. A geometry it has no method for
  comes as TriMeshes if it takes those, or else as triangles, lines and points; meshes always come so. A failed method
  fails the view's call with the error it posted.
- **Draw regions.** A plug-in draws into its draw context's one region. A double buffered context's region is a buffer in
  the machine's byte order, copied to the pixmap or window at the frame's end; a single buffered one's is the pixmap
  itself. `Q3XDrawRegion_GetClipRegion` and `_GetGDHandle` fail with `kQ3ErrorUnsupportedFunctionality`, having no
  QuickDraw to ask. A curve is subdivided for the pane's height in pixels, in a window too.
- **Custom elements.** Names, URLs and QuickTime wiring are kept on shapes and sets. Apple doesn't document how they're
  written in a metafile, so the form used is this library's, and files Apple's made may not give theirs back.
- **Compressed pixmap textures.** Uncompressed, JPEG and PNG images are drawn. One QuickTime compressed another way keeps
  its data and is drawn white. `Q3CompressedPixmapTexture_CompressImage` fails with
  `kQ3ErrorUnsupportedFunctionality`, as there's no QuickTime to compress with.
- **Checked with Apple's plug-ins.** The SDK's Sample Renderer (C) and Simple Renderer (C++) build against the library
  with stand-ins for the few QuickDraw calls they make, and draw. Apple's code isn't in this repository.
- **Objects.** A handle is the engine object's address. It holds a Swift reference for each QuickDraw 3D reference
  the program holds: a function that hands out an object with a reference retains it, and `Q3Object_Dispose` gives
  up the engine's reference and the Swift one. A group position names its object's place, not its index, so it
  stays valid as others are added and removed, as Bugdom keeps a light's position to remove it later. A memory
  storage made over the program's buffer uses it in place without copying, and `Q3MemoryStorage_GetBuffer` gives
  out the storage's own buffer to change in place, as Bugdom's textures do. A mipmap texture reads its image from
  its storage whenever the storage changes, and `Q3MipmapTexture_GetMipmap` gives out that storage, so a program
  that writes into it changes the texture, as Bugdom's terrain does. Pixmap textures and pixmap markers hold their
  storage the same way; one read from a file, with bytes of its own, gives out a memory storage over them the
  first time it's asked, and reads from that after. A copy holds a copy of the image, not the storage.
- **Macintosh storage.** Away from the Mac OS there's no Memory Manager or File Manager, so 1.6's Mac storage
  stands on what a port has instead. A handle storage, a memory storage below `kQ3MemoryStorageTypeHandle`, uses
  the handle's block in place as a buffer of `validSize` bytes, which it can't grow; without a handle, or with an
  empty one, it keeps a buffer of its own that grows, and gives it out in a handle of its own. A Macintosh storage
  takes the file reference number for the descriptor of a file the program has open, and reads and writes it by
  offset. An `FSSpec` storage leaves the volume and directory aside and takes the name for a path, a Mac OS
  partial path's colons as slashes, opening the file itself as the file object opens it.
- **Mesh parts.** A mesh's vertices, faces, contours, edges and components have handles that last while the mesh
  changes around them, as 1.6's do, where the engine names parts by index. Each mesh a program edits or walks keeps
  a table of the handles it has given out, an object for each part holding its index, renumbered with each edit; a
  handle is the object's address, so a part found two ways is the same handle. An edge is named by its two
  vertices and a component by its first vertex. A deleted part's handle stays valid memory for the mesh's life:
  functions given one fail with `kQ3ErrorInvalidParameter`, as for another mesh's part, and deleting it again
  does nothing, as in Quesa. An iterator holds the handle it walks and how far it has got, and works the parts out
  again at each step from a snapshot of the mesh's topology kept until the mesh changes. A picked mesh part gives
  the same handles.
- **Data.** `New` and `SetData` keep nothing of the program's structs but references to the attribute sets and
  shaders in them. `GetData` allocates the arrays it gives out, with a reference to each attribute set and surface
  shader in them, and `EmptyData` frees them, gives up the references and zeroes the struct, as Quesa's do. A
  TriMesh's empty bounding box is measured from its points. A box's face sets and a trigrid's facet sets come as
  an array, or NULL when it has none; a marker keeps a copy of its bitmap, and hands out copies the program frees
  with `Q3Bitmap_Empty`. A NULL struct given to a box's or a quadric's `New` is refused, as 1.6 makes no default
  geometry. An immediate-mode `Submit` makes the object for the one call and disposes of it after;
  `Q3Attribute_Submit` submits an attribute set of one.
- **Views.** A view is set up as a game sets it up, from a draw context, a camera, a light group and a renderer,
  each held with a reference and handed out with another. A draw context keeps its pane apart from its pane state,
  as QuickDraw 3D does: setting the pane draws into it only once the state is on, and until then
  `Q3DrawContext_GetPane` gives the whole target. A pixmap draw context draws into the program's pixmap, in place:
  each frame is drawn with SceneSDL's offscreen OpenGL, read back, and written into the pane in the pixmap's own
  pixel type and byte order; with no clear, it's laid over what was there. Its OpenGL context, in a hidden window,
  is made for the first frame, starting SDL's video if the program hasn't, and goes at the last `Q3Exit`; the
  program's own OpenGL context is made current again after each frame. With no display, `Q3View_EndRendering`
  posts `kQ3ErrorBadDrawContext`. A pixel type 1.6 doesn't have is refused. A Mac draw context draws the same
  way into its window's or port's pixels, which the program's Toolbox gives through the methods it registers with
  `Q3Host_SetPortMethods`, asked for at each frame's start, so a window may move or resize between frames; the
  Toolbox's `drawn` method is told the pane after each frame, to put it on screen. Without those methods, or when
  they give no pixels, `Q3View_StartRendering` posts `kQ3ErrorBadDrawContext`. QuickDraw GX is refused as the 2D
  library, so there is never a GX view port to give back, and the graphics port is given back only while
  QuickDraw is the library, though it's kept whatever the library. A draw context keeps a mask, a copy of the program's bitmap, and a
  pixmap or Mac draw context draws only the pixels whose bits are set while its mask state is on;
  `Q3DrawContext_GetData` gives the mask's image as the context's own, as Quesa does. The interactive renderer's settings (CSG equation, RAVE vendor and engine, double
  buffer bypass, context hints and texture filter) are kept on every renderer, as Quesa keeps them, and the equation,
  the vendor and engine, and the texture filter change what the interactive renderer draws, as "Gaps in the renderer"
  says; a renderer's configuration data is kept as the program set it and given back, for its
  settings to return the next time it runs; there are no RAVE draw contexts, so `Q3InteractiveRenderer_GetRAVEDrawContexts` gives none. The view's state, its matrices and styles, is read only
  while a model is submitted, and outside that fails without posting an error, as Quesa's does. A bounding sphere
  is the sphere around the bounding box, as Quesa's loop makes it. A hit's path is given with an allocated array
  of group positions, which `Q3HitPath_EmptyData` frees.
- **Idling, cancelling and culling.** The view calls its idle method, or its idle progress method in its place,
  once at the end of each pass of every loop, with no progress measured (0 of 0), as Apple says a renderer that
  doesn't measure it does; `Q3XView_IdleProgress` passes a renderer's own. A method that returns `kQ3Failure`
  cancels the loop, as `Q3View_Cancel` does: what's submitted after fails with the loop's not-started error, and
  its end returns `kQ3ViewStatusCancelled`. A cancelled frame isn't drawn, not even cleared; a cancelled writing
  loop takes back what it wrote; a cancelled pick keeps its hits unsorted. The end frame method is called as
  `Q3View_EndRendering` finishes a frame, since the engine draws it before returning. `Q3View_AllowAllGroupCulling`
  turns off display groups' culling by their bounding box, and `Q3DisplayGroup_CalcAndUseBoundingBox` measures a
  group with a bounding loop, subdivided 20 by 20 as Quesa measures it. A display group's state has 1.6's bits:
  drawn is bit 0 and inline bit 1.
- **Attribute state.** `Q3View_GetAttributeSetState` makes a new set of what's been submitted over the default
  set, NULL outside a loop. `Q3View_GetAttributeState` writes, through its data, a pointer to the value, as Apple's
  documentation and Quesa have it, or NULL for a type the view has none of; the value stays until the view's next
  call, and a surface shader's handle comes without a reference.
- **Quesa's additions refused.** The headers still name values Quesa added, but the C ABI is 1.6's: those values
  are refused (the emissive colour and metallic attributes, the remove-front backfacing style, the full-screen
  anti-alias mode, mirrored-repeat UV boundaries, the smooth cubic spot fall-off, the OpenGL, cartoon and hidden
  line renderer types, and the TriMesh face and barycentric pick details). Its functions aren't declared at all.
- **QuickDraw 3D 1.6 over Quesa.** Where the two differ, the C ABI answers as 1.6 does. Rational points' distances,
  ratios and affine combinations take every coordinate as it is, `w` too, where Quesa divides by `w`.
  `Q3BoundingSphere_SetFromRationalPoints4D` fits the sphere as `SetFromPoints3D` does, where Quesa grows it point by
  point. A singular matrix's inverse posts `kQ3WarningNonInvertibleMatrix`, not the error.
- **Conformance.** `conformance/math-test.sh` builds Quesa's math test against the library and compares what it
  prints with what QuickDraw 3D 1.6 printed (`QD3D_1.6.txt`), phase by phase, to six figures: 213 phases match.
  The other 25 are listed in `math-test.known-differences`, each with why: 1.6's garbage inverses of singular
  matrices, its in-place adjoint, the half turn it chooses between opposite vectors, and its answers for vectors
  that aren't of unit length.
- **Building.** SwiftPM's `QuickDraw3D` product is for development. CMake builds the shipped library
  (`SCENE_BUILD_QUICKDRAW3D`, on by default): `libQuickDraw3D.so.1`, or `libQuickDraw3D.1.dylib` (current version
  1.6.0, compatibility version 1.0.0), exporting the API and nothing else, Swift's symbols included, with its headers
  installed in `include/QuickDraw3D`. It links SceneSDL and SDL3 to draw pixmaps, so it needs `SCENE_BUILD_SDL`.
  `check-exports.sh` checks a built library's exports against `symbols.txt`.
- **Viewer.** `QD3DViewer.h`, which Quesa dropped, is written from Apple's reference and its 1.6 notes, with all 57
  `Q3Viewer` functions. Apple shipped the Viewer as a library of its own; here it's in `libQuickDraw3D`, over
  `SceneQuickDraw3D`'s `Q3Viewer`, which a Swift program uses the same way. It draws into its port's pixels, its
  controls with a small software painter and icons of our own. The tools move the camera, not the model, so a model is
  written as it was read; a camera that was moved is written after it, as a view hints object more. `Q3ViewerGetView`
  lends its view, and `Q3ViewerGetGroup` adds a reference. Everything it needs of the Toolbox is one of
  `TQ3HostViewerMethods`' methods, any of which may be missing: without a way to follow the mouse, a drag goes on
  through the events after the click; without a menu, the menu buttons do nothing; without a clipboard, viewers share
  one of their own. `Q3ViewerGetPict` makes a version 2 `PICT`, which needs the method that makes handles. Functions
  return `paramErr` with the error behind it posted, and `Q3ViewerPaste` returns `noTypeErr` for an empty clipboard.
  Apple's two programs that show how to use it, the simplest one and the callback sample, build unchanged and run over
  a stand-in Toolbox.
- **Not planned.** Every function of 1.6's the headers declare is implemented, every one Bugdom 1.3.0 calls among
  them; what Bugdom calls beside them (`Q3SDLDrawContext_New`, the blending and z-write transparency styles,
  `Q3Object_SetProperty`, `Q3Object_AddElement`) is Quesa's. Left out of the headers: the Windows draw contexts and
  storage (`Q3Win32DCDrawContext_*`, `Q3DDSurfaceDrawContext_*`, `Q3Win32Storage_*`) and Windows Viewer
  (`Q3WinViewer*`), which Apple declared only when building for Windows, with its `HDC`, `HANDLE` and DirectDraw
  types; the library doesn't build there. Quesa's nullability annotations are kept, but for the objects, positions and
  classes functions return, which are `_Nullable`: QuickDraw 3D returns `NULL` from any function that fails to make or
  find one.

## Not in this milestone

Point lights' shadows, the cartoon renderer, and Windows draw contexts, storage and Viewer.

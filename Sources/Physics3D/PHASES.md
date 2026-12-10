# Porting phases

Box3D (github.com/erincatto/box3d at 042be585b58d7eebcafecb287053d2448c116b06, the commit swift-scene's CI builds)
ported to Swift, as swift-sprite's Physics2D ports Box2D: Box3D's names, the same layouts, and its results bit for
bit, checked by `Physics3DTests` against the C library.

1. Collision: math, AABBs, spheres, capsules, hulls, distance, the dynamic tree, manifolds and the mover.
2. Meshes, height fields and compound shapes.
3. The world: bodies, shapes, contacts, the broad phase, sensors, islands, solver sets and the constraint graph.
4. The solver and the contact solver.
5. The joints.
6. `ScenePhysics` over Physics3D.

## Phase 1: collision

Ported, file for file:

- `base.h`, `constants.h`, `core.h`, `ctz.h`, `algorithm.h`: `Constants.swift`, `Core.swift` (the allocator, `b3Hash`;
  `B3_ASSERT` is `assert`), `Platform.swift`, `RapidHash.swift`.
- `math_functions.h`, `math_functions.c`, `math_internal.h`: `MathTypes.swift`, `MathFunctions.swift`,
  `MathInternal.swift`, and `LibM.swift` for the one libm function they need (`remainderf`, from musl).
- `simd.h` and its NEON header: `SIMD.swift` and `SIMDWide.swift`, four lanes of plain floats whose results are NEON's
  bits (min and max are FMIN and FMAX; multiply-adds aren't fused).
- `aabb.h`, `aabb.c`: `AABB.swift`. The collision types of `collision.h` and `types.h`: `CollisionTypes.swift`.
- `distance.c`: `Distance.swift`. `dynamic_tree.c`: `DynamicTree.swift`. `manifold.c`: `Manifold.swift`. `mover.c`:
  `Mover.swift`. `sphere.c`, `capsule.c`: `Sphere.swift`, `Capsule.swift`.
- `hull.c`: `HullBuilder.swift` (the quickhull), `Hull.swift`, `Hull2D.swift` (with `qsort.h`, so ties sort the same)
  and `HullQueries.swift` (overlap, shape cast and the mover).
- `convex_manifold.c` and `convex_manifold_wide.inl`: `ConvexManifold.swift`, `ConvexManifoldWide.swift`.
  `triangle_manifold.c`: `TriangleManifold.swift`.

Left out:

- `b3DynamicTree_Save` and `_Load`, which need `fopen`. (The hull map came in phase 2, over `HashMap.swift`.)
- The 8-wide AVX2 path and the scalar `B3_SIMD_NONE` path: every width runs the 4-wide code, as Box3D does on arm64.
- Validation (`B3_VALIDATE`) is compiled out, as in Box3D's default build; the checks are there for the tests.
- Logging: `b3Log` takes a fixed message and does nothing.

## Phase 2: meshes, height fields and compounds

Ported, file for file:

- `container.h`: `Container.swift` (`b3Array`, with C's growth). `verstable.h`: `HashMap.swift`, a port whose bucket
  counts, iteration order and allocation sizes are verstable's.
- The mesh types of `types.h` and the getters of `collision.h`: `MeshTypes.swift`. `mesh.c`: `MeshBuilder.swift`
  (welding, the BVH, the triangle sort, edges, vertex rings and the generators) and `Mesh.swift` (the queries).
- `height_field.c`: `HeightFieldTypes.swift` and `HeightField.swift`.
- The shape and compound types of `types.h` and `shape.h`: `ShapeTypes.swift` and `CompoundTypes.swift`; a C union is
  `b3ShapeUnion`, bytes with typed properties. `compound.c`: `Compound.swift`.
- `shape.c`'s functions that need no world: `ShapeProxy.swift` and `Shape.swift` (bounds, mass, extents, ray and shape
  casts, overlap, the mover, the shape proxy and the time of impact). `shape.h`'s inlines: `ShapeInlines.swift`.
- `arena_allocator.c`'s arena: `ArenaAllocator.swift`. `contact.h`'s caches: `ContactCache.swift`.
- `mesh_contact.c`: `MeshContact.swift` and `MeshContactCollide.swift`, up to `b3CollideMeshAndHull` and
  `b3CollideMeshAndSphere`.

Left out:

- `b3DumpHeightData` and `b3LoadHeightField`, which need `fopen`.
- `b3ComputeMeshManifolds` and `b3RefreshCache` in `mesh_contact.c`, which need the world's contacts; and shape.c's
  functions that touch the world. They come in phase 3. So does `b3GetShapeMaterials`, which needs the address of a
  stored property (a key path, which Embedded Swift doesn't have).
- `b3CompoundTimeOfImpact`: `compound.c` compiles it out (`#if 0`); `b3ShapeTimeOfImpact` is the one Box3D uses.
- The arena's `b3Stack` half, which nothing uses yet.

## Tests

`Physics3DTests` checks each function against Box3D's C library over thousands of seeded cases, bit for bit apart
from which NaN an operation passes on. `Sources/CBox3DInternal` declares the library's internal functions for it, and
copies the static ones it needs (compiled with contraction off, as Box3D is). The tests pass on macOS and Linux,
arm64, with Box3D built by clang and gcc; the oracle there is Box3D's NEON path.

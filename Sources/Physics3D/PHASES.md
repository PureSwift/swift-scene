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

- `b3DynamicTree_Save` and `_Load`, which need `fopen`, and the hull map (`b3HullMap`), which needs `verstable.h`.
- The 8-wide AVX2 path and the scalar `B3_SIMD_NONE` path: every width runs the 4-wide code, as Box3D does on arm64.
- Validation (`B3_VALIDATE`) is compiled out, as in Box3D's default build; the checks are there for the tests.
- Logging: `b3Log` takes a fixed message and does nothing.

`Physics3DTests` checks each function against Box3D's C library over thousands of seeded cases, bit for bit apart
from which NaN an operation passes on. `Sources/CBox3DInternal` declares the library's internal functions for it, and
copies the static ones it needs (compiled with contraction off, as Box3D is). The tests pass on macOS and Linux,
arm64, with Box3D built by clang and gcc; the oracle there is Box3D's NEON path.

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
- `b3ComputeMeshManifolds` and `b3RefreshCache` in `mesh_contact.c`, shape.c's functions that touch the world,
  `b3GetShapeMaterials` and the arena's `b3Stack` half: phase 3 ported them.
- `b3CompoundTimeOfImpact`: `compound.c` compiles it out (`#if 0`); `b3ShapeTimeOfImpact` is the one Box3D uses.

## Phase 3: the world

Ported, file for file, into `World/`:

- The public types of `id.h` and `types.h` and the defaults of `types.c` and `joint.c`: `Id.swift`, `Types.swift`,
  `Types+Defaults.swift`. Callbacks are `@convention(c)` or `@convention(thin)` functions, one pointer wide, so every
  struct keeps C's layout.
- The bookkeeping: `id_pool.c`, `bitset.c`, `block_allocator.c`, `table.c` and `name_cache.c` (`IdPool.swift`,
  `BitSet.swift`, `BlockAllocator.swift`, `Table.swift`, `NameCache.swift`); `arena_allocator.c`'s `b3Stack`, in
  `ArenaAllocator.swift`; `parallel_for.c`, which runs its blocks in order on one worker (`ParallelFor.swift`); and
  `CoreWorld.swift`, whose mutex and semaphore do nothing but take C's sizes.
- The types and inline functions of the internal headers: `*Types.swift`, one for each of `physics_world.h`, `body.h`,
  `shape.h`, `contact.h`, `broad_phase.h`, `constraint_graph.h`, `island.h`, `solver_set.h`, `sensor.h`, `joint.h`,
  `solver.h` and `contact_solver.h`, and the `b3_worlds` array. Where Swift would put a field in a nested struct's
  tail padding, an explicit padding field keeps C's offsets.
- `physics_world.c`: `PhysicsWorld.swift` (creating and destroying worlds, the hull database, settings, events,
  explosions and validation) and `PhysicsWorld+Queries.swift`.
- `body.c`: `Body.swift` and `Body+API.swift`. `shape.c`'s functions that need a world: `WorldShape.swift` and
  `WorldShape+API.swift`.
- `contact.c`, `broad_phase.c` and `sensor.c`: `Contact.swift`, `BroadPhase.swift`, `Sensor.swift`; and
  `mesh_contact.c`'s `b3RefreshCache` and `b3ComputeMeshManifolds`, in `MeshContact.swift` and
  `MeshContactCollide.swift`.
- `island.c`, `solver_set.c`, `constraint_graph.c` and the generic half of `joint.c` (creating, destroying and
  querying joints of every type): `Island.swift`, `SolverSet.swift`, `ConstraintGraph.swift`, `Joint.swift`.

Throughout, a world is `UnsafeMutablePointer<b3World>`, an entity that lives in an array (a body, shape, contact,
joint, island, sensor, sim or state) is an `UnsafeMutablePointer`, and a self-contained structure (the broad phase,
the graph, bit sets, id pools, the stack) is `inout`, as in swift-sprite's Physics2D.

Left out:

- Stepping, which phase 4 ports (below).
- The per-type joint code and drawing, which phase 5 ports (below).
- Recording, replay and snapshots; timers and profiling (the profile stays zero); `b3World_DumpMemoryStats`, which
  logs; and the task scheduler: `b3CreateWorld` always takes the serial path with one worker, and the broad phase
  rebuilds its trees at once instead of in a deferred task, which nothing between reads.
- `b3Joint_SetSpringRotationTarget`, which Box3D compiles out.

Kept as Box3D has them, because the port matches its results:

- `b3Shape_SetFilter` compares the new filter with itself, so it always recreates the proxy.
- `b3Body_SetType` returns early, with the world still locked, when a body becomes non-static and has a compound or
  height-field shape.
- A hull shape keeps a pointer to the caller's hull data (through the world's hull database), not a copy.
- `b3Joint_GetAngularSeparation` asserts for wheel joints.

A Swift 6.4.2 compiler bug: making a `@convention(thin)` function that takes a struct wider than 16 bytes by value
crashes the compiler (`LoadableByAddress`). So the debug draw callbacks that take a `b3WorldTransform` or `b3AABB`
take a pointer to it instead.

## Phase 4: the step and the solver

Ported, file for file, into `World/`:

- `physics_world.c`'s step: `PhysicsWorld+Step.swift`, with `b3World_Step`, `b3World_BeginStep` and
  `b3World_ContinueStep`, the narrow phase (`b3CollideTask`, `b3BeginCollide`, `b3EndCollide`), and the step driver
  that runs each phase's task batch.
- `solver.c`: `Solver.swift`, with the integrators, the joint tasks, continuous collision, finalization, the solver's
  stages and blocks, `b3SolverTask`, and the phases `b3BeginSolve`, `b3BeginFinalize`, `b3BeginBullets` and
  `b3EndBullets`. `parallel_for.c`'s task batch (`b3AddTask`, `b3StageParallelFor`), which the phases stage their work
  in: `ParallelFor.swift`.
- `contact_solver.c`: `ContactSolver.swift`, the overflow contacts and the dispatch into the wide solver.
- `contact_solver_wide.inl`, as `wide4.c` builds it: `ContactSolverWide.swift`, the 4-wide solver of convex and mesh
  contacts.
- `joint.c`'s `b3PrepareJoints_Overflow`, `b3WarmStartJoints_Overflow` and `b3SolveJoints_Overflow`, which a step calls
  in any world: `Joint+Overflow.swift`. The per-joint functions they call are phase 5's.

As in Box3D, each phase stages its work in a task batch and the step runs it through the world's enqueue function,
which runs each task inline on one worker. The solver task claims the orchestrator and runs every stage itself; the
worker branch, which waits on the other workers, is ported but never runs.

Left out:

- The 8-wide (AVX2) paths: Physics3D is 4 wide everywhere, as Box3D is on arm64. The tests pin Box3D's width to 4.
- Timers and profiling, Tracy zones and recording.
- The task counts: the pair search, the sensors and the narrow phase run inline, as in phase 3, so the step context
  counts fewer tasks than Box3D does. Nothing but the counters reads them.

## Phase 5: the joints and drawing

Ported, file for file, into `World/`:

- Every joint type, each file with its public API, force and torque getters, and prepare, warm start, solve and draw
  functions: `RevoluteJoint.swift`, `PrismaticJoint.swift`, `WeldJoint.swift`, `ParallelJoint.swift`,
  `MotionLockJoint.swift`, `WheelJoint.swift`, `TireJoint.swift`, `DistanceJoint.swift`, `SphericalJoint.swift`,
  `MotorJoint.swift`, `MoverJoint.swift` and `PogoJoint.swift`. The filter joint has no file, as in Box3D.
- `joint.c`'s dispatch into them: `JointDispatch.swift`, with `b3PrepareJoint`, `b3WarmStartJoint`, `b3SolveJoint`,
  the constraint force and torque, and `b3DrawJoint`.
- `physics_world.c`'s drawing: `PhysicsWorld+Draw.swift`, with `b3World_Draw` and everything it draws. Box3D's
  `snprintf` of the debug text is `b3DrawFormat`, which writes `%d`, `%#X`, `%.Nf` and `%g` as the C library does,
  from each float's exact decimal value. A nan prints with its sign, as glibc prints it, but on Apple platforms as `nan`, as Apple's libc does.
  Apple's `%g` keeps the trailing zeros of a tie that rounds down in `e` style, and Physics3D does so on Apple
  platforms only.

Left out: `b3Joint_SetSpringRotationTarget` and `b3WheelJoint_Dump`, which Box3D compiles out, and recording.

Box3D's joints can blow up: a wheel joint whose frames start far apart with a spring or limit, an anchor meters from
its body, or crowded rigid distance joints can turn an island to NaN in a step, in Box3D as in Physics3D. The joint
tests build their joints to fit their bodies, and end a run once Box3D's world is no longer finite.

## Phase 6: ScenePhysics over Physics3D

`ScenePhysics`, `SceneRealityPhysics` and `SceneSCNPhysics` use Physics3D instead of Box3D's C library, so they build
wherever Swift does, Embedded Swift included, and need no Box3D. Box3D is now needed only by `Physics3DTests`, as
their oracle.

Their code stays as it was, with these differences from calling the C library:

- Physics3D takes definitions, shapes and proxies by value where Box3D takes pointers, and its arrays are optional
  pointers where C's import as implicitly unwrapped ones.
- Physics3D's query callbacks are `@convention(thin)`, as Embedded Swift needs, and a named function can't be passed
  as one: the callers pass a closure that calls it.
- Embedded Swift has no weak references. A body's, joint's or shape's reference to its world or body is
  `unowned(unsafe)`, and the world clears it when it removes the body or joint or goes itself, as a body does for its
  shapes, so none is left dangling.
- Embedded Swift has no `Mutex`. There, `ScenePhysics` doesn't lock the world table while it makes or destroys a
  world, so worlds are to be made and destroyed on one thread.

`Tools/build-embedded.sh` builds `ScenePhysics` in full now, and checks that it exports `PhysicsBodyComponent`'s
metadata, as `SceneCore` exports its components'. CMake builds Physics3D in place of finding Box3D's package.

## Tests

`Physics3DTests` checks each function against Box3D's C library over thousands of seeded cases, bit for bit apart
from which NaN an operation passes on. `Sources/CBox3DInternal` declares the library's internal functions for it, and
copies the static ones it needs (compiled with contraction off, as Box3D is). The tests pass on macOS and Linux,
arm64, with Box3D built by clang and gcc; the oracle there is Box3D's NEON path. On x86-64 the tests pin Box3D's SIMD
width to 4, so its SSE2 path is the oracle.

The solver tests run each contact-solver stage, the integrators and the solve phases on a Box3D world's own step state
with both libraries' code, and compare every byte they write. The step tests step the same seeded worlds in both
libraries, with every shape kind, sleeping, bullets, sensors, events, explosions and changes between steps, and compare
every body, event and internal record after each step.

The joint tests run each joint function on a Box3D world's own step state with both libraries' code, compare every
getter of both APIs after every setter, and every debug-draw call in order. The joint step tests step worlds full of
joints of every type (chains, trees that fall asleep, joints that break, joints to static and kinematic bodies, the
graph's overflow) in both libraries and compare them after each step, with every joint's constraint force and torque.

The world tests build the same worlds through both libraries' APIs, or copy a C world into Physics3D's memory, and
compare every getter, query result and event, and the worlds' internal records field by field. Both libraries keep
their worlds in a global array that isn't thread-safe, so these suites run one at a time inside `WorldSuites`. C
structs that hold `types.h` enums reach the tests as `void*`: imported whole, they would file those enums under
`CBox3DInternal` rather than `CBox3D`.

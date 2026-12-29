# Jai shader compiler — design

Compiles Jai shader source (AST via Compiler module intercept) to
MSL for Metal and SPIR-V for Vulkan. Everything bindless,
pointer-exclusive: one @root struct at argument-table location 0,
all resources reached by pointer chasing.

## Language

- Entry points tagged with trailing notes: `} @vertex`,
  `} @fragment`, `} @compute`.
- GPU builtins live in the Shader module as #intrinsic
  declarations (Jacky, 2026-12-23), recognized by the
  INTRINSIC flag on the chosen overload alone and lowered
  by function name (Jacky, 2026-12-24: the foreign name is
  just a hack to get the declaration past Jai; the compiler
  never reads it). A declaration with a real counterpart for the
  declaration as-is keeps its exact name, polymorphic or not:
  llvm.spv.* for SPIR-V intrinsics (checked against
  IntrinsicsSPIRV.td, e.g. dot -> llvm.spv.fdot/sdot,
  mix -> llvm.spv.lerp, sample -> llvm.spv.resource.sample),
  llvm.* for generic ones (checked against Intrinsics.td, e.g.
  sqrt -> llvm.sqrt, bit_count -> llvm.ctpop). Invented
  llvm.shader.* only when no single real name exists; never
  split a polymorphic builtin into overloads to chase names
  (Jacky, 2026-12-24 — so min/max/abs/clamp stay single
  polymorphic declarations with invented names).
  Polymorphic builtins work in this form (foreign procedures
  cannot be polymorphic; intrinsics can).
- Address spaces imitate Slang/Metal: normal pointer `*T` is global
  (device/storage), no annotation. Declaration notes after the
  semicolon mark other spaces: `@threadgroup`, `@thread`.
  Parameters cannot carry notes, so non-global pointer parameters
  use Thread_Pointer / Threadgroup_Pointer wrapper structs,
  accessed via `.data`.
- Threadgroup size: companion constant `cs_main_threadgroup_size::
  u32x3.{64, 1, 1};` (three numbers, not a vector).
- Metal binding: single argument-table entry at location 0 is the
  root struct.

## Decisions

- IO semantics (decided by Jacky 2026-12-19): locations implicit by
  field order; builtin/interpolation marked by trailing field notes
  (`position: Vector4; @position`, `id: u32; @flat`). Fragment return
  Vector4 = color 0; struct return = multiple colors by field order.

- Constructors (decided by Jacky 2026-12-19): Jai struct literals,
  `Vector4.{x, y, z, 1.0}`, not GLSL-style `Vector4(...)`.

- Swizzles (decided by Jacky 2026-12-19): contiguous only, via
  #overlay fields (.xy .yz .zw .xyz .yzw); non-contiguous by hand.

- Scalars: `s32`/`u32` for 32-bit. `int` NOT banned (Jacky
  reversed 2026-12-22): respect Jai, emit MSL long.

- Stage inputs (decided by Jacky 2026-12-19): builtin functions
  (`vertex_id()`, `dispatch_thread_id()`, ...), not module globals.

- Builtin naming (decided by Jacky 2026-12-19): Metal Shading
  Language names — mix, fract, rsqrt, saturate.

- Matrix product: `mul(a, b)` for now (Jacky, 2026-12-19) —
  TENTATIVE, Jacky may switch to Metal-style operator * later.

- Fast math (decided by Jacky 2026-12-19): fast by default like
  Metal; opt out with @precise note on entry point or function.

- Variants: TODO (Jacky wants polymorphic uber-shader variants
  eventually, 2026-12-19); v1 uses separate entry points.
  Runtime specialization constants also TODO; Jai polymorphism
  is the variant mechanism for now.

- Uniformity (decided by Jacky 2026-12-19): checked in v1 semantic
  pass; barriers/derivatives under non-uniform control flow are a
  compile error with source location.

- Root args (decided by Jacky 2026-12-19): a single file-scope
  normal pointer to a struct with @root note
  (`args: *Vertex_Args; @root`), Slang-style; entry points take no
  resource parameters. Compiler binds it in constant space
  (read-only, writes through it are a compile error). Outputs go
  through global pointer fields inside the struct. No
  Constant_Pointer wrapper; no read-only global concept. For a
  render PSO, vertex and fragment share the same root struct
  (Jacky, 2026-12-19) — one @root global serves both stages.

- Textures (decided by Jacky 2026-12-19): texture/sampler handles
  are fields of the root struct (Metal argument-buffer style), not
  separately bound globals. No binding numbers in source.

- Wrappers kept (Jacky, 2026-12-19): Thread_Pointer /
  Threadgroup_Pointer remain for passing non-global pointers to
  helper functions; declaration notes cover locals/globals/fields.

- Backend (decided by Jacky 2026-12-19): emit MSL for Metal
  (Apple compiler optimizes) and SPIR-V for Vulkan (spirv-opt /
  spirv-val).

- Layout (decided by Jacky 2026-12-19): scalar/packed layout
  everywhere, matching Jai struct layout; one struct definition
  shared CPU/GPU. MSL packed types, SPIR-V ScalarBlockLayout.

- Barriers (decided by Jacky 2026-12-19): separate functions per
  scope (workgroup_barrier, memory_barrier_storage, ...).

- float16 (decided by Jacky 2026-12-19): in v1, with float16x2/3/4
  vectors. Vulkan requires shaderFloat16.

- Math module reuse (decided by Jacky 2026-12-19): reuse Jai Math
  types (Vector2/3/4, Quaternion, matrices) as the shader vector/
  matrix types, and translate Math functions from their Jai bodies
  where possible instead of stubbing. Note: Math operator * on
  matrices is matrix product — revisit mul() tentative decision.

- Shader code uses Math names (Vector3, not float3) (Jacky,
  2026-12-19).

- Texture API (decided by Jacky 2026-12-19): free functions,
  sample(tex, sampler, uv).

- Subgroup naming (decided by Jacky 2026-12-19): Metal simd_*
  (simd_sum, simd_broadcast, quad_shuffle_x/y).

- Atomics (decided by Jacky 2026-12-19): atomic_add(ptr, v) -> old,
  relaxed memory order only in v1.

- Multiple returns (Jacky, 2026-12-19): entry points may return
  multiple named values, e.g. -> (color: Vector4, depth: float);
  a return named `depth` is the depth output. Locations by order.

- @position field stays in vertex output struct (Jacky, 2026-12-19);
  multiple returns are for fragment color/depth etc.

- One @root per file; a second @root is a compile error
  (Jacky, 2026-12-19). Render and compute shaders live in
  separate files.

- Matrix convention follows Jai Math: row-major storage, M * v (result.x = row1 . v). Compiler stores packed rows in buffer structs and transposes on load into MSL column-major matrices.
- simd_ballot returns u32x4 (Vulkan-shaped); Metal converts simd_vote via helper. mod is GLSL floor semantics. No inverse builtin (CPU-side through root args). No lane_id. simdgroup_size() is a compile error in vertex stage. (Jacky, 2026-12-20)
- Builtins were #elsewhere + dummy-body stubs until 2026-12-23: #intrinsic is a closed set of compiler-known names (unknown name = error, probed 2026-12-21), but llvm.-prefixed names pass through unvalidated (found by Jacky). Reversed 2026-12-23: abuse the loophole; a declaration with a real counterpart for the declaration as-is keeps its exact llvm.spv.*/llvm.* name, polymorphic or not; invented llvm.shader.* only when no single real name exists, never split a polymorphic builtin into overloads to chase names (2026-12-24). Only llvm. prefix compiles; other prefixes error (typechecking still completes and headers arrive, but ERROR + COMPILATION_FAILED follow, and the error message carries no payload).
- Metallib approach like sabbi (Jacky, 2026-12-21; runtime MSL source + system cache considered and rejected same day): compile_shader emits .metal, compile_metallib runs xcrun metal -std=metal4.0 + metallib offline, Shader_Stage.code holds metallib bytes loaded via newLibraryWithData. No runtime-source change to metal_impl.m. compile_metallib staged in Muse's workspace, save when Jacky's Mac is online.
- First end-to-end success 2026-12-22: compute shader writing dispatch_thread_id.x into u64 array via root struct, metallib loaded, results verified on CPU. u64/s64/u16/u8 MSL type mapping fixed same day (was emitting uint for all integers).
- Future wish (Jacky, 2026-12-23): emit AIR/metallib directly,
  skipping MSL layout fights (packed vectors, matrix storage).
  Stick with MSL for now. AIR is undocumented (air.* metadata,
  intrinsics, bitcode writer needed); first step if revisited:
  probe `xcrun metal -S -emit-llvm` on compute.metal.

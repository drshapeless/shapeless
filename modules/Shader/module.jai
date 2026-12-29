// Shader — shader-side builtin declarations.
//
// Every procedure in this module is a GPU builtin declared as
// #intrinsic (Jacky, 2026-12-23): Jai passes llvm.-prefixed
// intrinsic names through without validating them. The name
// itself is only a hack to get the declaration past Jai; the
// compiler never reads it (Jacky, 2026-12-24). A
// declaration with a real counterpart for the declaration as-is
// keeps its exact name (llvm.spv.* for SPIR-V intrinsics, llvm.*
// for generic ones), polymorphic or not; invented llvm.shader.*
// only when no single real name exists (Jacky, 2026-12-24: never
// split a polymorphic builtin into overloads to chase names, so
// min/max/abs/clamp stay polymorphic and invented). These declarations
// exist so shader code typechecks as ordinary Jai; the shader
// compiler recognizes calls by the INTRINSIC flag alone and
// lowers each by function name to MSL / SPIR-V.
//
// Entry points in user shader code are tagged with notes:
//     vs_main :: (...) -> ... { ... } @vertex
//     fs_main :: (...) -> ... { ... } @fragment
//     cs_main :: (...)        { ... } @compute

// ------------------------------------------------------- address spaces
// A normal pointer *T is a global (device/storage) pointer.
// Parameters cannot carry notes, so the other spaces are dumb
// polymorphic wrapper structs (Jacky, 2026-12-19). The wrapper type
// is the address space; access is via ptr.data, no stub operators.
// Declaration notes still mark spaces on fields/globals/locals:
//     vertices: *Vertex; @global
//     tile: [64] float; @threadgroup
Thread_Pointer      :: struct (Data_Type: Type) { data: *Data_Type; }
Threadgroup_Pointer :: struct (Data_Type: Type) { data: *Data_Type; }


// Polymorphic builtins work as intrinsic declarations too, e.g.
//     saturate :: (x: $T) -> T #intrinsic "llvm.spv.saturate";
// (foreign procedures cannot be polymorphic; intrinsics can).

// ---------------------------------------------------------------- types
// Metal Shading Language names (mix, fract, rsqrt, saturate).
// Scalars in shaders: float (f32), s32, u32, bool. Jai `int` is
// 64-bit and emits as MSL long (Jacky, 2026-12-22).

// Vector2/3/4, Quaternion, matrices come from Jai Math module
// (Jacky, 2026-12-19); compiler translates Math function bodies.
using,only(Vector2, Vector3, Vector4, Quaternion, Matrix2, Matrix3, Matrix4, Matrix4x3) Math :: #import "Math";
using,only(s32x2, s32x3, s32x4, u32x2, u32x3, u32x4, float16, float16x2, float16x3, float16x4) Common :: #import "Common";

// Column-major, columns are Vector4. OPEN: full CxR matrix set or square
// only; mul() vs operator * semantics (DESIGN.md #4).

// Opaque resource handles, stored as root-struct fields
// (Metal argument-buffer gpuResourceID style). The handle is
// the full 8-byte MTLResourceID, so a root struct shared with
// CPU code lays out identically on both sides (Jai and MSL
// both align the 8-byte handle field to 8).
// READ_WRITE selects the storage-image form: texel_fetch and
// texture_store, no sampling. The access mode is part of the
// resource declaration on both Metal and Vulkan, so it is part
// of the type.
Texture_2D   :: struct (READ_WRITE := false) { handle: u64; }
Texture_Cube :: struct { handle: u64; }
Sampler      :: struct { handle: u64; }

// ------------------------------------------------------------- operators
// Concrete overloads for the Math vector/matrix types only
// (Jacky, 2026-12-24: no polymorphic operator abuse; the
// s32x*/u32x*/float16x* types get no operators). Binary
// operators carry no resolved-operator pointer in the AST, so
// the compiler emits them by operator + operand types; the
// intrinsic form is for uniformity (and typechecking).
// Scalar forms mirror what the polymorphic declarations allowed
// (Math's operators are not imported into shaders; only its
// structs are re-exported above).
//
// Compound assigns need their own declarations: Jai desugars
// v += v to operator + (*v, v), which no binary form matches.
// Declaring operator += directly typechecks; it is
// statement-level only, hence no return value. The compiler
// emits these by operator + operand types, like the binary
// forms; packed matrix storage goes through the same
// load/store rewrite as plain assignment.
//
// Equality returns bool, all/any over components, matching
// Math (Jacky, 2026-12-24: forget about bool4). No relational
// operators: MSL returns a bool vector, which has no type here.

operator + :: (a: Vector2, b: Vector2) -> Vector2 #intrinsic "llvm.shader.op_add";
operator - :: (a: Vector2, b: Vector2) -> Vector2 #intrinsic "llvm.shader.op_sub";
operator * :: (a: Vector2, b: Vector2) -> Vector2 #intrinsic "llvm.shader.op_mul";
operator / :: (a: Vector2, b: Vector2) -> Vector2 #intrinsic "llvm.shader.op_div";
operator - :: (a: Vector2) -> Vector2 #intrinsic "llvm.shader.op_neg";
operator * :: (a: Vector2, b: float) -> Vector2 #intrinsic "llvm.shader.op_mul";
operator * :: (a: float, b: Vector2) -> Vector2 #intrinsic "llvm.shader.op_mul";
operator / :: (a: Vector2, b: float) -> Vector2 #intrinsic "llvm.shader.op_div";
operator + :: (a: Vector2, b: float) -> Vector2 #intrinsic "llvm.shader.op_add";
operator + :: (a: float, b: Vector2) -> Vector2 #intrinsic "llvm.shader.op_add";
operator - :: (a: Vector2, b: float) -> Vector2 #intrinsic "llvm.shader.op_sub";
operator - :: (a: float, b: Vector2) -> Vector2 #intrinsic "llvm.shader.op_sub";
operator += :: (a: *Vector2, b: Vector2) #intrinsic "llvm.shader.op_add_assign";
operator -= :: (a: *Vector2, b: Vector2) #intrinsic "llvm.shader.op_sub_assign";
operator *= :: (a: *Vector2, b: Vector2) #intrinsic "llvm.shader.op_mul_assign";
operator /= :: (a: *Vector2, b: Vector2) #intrinsic "llvm.shader.op_div_assign";
operator += :: (a: *Vector2, b: float) #intrinsic "llvm.shader.op_add_assign";
operator -= :: (a: *Vector2, b: float) #intrinsic "llvm.shader.op_sub_assign";
operator *= :: (a: *Vector2, b: float) #intrinsic "llvm.shader.op_mul_assign";
operator /= :: (a: *Vector2, b: float) #intrinsic "llvm.shader.op_div_assign";
operator == :: (a: Vector2, b: Vector2) -> bool #intrinsic "llvm.shader.op_eq";
operator != :: (a: Vector2, b: Vector2) -> bool #intrinsic "llvm.shader.op_ne";

operator + :: (a: Vector3, b: Vector3) -> Vector3 #intrinsic "llvm.shader.op_add";
operator - :: (a: Vector3, b: Vector3) -> Vector3 #intrinsic "llvm.shader.op_sub";
operator * :: (a: Vector3, b: Vector3) -> Vector3 #intrinsic "llvm.shader.op_mul";
operator / :: (a: Vector3, b: Vector3) -> Vector3 #intrinsic "llvm.shader.op_div";
operator - :: (a: Vector3) -> Vector3 #intrinsic "llvm.shader.op_neg";
operator * :: (a: Vector3, b: float) -> Vector3 #intrinsic "llvm.shader.op_mul";
operator * :: (a: float, b: Vector3) -> Vector3 #intrinsic "llvm.shader.op_mul";
operator / :: (a: Vector3, b: float) -> Vector3 #intrinsic "llvm.shader.op_div";
operator + :: (a: Vector3, b: float) -> Vector3 #intrinsic "llvm.shader.op_add";
operator + :: (a: float, b: Vector3) -> Vector3 #intrinsic "llvm.shader.op_add";
operator - :: (a: Vector3, b: float) -> Vector3 #intrinsic "llvm.shader.op_sub";
operator - :: (a: float, b: Vector3) -> Vector3 #intrinsic "llvm.shader.op_sub";
operator += :: (a: *Vector3, b: Vector3) #intrinsic "llvm.shader.op_add_assign";
operator -= :: (a: *Vector3, b: Vector3) #intrinsic "llvm.shader.op_sub_assign";
operator *= :: (a: *Vector3, b: Vector3) #intrinsic "llvm.shader.op_mul_assign";
operator /= :: (a: *Vector3, b: Vector3) #intrinsic "llvm.shader.op_div_assign";
operator += :: (a: *Vector3, b: float) #intrinsic "llvm.shader.op_add_assign";
operator -= :: (a: *Vector3, b: float) #intrinsic "llvm.shader.op_sub_assign";
operator *= :: (a: *Vector3, b: float) #intrinsic "llvm.shader.op_mul_assign";
operator /= :: (a: *Vector3, b: float) #intrinsic "llvm.shader.op_div_assign";
operator == :: (a: Vector3, b: Vector3) -> bool #intrinsic "llvm.shader.op_eq";
operator != :: (a: Vector3, b: Vector3) -> bool #intrinsic "llvm.shader.op_ne";

operator + :: (a: Vector4, b: Vector4) -> Vector4 #intrinsic "llvm.shader.op_add";
operator - :: (a: Vector4, b: Vector4) -> Vector4 #intrinsic "llvm.shader.op_sub";
operator * :: (a: Vector4, b: Vector4) -> Vector4 #intrinsic "llvm.shader.op_mul";
operator / :: (a: Vector4, b: Vector4) -> Vector4 #intrinsic "llvm.shader.op_div";
operator - :: (a: Vector4) -> Vector4 #intrinsic "llvm.shader.op_neg";
operator * :: (a: Vector4, b: float) -> Vector4 #intrinsic "llvm.shader.op_mul";
operator * :: (a: float, b: Vector4) -> Vector4 #intrinsic "llvm.shader.op_mul";
operator / :: (a: Vector4, b: float) -> Vector4 #intrinsic "llvm.shader.op_div";
operator + :: (a: Vector4, b: float) -> Vector4 #intrinsic "llvm.shader.op_add";
operator + :: (a: float, b: Vector4) -> Vector4 #intrinsic "llvm.shader.op_add";
operator - :: (a: Vector4, b: float) -> Vector4 #intrinsic "llvm.shader.op_sub";
operator - :: (a: float, b: Vector4) -> Vector4 #intrinsic "llvm.shader.op_sub";
operator += :: (a: *Vector4, b: Vector4) #intrinsic "llvm.shader.op_add_assign";
operator -= :: (a: *Vector4, b: Vector4) #intrinsic "llvm.shader.op_sub_assign";
operator *= :: (a: *Vector4, b: Vector4) #intrinsic "llvm.shader.op_mul_assign";
operator /= :: (a: *Vector4, b: Vector4) #intrinsic "llvm.shader.op_div_assign";
operator += :: (a: *Vector4, b: float) #intrinsic "llvm.shader.op_add_assign";
operator -= :: (a: *Vector4, b: float) #intrinsic "llvm.shader.op_sub_assign";
operator *= :: (a: *Vector4, b: float) #intrinsic "llvm.shader.op_mul_assign";
operator /= :: (a: *Vector4, b: float) #intrinsic "llvm.shader.op_div_assign";
operator == :: (a: Vector4, b: Vector4) -> bool #intrinsic "llvm.shader.op_eq";
operator != :: (a: Vector4, b: Vector4) -> bool #intrinsic "llvm.shader.op_ne";

operator + :: (a: Quaternion, b: Quaternion) -> Quaternion #intrinsic "llvm.shader.op_add";
operator - :: (a: Quaternion, b: Quaternion) -> Quaternion #intrinsic "llvm.shader.op_sub";
operator * :: (a: Quaternion, b: Quaternion) -> Quaternion #intrinsic "llvm.shader.op_mul";
operator / :: (a: Quaternion, b: Quaternion) -> Quaternion #intrinsic "llvm.shader.op_div";
operator - :: (a: Quaternion) -> Quaternion #intrinsic "llvm.shader.op_neg";
operator * :: (a: Quaternion, b: float) -> Quaternion #intrinsic "llvm.shader.op_mul";
operator * :: (a: float, b: Quaternion) -> Quaternion #intrinsic "llvm.shader.op_mul";
operator / :: (a: Quaternion, b: float) -> Quaternion #intrinsic "llvm.shader.op_div";
operator + :: (a: Quaternion, b: float) -> Quaternion #intrinsic "llvm.shader.op_add";
operator + :: (a: float, b: Quaternion) -> Quaternion #intrinsic "llvm.shader.op_add";
operator - :: (a: Quaternion, b: float) -> Quaternion #intrinsic "llvm.shader.op_sub";
operator - :: (a: float, b: Quaternion) -> Quaternion #intrinsic "llvm.shader.op_sub";
operator += :: (a: *Quaternion, b: Quaternion) #intrinsic "llvm.shader.op_add_assign";
operator -= :: (a: *Quaternion, b: Quaternion) #intrinsic "llvm.shader.op_sub_assign";
operator *= :: (a: *Quaternion, b: Quaternion) #intrinsic "llvm.shader.op_mul_assign";
operator /= :: (a: *Quaternion, b: Quaternion) #intrinsic "llvm.shader.op_div_assign";
operator += :: (a: *Quaternion, b: float) #intrinsic "llvm.shader.op_add_assign";
operator -= :: (a: *Quaternion, b: float) #intrinsic "llvm.shader.op_sub_assign";
operator *= :: (a: *Quaternion, b: float) #intrinsic "llvm.shader.op_mul_assign";
operator /= :: (a: *Quaternion, b: float) #intrinsic "llvm.shader.op_div_assign";
operator == :: (a: Quaternion, b: Quaternion) -> bool #intrinsic "llvm.shader.op_eq";
operator != :: (a: Quaternion, b: Quaternion) -> bool #intrinsic "llvm.shader.op_ne";

operator + :: (a: Matrix2, b: Matrix2) -> Matrix2 #intrinsic "llvm.shader.op_add";
operator - :: (a: Matrix2, b: Matrix2) -> Matrix2 #intrinsic "llvm.shader.op_sub";
operator * :: (a: Matrix2, b: Matrix2) -> Matrix2 #intrinsic "llvm.shader.op_mul";
operator / :: (a: Matrix2, b: Matrix2) -> Matrix2 #intrinsic "llvm.shader.op_div";
operator - :: (a: Matrix2) -> Matrix2 #intrinsic "llvm.shader.op_neg";
operator * :: (a: Matrix2, b: float) -> Matrix2 #intrinsic "llvm.shader.op_mul";
operator * :: (a: float, b: Matrix2) -> Matrix2 #intrinsic "llvm.shader.op_mul";
operator / :: (a: Matrix2, b: float) -> Matrix2 #intrinsic "llvm.shader.op_div";
operator + :: (a: Matrix2, b: float) -> Matrix2 #intrinsic "llvm.shader.op_add";
operator + :: (a: float, b: Matrix2) -> Matrix2 #intrinsic "llvm.shader.op_add";
operator - :: (a: Matrix2, b: float) -> Matrix2 #intrinsic "llvm.shader.op_sub";
operator - :: (a: float, b: Matrix2) -> Matrix2 #intrinsic "llvm.shader.op_sub";
operator += :: (a: *Matrix2, b: Matrix2) #intrinsic "llvm.shader.op_add_assign";
operator -= :: (a: *Matrix2, b: Matrix2) #intrinsic "llvm.shader.op_sub_assign";
operator *= :: (a: *Matrix2, b: Matrix2) #intrinsic "llvm.shader.op_mul_assign";
operator /= :: (a: *Matrix2, b: Matrix2) #intrinsic "llvm.shader.op_div_assign";
operator += :: (a: *Matrix2, b: float) #intrinsic "llvm.shader.op_add_assign";
operator -= :: (a: *Matrix2, b: float) #intrinsic "llvm.shader.op_sub_assign";
operator *= :: (a: *Matrix2, b: float) #intrinsic "llvm.shader.op_mul_assign";
operator /= :: (a: *Matrix2, b: float) #intrinsic "llvm.shader.op_div_assign";
operator == :: (a: Matrix2, b: Matrix2) -> bool #intrinsic "llvm.shader.op_eq";
operator != :: (a: Matrix2, b: Matrix2) -> bool #intrinsic "llvm.shader.op_ne";

operator + :: (a: Matrix3, b: Matrix3) -> Matrix3 #intrinsic "llvm.shader.op_add";
operator - :: (a: Matrix3, b: Matrix3) -> Matrix3 #intrinsic "llvm.shader.op_sub";
operator * :: (a: Matrix3, b: Matrix3) -> Matrix3 #intrinsic "llvm.shader.op_mul";
operator / :: (a: Matrix3, b: Matrix3) -> Matrix3 #intrinsic "llvm.shader.op_div";
operator - :: (a: Matrix3) -> Matrix3 #intrinsic "llvm.shader.op_neg";
operator * :: (a: Matrix3, b: float) -> Matrix3 #intrinsic "llvm.shader.op_mul";
operator * :: (a: float, b: Matrix3) -> Matrix3 #intrinsic "llvm.shader.op_mul";
operator / :: (a: Matrix3, b: float) -> Matrix3 #intrinsic "llvm.shader.op_div";
operator + :: (a: Matrix3, b: float) -> Matrix3 #intrinsic "llvm.shader.op_add";
operator + :: (a: float, b: Matrix3) -> Matrix3 #intrinsic "llvm.shader.op_add";
operator - :: (a: Matrix3, b: float) -> Matrix3 #intrinsic "llvm.shader.op_sub";
operator - :: (a: float, b: Matrix3) -> Matrix3 #intrinsic "llvm.shader.op_sub";
operator += :: (a: *Matrix3, b: Matrix3) #intrinsic "llvm.shader.op_add_assign";
operator -= :: (a: *Matrix3, b: Matrix3) #intrinsic "llvm.shader.op_sub_assign";
operator *= :: (a: *Matrix3, b: Matrix3) #intrinsic "llvm.shader.op_mul_assign";
operator /= :: (a: *Matrix3, b: Matrix3) #intrinsic "llvm.shader.op_div_assign";
operator += :: (a: *Matrix3, b: float) #intrinsic "llvm.shader.op_add_assign";
operator -= :: (a: *Matrix3, b: float) #intrinsic "llvm.shader.op_sub_assign";
operator *= :: (a: *Matrix3, b: float) #intrinsic "llvm.shader.op_mul_assign";
operator /= :: (a: *Matrix3, b: float) #intrinsic "llvm.shader.op_div_assign";
operator == :: (a: Matrix3, b: Matrix3) -> bool #intrinsic "llvm.shader.op_eq";
operator != :: (a: Matrix3, b: Matrix3) -> bool #intrinsic "llvm.shader.op_ne";

operator + :: (a: Matrix4, b: Matrix4) -> Matrix4 #intrinsic "llvm.shader.op_add";
operator - :: (a: Matrix4, b: Matrix4) -> Matrix4 #intrinsic "llvm.shader.op_sub";
operator * :: (a: Matrix4, b: Matrix4) -> Matrix4 #intrinsic "llvm.shader.op_mul";
operator / :: (a: Matrix4, b: Matrix4) -> Matrix4 #intrinsic "llvm.shader.op_div";
operator - :: (a: Matrix4) -> Matrix4 #intrinsic "llvm.shader.op_neg";
operator * :: (a: Matrix4, b: float) -> Matrix4 #intrinsic "llvm.shader.op_mul";
operator * :: (a: float, b: Matrix4) -> Matrix4 #intrinsic "llvm.shader.op_mul";
operator / :: (a: Matrix4, b: float) -> Matrix4 #intrinsic "llvm.shader.op_div";
operator + :: (a: Matrix4, b: float) -> Matrix4 #intrinsic "llvm.shader.op_add";
operator + :: (a: float, b: Matrix4) -> Matrix4 #intrinsic "llvm.shader.op_add";
operator - :: (a: Matrix4, b: float) -> Matrix4 #intrinsic "llvm.shader.op_sub";
operator - :: (a: float, b: Matrix4) -> Matrix4 #intrinsic "llvm.shader.op_sub";
operator += :: (a: *Matrix4, b: Matrix4) #intrinsic "llvm.shader.op_add_assign";
operator -= :: (a: *Matrix4, b: Matrix4) #intrinsic "llvm.shader.op_sub_assign";
operator *= :: (a: *Matrix4, b: Matrix4) #intrinsic "llvm.shader.op_mul_assign";
operator /= :: (a: *Matrix4, b: Matrix4) #intrinsic "llvm.shader.op_div_assign";
operator += :: (a: *Matrix4, b: float) #intrinsic "llvm.shader.op_add_assign";
operator -= :: (a: *Matrix4, b: float) #intrinsic "llvm.shader.op_sub_assign";
operator *= :: (a: *Matrix4, b: float) #intrinsic "llvm.shader.op_mul_assign";
operator /= :: (a: *Matrix4, b: float) #intrinsic "llvm.shader.op_div_assign";
operator == :: (a: Matrix4, b: Matrix4) -> bool #intrinsic "llvm.shader.op_eq";
operator != :: (a: Matrix4, b: Matrix4) -> bool #intrinsic "llvm.shader.op_ne";

operator + :: (a: Matrix4x3, b: Matrix4x3) -> Matrix4x3 #intrinsic "llvm.shader.op_add";
operator - :: (a: Matrix4x3, b: Matrix4x3) -> Matrix4x3 #intrinsic "llvm.shader.op_sub";
operator * :: (a: Matrix4x3, b: Matrix4x3) -> Matrix4x3 #intrinsic "llvm.shader.op_mul";
operator / :: (a: Matrix4x3, b: Matrix4x3) -> Matrix4x3 #intrinsic "llvm.shader.op_div";
operator - :: (a: Matrix4x3) -> Matrix4x3 #intrinsic "llvm.shader.op_neg";
operator * :: (a: Matrix4x3, b: float) -> Matrix4x3 #intrinsic "llvm.shader.op_mul";
operator * :: (a: float, b: Matrix4x3) -> Matrix4x3 #intrinsic "llvm.shader.op_mul";
operator / :: (a: Matrix4x3, b: float) -> Matrix4x3 #intrinsic "llvm.shader.op_div";
operator + :: (a: Matrix4x3, b: float) -> Matrix4x3 #intrinsic "llvm.shader.op_add";
operator + :: (a: float, b: Matrix4x3) -> Matrix4x3 #intrinsic "llvm.shader.op_add";
operator - :: (a: Matrix4x3, b: float) -> Matrix4x3 #intrinsic "llvm.shader.op_sub";
operator - :: (a: float, b: Matrix4x3) -> Matrix4x3 #intrinsic "llvm.shader.op_sub";
operator += :: (a: *Matrix4x3, b: Matrix4x3) #intrinsic "llvm.shader.op_add_assign";
operator -= :: (a: *Matrix4x3, b: Matrix4x3) #intrinsic "llvm.shader.op_sub_assign";
operator *= :: (a: *Matrix4x3, b: Matrix4x3) #intrinsic "llvm.shader.op_mul_assign";
operator /= :: (a: *Matrix4x3, b: Matrix4x3) #intrinsic "llvm.shader.op_div_assign";
operator += :: (a: *Matrix4x3, b: float) #intrinsic "llvm.shader.op_add_assign";
operator -= :: (a: *Matrix4x3, b: float) #intrinsic "llvm.shader.op_sub_assign";
operator *= :: (a: *Matrix4x3, b: float) #intrinsic "llvm.shader.op_mul_assign";
operator /= :: (a: *Matrix4x3, b: float) #intrinsic "llvm.shader.op_div_assign";
operator == :: (a: Matrix4x3, b: Matrix4x3) -> bool #intrinsic "llvm.shader.op_eq";
operator != :: (a: Matrix4x3, b: Matrix4x3) -> bool #intrinsic "llvm.shader.op_ne";

// ------------------------------------------------------- common math
// Polymorphic; semantic pass restricts T to valid scalar/vector
// types per builtin. Metal names.

clamp :: (x: $T, a: T, b: T) -> T #intrinsic "llvm.shader.clamp";
min :: (a: $T, b: T) -> T #intrinsic "llvm.shader.min";
max :: (a: $T, b: T) -> T #intrinsic "llvm.shader.max";
mix :: (x: $T, y: T, a: float) -> T #intrinsic "llvm.spv.lerp";
mix :: (x: $T, y: T, a: T) -> T #intrinsic "llvm.spv.lerp";
abs :: (x: $T) -> T #intrinsic "llvm.shader.abs";
sign :: (x: $T) -> T #intrinsic "llvm.spv.sign";
floor :: (x: $T) -> T #intrinsic "llvm.floor";
ceil :: (x: $T) -> T #intrinsic "llvm.ceil";
trunc :: (x: $T) -> T #intrinsic "llvm.trunc";
round :: (x: $T) -> T #intrinsic "llvm.round";
fract :: (x: $T) -> T #intrinsic "llvm.spv.frac";
mod :: (x: $T, y: T) -> T #intrinsic "llvm.shader.mod";
step :: (edge: $T, x: T) -> T #intrinsic "llvm.shader.step";
smoothstep :: (lo: $T, hi: T, x: T) -> T #intrinsic "llvm.spv.smoothstep";
saturate :: (x: $T) -> T #intrinsic "llvm.spv.saturate";
fma :: (a: $T, b: T, c: T) -> T #intrinsic "llvm.fma";

// ------------------------------------------------------- exponential / trig
sqrt :: (x: $T) -> T #intrinsic "llvm.sqrt";
rsqrt :: (x: $T) -> T #intrinsic "llvm.spv.rsqrt";
pow :: (x: $T, y: T) -> T #intrinsic "llvm.pow";
exp :: (x: $T) -> T #intrinsic "llvm.exp";
exp2 :: (x: $T) -> T #intrinsic "llvm.exp2";
log :: (x: $T) -> T #intrinsic "llvm.log";
log2 :: (x: $T) -> T #intrinsic "llvm.log2";
sin :: (x: $T) -> T #intrinsic "llvm.sin";
cos :: (x: $T) -> T #intrinsic "llvm.cos";
tan :: (x: $T) -> T #intrinsic "llvm.tan";
asin :: (x: $T) -> T #intrinsic "llvm.asin";
acos :: (x: $T) -> T #intrinsic "llvm.acos";
atan :: (y_over_x: $T) -> T #intrinsic "llvm.atan";
atan :: (y: $T, x: T) -> T #intrinsic "llvm.atan2";
sinh :: (x: $T) -> T #intrinsic "llvm.sinh";
cosh :: (x: $T) -> T #intrinsic "llvm.cosh";
tanh :: (x: $T) -> T #intrinsic "llvm.tanh";
radians :: (degrees: $T) -> T #intrinsic "llvm.spv.radians";
degrees :: (radians: $T) -> T #intrinsic "llvm.spv.degrees";

// ------------------------------------------------------- geometric
// dot/length/distance return a scalar, so concrete overloads per
// vector type (a polymorphic form cannot name the component type).
dot :: (a: Vector2, b: Vector2) -> float #intrinsic "llvm.spv.fdot";
dot :: (a: Vector3, b: Vector3) -> float #intrinsic "llvm.spv.fdot";
dot :: (a: Vector4, b: Vector4) -> float #intrinsic "llvm.spv.fdot";
length :: (v: Vector2) -> float #intrinsic "llvm.spv.length";
length :: (v: Vector3) -> float #intrinsic "llvm.spv.length";
length :: (v: Vector4) -> float #intrinsic "llvm.spv.length";
cross :: (a: Vector3, b: Vector3) -> Vector3 #intrinsic "llvm.shader.cross";
distance :: (a: Vector2, b: Vector2) -> float #intrinsic "llvm.spv.distance";
distance :: (a: Vector3, b: Vector3) -> float #intrinsic "llvm.spv.distance";
distance :: (a: Vector4, b: Vector4) -> float #intrinsic "llvm.spv.distance";
determinant :: (m: Matrix3) -> float #intrinsic "llvm.shader.determinant";
determinant :: (m: Matrix4) -> float #intrinsic "llvm.shader.determinant";
isnan :: (x: float) -> bool #intrinsic "llvm.spv.isnan";
isinf :: (x: float) -> bool #intrinsic "llvm.spv.isinf";
dot :: (a: s32x2, b: s32x2) -> s32 #intrinsic "llvm.spv.sdot";
dot :: (a: s32x3, b: s32x3) -> s32 #intrinsic "llvm.spv.sdot";
dot :: (a: s32x4, b: s32x4) -> s32 #intrinsic "llvm.spv.sdot";
normalize :: (v: $T) -> T #intrinsic "llvm.spv.normalize";
reflect :: (i: $T, n: T) -> T #intrinsic "llvm.spv.reflect";
refract :: (i: $T, n: T, eta: float) -> T #intrinsic "llvm.spv.refract";
faceforward :: (n: $T, i: T, nref: T) -> T #intrinsic "llvm.spv.faceforward";

// ------------------------------------------------------- matrix
transpose :: (m: $T) -> T #intrinsic "llvm.matrix.transpose";
// mul() tentative (Jacky may switch to operator * later).
mul :: (m: Matrix4, v: Vector4) -> Vector4 #intrinsic "llvm.shader.mul";
mul :: (v: Vector4, m: Matrix4) -> Vector4 #intrinsic "llvm.shader.mul";
mul :: (a: Matrix4, b: Matrix4) -> Matrix4 #intrinsic "llvm.shader.mul";
mul :: (m: Matrix3, v: Vector3) -> Vector3 #intrinsic "llvm.shader.mul";
mul :: (v: Vector3, m: Matrix3) -> Vector3 #intrinsic "llvm.shader.mul";
mul :: (a: Matrix3, b: Matrix3) -> Matrix3 #intrinsic "llvm.shader.mul";

// ------------------------------------------------------- integer / bits
bit_count       :: (x: u32) -> u32 #intrinsic "llvm.ctpop";
bit_reverse     :: (x: u32) -> u32 #intrinsic "llvm.bitreverse";
find_lsb        :: (x: u32) -> s32 #intrinsic "llvm.spv.firstbitlow";
find_msb        :: (x: u32) -> s32 #intrinsic "llvm.spv.firstbituhigh";
find_msb        :: (x: s32) -> s32 #intrinsic "llvm.spv.firstbitshigh";
count_leading_zeros  :: (x: u32) -> u32 #intrinsic "llvm.ctlz";
count_trailing_zeros :: (x: u32) -> u32 #intrinsic "llvm.cttz";
bitfield_extract :: (base: u32, offset: s32, bits: s32) -> u32 #intrinsic "llvm.shader.bitfield_extract";
bitfield_extract :: (base: s32, offset: s32, bits: s32) -> s32 #intrinsic "llvm.shader.bitfield_extract";
bitfield_insert  :: (base: u32, insert: u32, offset: s32, bits: s32) -> u32 #intrinsic "llvm.shader.bitfield_insert";

// ------------------------------------------------------- packing / conversion
pack_unorm4x8   :: (v: Vector4) -> u32 #intrinsic "llvm.shader.pack_unorm4x8";
unpack_unorm4x8 :: (w: u32) -> Vector4 #intrinsic "llvm.shader.unpack_unorm4x8";
pack_snorm4x8   :: (v: Vector4) -> u32 #intrinsic "llvm.shader.pack_snorm4x8";
unpack_snorm4x8 :: (w: u32) -> Vector4 #intrinsic "llvm.shader.unpack_snorm4x8";
pack_half2x16   :: (v: Vector2) -> u32 #intrinsic "llvm.spv.packhalf2x16";
unpack_half2x16 :: (w: u32) -> Vector2 #intrinsic "llvm.spv.unpackhalf2x16";
float_bits_to_uint :: (x: float) -> u32 #intrinsic "llvm.spv.bitcast";
float_bits_to_uint :: (v: Vector4) -> u32x4 #intrinsic "llvm.spv.bitcast";
uint_bits_to_float :: (x: u32) -> float #intrinsic "llvm.spv.bitcast";
uint_bits_to_float :: (v: u32x4) -> Vector4 #intrinsic "llvm.spv.bitcast";
float_bits_to_int  :: (x: float) -> s32 #intrinsic "llvm.spv.bitcast";
int_bits_to_float  :: (x: s32) -> float #intrinsic "llvm.spv.bitcast";

// ------------------------------------------------------- select
// Scalar only; bool vectors dropped (Jacky, 2026-12-22).
select :: (cond: bool,  a: float,  b: float)  -> float #intrinsic "llvm.shader.select";

// ------------------------------------------------------- derivatives (fragment only)
dpdx :: (x: $T) -> T #intrinsic "llvm.spv.ddx";
dpdy :: (x: $T) -> T #intrinsic "llvm.spv.ddy";
fwidth :: (x: $T) -> T #intrinsic "llvm.spv.fwidth";

// ------------------------------------------------------- stage inputs
// Builtin functions (decided by Jacky 2026-12-19).
// Semantic pass enforces stage validity.
vertex_id    :: () -> u32 #intrinsic "llvm.shader.vertex_id";   // vertex
instance_id  :: () -> u32 #intrinsic "llvm.shader.instance_id";   // vertex
frag_coord   :: () -> Vector4 #intrinsic "llvm.shader.frag_coord"; // fragment
front_facing :: () -> bool #intrinsic "llvm.shader.front_facing";   // fragment
primitive_id :: () -> u32 #intrinsic "llvm.shader.primitive_id";    // fragment
dispatch_thread_id    :: () -> u32x3 #intrinsic "llvm.spv.thread.id"; // compute
workgroup_thread_id   :: () -> u32x3 #intrinsic "llvm.spv.thread.id.in.group"; // compute
workgroup_id          :: () -> u32x3 #intrinsic "llvm.spv.group.id"; // compute
workgroup_count       :: () -> u32x3 #intrinsic "llvm.spv.num.workgroups"; // compute
workgroup_thread_index :: () -> u32 #intrinsic "llvm.spv.flattened.thread.id.in.group";  // compute
simdgroup_size :: () -> u32 #intrinsic "llvm.spv.subgroup.size"; // all stages

// ------------------------------------------------------- control / kill
discard :: () #intrinsic "llvm.spv.discard";  // fragment; lowers to kill
demote  :: () #intrinsic "llvm.shader.demote";  // fragment

// ------------------------------------------------------- barriers / subgroups / atomics
// Uniformity checked in semantic pass (Jacky, 2026-12-19).
// Atomics: normal pointer = global; threadgroup atomics take a
// Threadgroup_Pointer wrapper parameter.
workgroup_barrier :: () #intrinsic "llvm.spv.group.memory.barrier.with.group.sync";
memory_barrier_storage   :: () #intrinsic "llvm.spv.device.memory.barrier";
memory_barrier_workgroup :: () #intrinsic "llvm.spv.group.memory.barrier";

simd_sum       :: (x: u32) -> u32 #intrinsic "llvm.spv.wave.reduce.sum";
simd_sum       :: (x: float) -> float #intrinsic "llvm.spv.wave.reduce.sum";
simd_min       :: (x: u32) -> u32 #intrinsic "llvm.spv.wave.reduce.umin";
simd_max       :: (x: u32) -> u32 #intrinsic "llvm.spv.wave.reduce.umax";
simd_ballot    :: (cond: bool) -> u32x4 #intrinsic "llvm.spv.subgroup.ballot";
simd_broadcast :: (x: u32, lane: u32) -> u32 #intrinsic "llvm.spv.wave.readlane";
simd_broadcast_first :: (x: u32) -> u32 #intrinsic "llvm.spv.wave.readlane.first";
quad_shuffle_x :: (x: float) -> float #intrinsic "llvm.spv.quad.read.across.x";
quad_shuffle_y :: (x: float) -> float #intrinsic "llvm.spv.quad.read.across.y";

atomic_add      :: (ptr: *u32, v: u32) -> u32 #intrinsic "llvm.shader.atomic_add";
atomic_add      :: (ptr: *s32, v: s32) -> s32 #intrinsic "llvm.shader.atomic_add";
atomic_add      :: (ptr: *float, v: float) -> float #intrinsic "llvm.shader.atomic_add";
atomic_min      :: (ptr: *u32, v: u32) -> u32 #intrinsic "llvm.shader.atomic_min";
atomic_max      :: (ptr: *u32, v: u32) -> u32 #intrinsic "llvm.shader.atomic_max";
atomic_and      :: (ptr: *u32, v: u32) -> u32 #intrinsic "llvm.shader.atomic_and";
atomic_or       :: (ptr: *u32, v: u32) -> u32 #intrinsic "llvm.shader.atomic_or";
atomic_xor      :: (ptr: *u32, v: u32) -> u32 #intrinsic "llvm.shader.atomic_xor";
atomic_exchange :: (ptr: *u32, v: u32) -> u32 #intrinsic "llvm.shader.atomic_exchange";
atomic_add      :: (ptr: Threadgroup_Pointer(u32), v: u32) -> u32 #intrinsic "llvm.shader.atomic_add";
atomic_min      :: (ptr: Threadgroup_Pointer(u32), v: u32) -> u32 #intrinsic "llvm.shader.atomic_min";
atomic_max      :: (ptr: Threadgroup_Pointer(u32), v: u32) -> u32 #intrinsic "llvm.shader.atomic_max";
atomic_and      :: (ptr: Threadgroup_Pointer(u32), v: u32) -> u32 #intrinsic "llvm.shader.atomic_and";
atomic_or       :: (ptr: Threadgroup_Pointer(u32), v: u32) -> u32 #intrinsic "llvm.shader.atomic_or";
atomic_xor      :: (ptr: Threadgroup_Pointer(u32), v: u32) -> u32 #intrinsic "llvm.shader.atomic_xor";
atomic_exchange :: (ptr: Threadgroup_Pointer(u32), v: u32) -> u32 #intrinsic "llvm.shader.atomic_exchange";

// ------------------------------------------------------- textures
// Handles are root-struct fields (Jacky, 2026-12-19), or fetched
// by index from the descriptor heaps bound at argument-table
// indices 1 (textures) and 2 (samplers), NoGraphicsAPI-style:
// gpu_texture(index) / gpu_sampler(index). No bounds check; an
// out-of-range index is undefined, same as the reference.
gpu_texture :: (index: u32, $READ_WRITE := false) -> Texture_2D(READ_WRITE) #intrinsic "llvm.shader.gpu_texture";
gpu_sampler :: (index: u32) -> Sampler #intrinsic "llvm.shader.gpu_sampler";
sample :: (tex: Texture_2D, smp: Sampler, uv: Vector2) -> Vector4 #intrinsic "llvm.spv.resource.sample";
sample_bias :: (tex: Texture_2D, smp: Sampler, uv: Vector2, bias: float) -> Vector4 #intrinsic "llvm.spv.resource.samplebias";
sample_lod :: (tex: Texture_2D, smp: Sampler, uv: Vector2, lod: float) -> Vector4 #intrinsic "llvm.spv.resource.samplelevel";
sample_grad :: (tex: Texture_2D, smp: Sampler, uv: Vector2, ddx: Vector2, ddy: Vector2) -> Vector4 #intrinsic "llvm.spv.resource.samplegrad";
texel_fetch :: (tex: Texture_2D, coord: s32x2, lod: s32) -> Vector4 #intrinsic "llvm.spv.resource.load.level";
texel_fetch :: (tex: Texture_2D(true), coord: s32x2) -> Vector4 #intrinsic "llvm.spv.resource.load";
texture_store :: (tex: Texture_2D(true), coord: s32x2, value: Vector4) #intrinsic "llvm.spv.resource.store";
texture_size :: (tex: Texture_2D, lod: s32) -> s32x2 #intrinsic "llvm.spv.resource.getdimensions.xy";
texture_size :: (tex: Texture_2D(true)) -> s32x2 #intrinsic "llvm.shader.rw_texture_size";
texture_levels :: (tex: Texture_2D) -> s32 #intrinsic "llvm.shader.texture_levels";

#scope_module

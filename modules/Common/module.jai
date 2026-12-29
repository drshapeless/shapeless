s32x2 :: struct {
    x, y: s32;
}

s32x3 :: struct {
    x, y, z: s32;
    #overlay (x) xy: s32x2;
    #overlay (y) yz: s32x2;
}

s32x4 :: struct {
    x, y, z, w: s32;
    #overlay (x) xy: s32x2;
    #overlay (y) yz: s32x2;
    #overlay (z) zw: s32x2;
    #overlay (x) xyz: s32x3;
    #overlay (y) yzw: s32x3;
}

u32x2 :: struct {
    x, y: u32;
}

u32x3 :: struct {
    x, y, z: u32;
    #overlay (x) xy: u32x2;
    #overlay (y) yz: u32x2;
}

u32x4 :: struct {
    x, y, z, w: u32;
    #overlay (x) xy: u32x2;
    #overlay (y) yz: u32x2;
    #overlay (z) zw: u32x2;
    #overlay (x) xyz: u32x3;
    #overlay (y) yzw: u32x3;
}

s64x2 :: struct {
    x, y: s64;
}

s64x3 :: struct {
    x, y, z: s64;
    #overlay (x) xy: s64x2;
    #overlay (y) yz: s64x2;
}

u64x2 :: struct {
    x, y: u64;
}

u64x3 :: struct {
    x, y, z: u64;
    #overlay (x) xy: u64x2;
    #overlay (y) yz: u64x2;
}

// Jai has no float16 type; distinct u16 storage. The shader
// compiler lowers these to MSL half / SPIR-V float16.
float16 :: #type,distinct u16;

float16x2 :: struct {
    x, y: float16;
}

float16x3 :: struct {
    x, y, z: float16;
    #overlay (x) xy: float16x2;
    #overlay (y) yz: float16x2;
}

float16x4 :: struct {
    x, y, z, w: float16;
    #overlay (x) xy: float16x2;
    #overlay (y) yz: float16x2;
    #overlay (z) zw: float16x2;
    #overlay (x) xyz: float16x3;
    #overlay (y) yzw: float16x3;
}

bool2 :: struct {
    x, y: bool;
}

bool3 :: struct {
    x, y, z: bool;
    #overlay (x) xy: bool2;
    #overlay (y) yz: bool2;
}

bool4 :: struct {
    x, y, z, w: bool;
    #overlay (x) xy: bool2;
    #overlay (y) yz: bool2;
    #overlay (z) zw: bool2;
    #overlay (x) xyz: bool3;
    #overlay (y) yzw: bool3;
}

Math :: #import "Math";

// Host versions of the shader pack/unpack builtins. x is the
// least significant byte, matching GLSL/MSL pack_unorm4x8.
pack_unorm4x8 :: (v: Math.Vector4) -> u32 {
    pack_component :: (c: float) -> u32 {
        if c <= 0 return 0;
        if c >= 1 return 255;
        return cast(u32) (c * 255.0 + 0.5);
    }
    return pack_component(v.x)
         | (pack_component(v.y) << 8)
         | (pack_component(v.z) << 16)
         | (pack_component(v.w) << 24);
}

unpack_unorm4x8 :: (w: u32) -> Math.Vector4 {
    return .{
        cast(float) ( w        & 0xFF) / 255.0,
        cast(float) ((w >>  8) & 0xFF) / 255.0,
        cast(float) ((w >> 16) & 0xFF) / 255.0,
        cast(float) ((w >> 24) & 0xFF) / 255.0,
    };
}

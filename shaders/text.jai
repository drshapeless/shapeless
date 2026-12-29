#import "Shader";

// Blend glyph bitmaps into the draw texture, one workgroup stack
// per glyph: threadgroup 8x8, grid z is the glyph index, each
// thread blends one pixel. Premultiplied throughout, so color
// glyphs (premultiplied BGRA8) and tinted alpha glyphs take the
// same path. Overlapping glyphs race on the read-modify-write;
// bounded to edge pixels, accepted for now.

// Mirrors Font's Glyph_Draw, packed layout.
Glyph_Draw :: struct {
    data:      *u8;
    origin:    s32x2;
    extent:    u32x2;
    is_color:  bool;
    _padding:  u8;
    _padding1: u16;
    color:     u32;
}

Root :: struct {
    draws:         *Glyph_Draw;
    texture_index: u32;
}

using args: *Root; @root

cs_main_threadgroup_size :: u32x3.{8, 8, 1};

cs_main :: () {
    id := dispatch_thread_id();
    draw := draws[id.z];
    if id.x >= draw.extent.x || id.y >= draw.extent.y return;

    coord := s32x2.{draw.origin.x + xx id.x, draw.origin.y + xx id.y};
    tex := gpu_texture(texture_index, true);
    size := texture_size(tex);
    if coord.x < 0 || coord.y < 0 || coord.x >= size.x || coord.y >= size.y return;

    src: Vector4;
    if draw.is_color {
        i := (id.y * draw.extent.x + id.x) * 4;
        src = Vector4.{xx draw.data[i + 2], xx draw.data[i + 1],
                       xx draw.data[i], xx draw.data[i + 3]} / 255.0;
    } else {
        alpha := cast(float) draw.data[id.y * draw.extent.x + id.x] / 255.0;
        src = unpack_unorm4x8(draw.color) * alpha;
    }

    dst := texel_fetch(tex, coord);
    texture_store(tex, coord, src + dst * (1.0 - src.w));
} @compute

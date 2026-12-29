#import "Shader";

// Blit the draw texture to the swapchain: fullscreen triangle,
// pixel-exact texel_fetch, no vertex buffer, no sampler.
// Assumes draw texture and swapchain have the same extent;
// frag_coord is framebuffer pixels, origin top-left, matching
// texel coordinates, so the copy is identity either way up.
Root :: struct {
    texture_index: u32;
}

using args: *Root; @root

Vertex_Out :: struct {
    position: Vector4; @position
}

vs_main :: () -> Vertex_Out {
    id := vertex_id();
    x := ifx id == 1 then 3.0 else -1.0;
    y := ifx id == 2 then 3.0 else -1.0;
    out: Vertex_Out;
    out.position = .{x, y, 0.0, 1.0};
    return out;
} @vertex

fs_main :: () -> Vector4 {
    p := frag_coord();
    coord := s32x2.{cast(s32) p.x, cast(s32) p.y};
    return texel_fetch(gpu_texture(texture_index), coord, 0);
} @fragment

#import "Shader";

Vertex :: struct {
    position: Vector2;
    color: u32;
}

Root :: struct {
    vertices: *Vertex;
}

using args: *Root; @root

Vertex_Out :: struct {
    position: Vector4; @position
    color: u32;
}

vs_main :: () -> Vertex_Out {
    vtx := vertices[vertex_id()];
    out: Vertex_Out;
    out.position = .{vtx.position.x, vtx.position.y, 0, 1.0};
    out.color = vtx.color;
    return out;
} @vertex

fs_main :: (input: Vertex_Out) -> Vector4 {
    return unpack_unorm4x8(input.color);
} @fragment

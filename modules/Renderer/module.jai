init_renderer :: (window: Window, swapchain: Swapchain) -> Renderer {
    renderer: Renderer;

    // PSOs and the font are shared by every window; only the
    // first renderer loads them. deinit_renderer_shared frees
    // them once, after the last renderer is gone.
    if !renderer_shared_initialized {
        pso_triangle = load_graphics_shader("triangle");
        pso_blit = load_graphics_shader("blit");
        pso_text = load_compute_shader("text", .{8, 8, 1});
        init_font();
        renderer_shared_initialized = true;
    }

    renderer.window = window;
    renderer.scale = get_window_scale(window);
    renderer.frames_on_flight = get_frames_on_flight(swapchain);

    // 4MB
    renderer.frame_arena_memory = gpu_alloc(renderer.frames_on_flight * 4 * 1024 * 1024);

    renderer.frame_arenas = NewArray(renderer.frames_on_flight, GPU_Arena);

    for * renderer.frame_arenas {
        a := gpu_sub_allocation(renderer.frame_arena_memory, it_index * 4 * 1024 * 1024, 4 * 1024 * 1024);
        init(it, a);
    }

    renderer.frame_command_pools = NewArray(renderer.frames_on_flight, Command_Pool);
    for * renderer.frame_command_pools {
        it.* = create_command_pool();
    }

    // 64MB, GPU-only: the draw texture lives here.
    renderer.draw_texture_heap = create_texture_heap(64 * 1024 * 1024, false);

    renderer.draw_texture_descriptor_heap = create_texture_descriptor_heap(1);
    renderer.frame_timeline = create_timeline_semaphore(0);

    create_draw_texture(*renderer, get_window_extent(window));
    return renderer;
}

deinit_renderer :: (renderer: *Renderer) {
    // PSOs and font are shared state, freed by
    // deinit_renderer_shared, not here.
    wait_timeline(.{renderer.frame_timeline, renderer.frame_timeline_value});
    destroy_render_view(renderer.draw_texture_view);
    destroy_texture(renderer.draw_texture);
    destroy_texture_heap(renderer.draw_texture_heap);
    destroy_texture_descriptor_heap(renderer.draw_texture_descriptor_heap);
    destroy_timeline_semaphore(renderer.frame_timeline);
    gpu_free(renderer.frame_arena_memory);
    array_free(renderer.frame_arenas);

    for renderer.frame_command_pools {
        destroy_command_pool(it);
    }

    array_free(renderer.frame_command_pools);
    array_free(renderer.text_draws);
    array_free(renderer.rect_vertices);
}

// Free the shared PSOs and font. Call once at exit, after every
// renderer is deinited and before gpu_deinit.
deinit_renderer_shared :: () {
    if !renderer_shared_initialized return;
    destroy_pso(pso_triangle);
    destroy_pso(pso_blit);
    destroy_pso(pso_text);
    deinit_font();
    renderer_shared_initialized = false;
}

frame_arena :: (renderer: *Renderer) -> *GPU_Arena {
    return *renderer.frame_arenas[renderer.frame_counter % renderer.frames_on_flight];
}

frame_allocator :: (renderer: *Renderer) -> GPU_Allocator {
    return .{proc = arena_allocator_proc, data = frame_arena(renderer)};
}

frame_command_pool :: (renderer: *Renderer) -> *Command_Pool {
    // The slot's previous frame must finish before its pool and
    // arena are reused; each submit signals frame_timeline once.
    frames := renderer.frames_on_flight;
    if renderer.frame_counter >= frames {
        wait_timeline(.{renderer.frame_timeline,
                        cast(u64) (renderer.frame_counter - frames + 1)});
    }
    return *renderer.frame_command_pools[renderer.frame_counter % frames];
}

// One per window. Fat struct, returned by value like Swapchain;
// pass *Renderer to every function. Do not move it while frames
// are in flight: frame arenas hold pointers into frame_arenas.
Renderer :: struct {
    // Logical coordinates everywhere above this layer; scale
    // converts to framebuffer pixels for the draw texture and
    // glyph rasterization. Refreshed on resize (a scale change
    // sets the window resized flag).
    window:               Window;
    scale:                float;

    frame_counter:        s64;
    frames_on_flight:     s64;
    frame_command_pools:  [] Command_Pool;

    frame_arenas:         [] GPU_Arena;
    frame_arena_memory:   GPU_Allocation;

    draw_texture_heap:    Texture_Heap;
    draw_texture:         Texture;
    draw_texture_view:    Render_View;

    // False when the draw texture is (re)created; the frame loop
    // records initialize_texture and sets it before first use.
    draw_texture_is_initialized: bool;

    // Descriptor 0 is always the draw texture.
    draw_texture_descriptor_heap: Texture_Descriptor_Heap;

    // Signaled once per submitted frame; resize waits on it before
    // reusing the draw texture heap memory.
    frame_timeline:       Timeline_Semaphore;
    frame_timeline_value: u64;

    text_draws: [..] Glyph_Draw;
    rect_vertices: [..] Vertex;
}

// Shared by all windows, loaded once by the first init_renderer.
pso_triangle: PSO;
pso_blit:     PSO;
pso_text:     PSO;
renderer_shared_initialized: bool;

load_graphics_shader :: (name: string) -> PSO {
    auto_release_temp();
    #if OS == .MACOS {
        bytes := read_entire_file(tprint("shaders/%.metallib", name),, temp);

    } else #if OS == .LINUX {
        bytes := read_entire_file(tprint("shaders/%.spv", name),, temp);
    }

    desc: Graphics_PSO_Desc;
    desc.vertex = .{
        code = xx bytes,
        entry_point = "vs_main",
    };
    desc.fragment = .{
        code = xx bytes,
        entry_point = "fs_main",
    };
    desc.color_targets[0].format = .BGRA8_UNORM;

    return create_graphics_pso(desc);
}

load_compute_shader :: (name: string, threadgroup_size: u32x3) -> PSO {
    auto_release_temp();
    #if OS == .MACOS {
        bytes := read_entire_file(tprint("shaders/%.metallib", name),, temp);

    } else #if OS == .LINUX {
        bytes := read_entire_file(tprint("shaders/%.spv", name),, temp);
    }

    stage: Shader_Stage;
    stage.code = xx bytes;
    stage.entry_point = "cs_main";
    stage.threadgroup_size = threadgroup_size;

    return create_compute_pso(stage);
}

// Matches the triangle shader's Vertex. Color is per-vertex so
// rects of different colors batch into one draw.
Vertex :: struct {
    point: Vector2;
    color: u32;
}

// Call once per frame before allocating from the frame arena.
// The ring guarantees the GPU is done with this arena's last use.
reset_frame_arena :: (renderer: *Renderer) {
    reset(frame_arena(renderer));
}

draw_triangle :: (renderer: *Renderer, command_buffer: *Command_Buffer, vertices: [] Vertex, color: Vector4) {
    packed := pack_unorm4x8(color);
    for *vertices it.color = packed;
    draw_vertices(renderer, command_buffer, vertices);
}

// One draw for a vertex list, copied into the frame arena.
draw_vertices :: (renderer: *Renderer, command_buffer: *Command_Buffer, vertices: [] Vertex) {
    if !vertices.count return;
    gpu_push_allocator(frame_allocator(renderer));
    Root :: struct {
        vertices: GPU_Pointer;
    }

    root, root_allocation := gpu_new(Root);

    gpu_vertices, gpu_vertices_allocation := gpu_new_array(vertices.count, Vertex, false);
    memcpy(gpu_vertices.data, vertices.data, size_of(Vertex) * vertices.count);

    root.vertices = gpu_vertices_allocation.gpu;

    draw(command_buffer, root_allocation.gpu, xx vertices.count);
}

// Rect batch: add_rect appends six vertices, flush_rects issues
// one draw for all of them. Coordinates and extent are logical
// points, origin top-left; NDC is scale-invariant, so no scale
// is applied here -- the pixel viewport does the conversion.
// Caller owns the
// render pass, PSO, viewport, and barriers, as with draw_text.
// The vertex array is kept and reset per flush, like text_draws.
add_rect :: (renderer: *Renderer, x: s32, y: s32, width: s32, height: s32,
             extent: u32x2, color: Vector4) {
    // Both backends present a top-left origin viewport (Metal
    // flips in the backend), so NDC -1 is the top on both.
    to_ndc :: (px: s32, py: s32, extent: u32x2) -> Vector2 {
        y := cast(float) py / cast(float) extent.y * 2 - 1;
        return .{
            cast(float) px / cast(float) extent.x * 2 - 1,
            y,
        };
    }

    packed := pack_unorm4x8(color);
    corners: [6] Vector2;
    corners[0] = to_ndc(x, y, extent);
    corners[1] = to_ndc(x + width, y, extent);
    corners[2] = to_ndc(x, y + height, extent);
    corners[3] = to_ndc(x + width, y, extent);
    corners[4] = to_ndc(x + width, y + height, extent);
    corners[5] = to_ndc(x, y + height, extent);
    for corners array_add(*renderer.rect_vertices, .{point = it, color = packed});
}

flush_rects :: (renderer: *Renderer, command_buffer: *Command_Buffer) {
    defer renderer.rect_vertices.count = 0;
    draw_vertices(renderer, command_buffer, renderer.rect_vertices);
}

// extent is logical points; the texture is framebuffer pixels.
create_draw_texture :: (renderer: *Renderer, extent: u32x2) {
    pixels := pixel_extent(renderer, extent);
    ok, texture := create_texture(*renderer.draw_texture_heap, .{
        format = .BGRA8_UNORM,
        extent = {pixels.x, pixels.y, 1},
        usage = .SAMPLED | .STORAGE | .COLOR_ATTACHMENT,
    });
    assert(ok);
    renderer.draw_texture = texture;
    renderer.draw_texture_is_initialized = false;
    renderer.draw_texture_view = create_render_view(renderer.draw_texture);
    write_texture_descriptor(*renderer.draw_texture_descriptor_heap, 0, renderer.draw_texture, .SAMPLED, .{});
}

pixel_extent :: (renderer: *Renderer, extent: u32x2) -> u32x2 {
    return .{
        xx floor(cast(float) extent.x * renderer.scale + 0.5),
        xx floor(cast(float) extent.y * renderer.scale + 0.5),
    };
}

// Call when window_was_resized, before recording the frame.
// extent is logical points; scale is re-read because a scale
// change alone also sets the resized flag.
resize_draw_texture :: (renderer: *Renderer, extent: u32x2) {
    if extent.x == 0 || extent.y == 0 return;
    renderer.scale = get_window_scale(renderer.window);
    pixel := pixel_extent(renderer, extent);
    if pixel.x == renderer.draw_texture.width && pixel.y == renderer.draw_texture.height return;

    // The new texture reuses the same heap memory, so every frame
    // still blitting from the old one must finish first.
    wait_timeline(.{renderer.frame_timeline, renderer.frame_timeline_value});

    destroy_render_view(renderer.draw_texture_view);
    destroy_texture(renderer.draw_texture);
    renderer.draw_texture_heap.current_offset = 0;

    create_draw_texture(renderer, extent);
}

next_frame_completion :: (renderer: *Renderer) -> Timeline_Point {
    renderer.frame_timeline_value += 1;
    return .{renderer.frame_timeline, renderer.frame_timeline_value};
}

// Blit a texture to a render view, pixel for pixel. The source is
// an index into the texture descriptor heap the caller has set;
// source and destination must have the same extent. The caller
// barriers the source ready for fragment read before calling.
blit :: (renderer: *Renderer, command_buffer: *Command_Buffer, source_index: u32, destination: Render_View, extent: u32x2) {
    render_desc: Rendering_Desc;
    render_desc.colors[0].render_view = destination;
    render_desc.colors[0].load = .DISCARD;

    begin_render_pass(command_buffer, render_desc);
    bind_pso(command_buffer, *pso_blit);
    set_viewport(command_buffer, .{x = 0, y = 0, width = xx extent.x, height = xx extent.y, min_depth = 0, max_depth = 1});
    set_scissor(command_buffer, .{x = 0, y = 0, width = extent.x, height = extent.y});
    set_cull_mode(command_buffer, .NONE);

    gpu_push_allocator(frame_allocator(renderer));
    Root :: struct {
        texture_index: u32;
    }
    root, root_allocation := gpu_new(Root);
    root.texture_index = source_index;

    draw(command_buffer, root_allocation.gpu, 3);

    end_render_pass(command_buffer);
}

Text_Style :: struct {
    color:      u32; // pack_unorm4x8
    font_style: Font_Style;
    size:       float = 18; // logical points
}

// Append one run of same-style text; no GPU work happens here.
// Position is the top-left of the line box, in logical points.
// Glyphs are rasterized at size * scale and placed at pixel
// positions in the draw texture; the returned advance is
// logical, so the caller can place the next run. No wrapping:
// the caller owns layout, so text is one visual line.
draw_text :: (renderer: *Renderer, text: string, position: s32x2, style: Text_Style) -> s32x2 {
    auto_release_temp();
    set_font_style(style.font_style);
    set_font_size(style.size * renderer.scale);

    // Temp allocator + auto_release_temp above reclaim lines/draws;
    // destroy_line still runs for the macOS CTLine release, under
    // temp context so the Linux free is a temp free.
    lines := get_visual_lines(text, 0xFFFF_FFFF,, temp);
    defer for lines destroy_line(it,, temp);
    if !lines.count return .{0, 0};

    pixel_position := s32x2.{
        xx floor(cast(float) position.x * renderer.scale + 0.5),
        xx floor(cast(float) position.y * renderer.scale + 0.5),
    };
    draws, advance := get_draws(lines[0], pixel_position,, temp);

    for * draws {
        it.color = style.color;
        array_add(*renderer.text_draws, it.*);
    }

    return .{
        xx floor(cast(float) advance.x / renderer.scale + 0.5),
        xx floor(cast(float) advance.y / renderer.scale + 0.5),
    };
}

// One compute dispatch for everything appended since the last
// flush, blending into the draw texture. The caller barriers
// the draw texture ready for compute read/write before calling,
// and for fragment read after.
flush_text :: (renderer: *Renderer, command_buffer: *Command_Buffer) {
    if !renderer.text_draws.count return;
    defer renderer.text_draws.count = 0;

    max_extent: u32x2;
    for renderer.text_draws {
        if it.extent.x > max_extent.x max_extent.x = it.extent.x;
        if it.extent.y > max_extent.y max_extent.y = it.extent.y;
    }

    gpu_push_allocator(frame_allocator(renderer));
    gpu_draws, draws_allocation := gpu_new_array(renderer.text_draws.count, Glyph_Draw, false);
    memcpy(gpu_draws.data, renderer.text_draws.data, size_of(Glyph_Draw) * renderer.text_draws.count);

    Root :: struct {
        draws:         GPU_Pointer;
        texture_index: u32;
    }
    root, root_allocation := gpu_new(Root);
    root.draws = draws_allocation.gpu;
    root.texture_index = 0;

    bind_pso(command_buffer, *pso_text);
    set_texture_descriptor_heap(command_buffer, renderer.draw_texture_descriptor_heap);
    dispatch(command_buffer, root_allocation.gpu, .{
        (max_extent.x + 7) / 8,
        (max_extent.y + 7) / 8,
        xx renderer.text_draws.count,
    });
}

#import "GPU";
#import "Window_Framework";
#import "File";
#import "Basic";
#import "Math";
#import "Common";
#import "Font";

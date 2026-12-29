// Not using a fully generated Metal binding greatly reduce compile
// time and lsp performance. At the current state, write all the Metal
// stuff in objc.

// Since there is no binding at all. All objc id object are just *void.

// For release, instead of creating a lot of different release
// function that wrapped a call to release to an NSObject, I just
// include the CFRelease from CoreFoundation.

// On the metal command buffer behaviour, it is kind of ridiculous
// that the recommended way of using a command buffer is by pairing
// one command buffer among N command allocators. A WTF moment for me.
// We are not making use of that, instead we are going to allocate one
// command buffer per pool(command allocator).

gpu_init :: () -> bool {
    metal_gpu_context.device = get_metal_device();
    ok := metal_init();
    if !ok return false;

    context.gpu_allocator = .{proc = metal_allocator_proc, data = null};
    return true;
}

gpu_deinit :: () {
    metal_deinit();
}

GPU_Allocation :: struct {
    cpu:          *void;
    gpu:          GPU_Pointer;
    size:         u64;
    buffer:       *void;
    offset:       u64;
    is_root:      bool;
    host_visible: bool;
    _padding0:    u16;
    _padding1:    u32;
}

Texture :: struct {
    format:                  Format;
    width:                   u32;
    height:                  u32;
    depth:                   u32;
    #overlay (width) extent: u32x3;

    layer_count:             u32;
    type:                    Texture_Type;
    _padding0:               u8;
    _padding1:               u16;

    handle:                  *void; // MTLTexture
    resource_id:             u64;
}

Texture_Heap :: struct {
    size:           u64;
    current_offset: u64;
    heap:           *void; // MTLHeap
    host_visible:   bool;
}

Texture_Descriptor_Heap :: struct {
    texture_view_pool: *void; // MTLTextureViewPool
    base_resource_id:  u64;
    allocation:        GPU_Allocation;
}

// There is no sampler heap in Metal, so we manage it on host
Sampler_Descriptor_Heap :: struct {
    sampler_resource_ids: [] u64;
    allocation:           GPU_Allocation;
}

// There is a GPU only event in Metal that is MTLEvent, but that value
// cannot be read from CPU, making it have no counter part in Vulkan,
// therefore we don't have access to such a thing in this API.
Timeline_Semaphore :: struct {
    shared_event: *void; // MTLSharedEvent
}

Command_Pool :: struct {
    command_allocator: *void; // MTL4CommandAllocator
    command_buffer: Command_Buffer;
}

Command_Buffer :: struct {
    handle:          *void; // MTL4CommandBuffer
    render_encoder:  *void; // MTL4RenderCommandEncoder
    compute_encoder: *void; // MTL4ComputeCommandEncoder
    current_pso:     *PSO;
}

Render_View :: struct {
    handle: *void; // MTLTexture, possibly a view of one mip/slice
}

// Fat struct: the caller owns it, copies are snapshots.
// Layout must match metal_impl.m, which wants the NSWindow
// pointer, so window here is resolved from the Window index
// at create time, not the index itself.
Swapchain :: struct {
    window:           *void; // *NSWindow
    layer:            *void; // CAMetalLayer
    frames_on_flight: u64;
}

create_swapchain :: (window: Window) -> Swapchain {
    swapchain: Swapchain;
    swapchain.window = get_nswindow(window);
    metal_swapchain_init(*swapchain);
    return swapchain;
}

destroy_swapchain :: (swapchain: Swapchain) {
    if !swapchain.layer return;
    metal_swapchain_deinit(*swapchain);
}

Swapchain_Frame :: struct {
    drawable:    *void; // CAMetalDrawable
    render_view: Render_View;
    extent:      u32x2;
}

Depth_Stencil_State :: struct {
    handle: *void; // MTLDepthStencilState
}

PSO :: struct {
    render:         *void; // MTLRenderPipelineState
    compute:        *void; // MTLComputePipelineState
    threads:        u64x3 = {1, 1, 1};
    object_threads: u64x3 = {1, 1, 1};
}

get_frames_on_flight :: inline (swapchain: Swapchain) -> s64 {
    return xx swapchain.frames_on_flight;
}

get_texture_size_align :: (desc: Texture_Desc, host_visible: bool) -> size:u64, align:u64 {
    size, align: u64;
    get_texture_size_align(*desc, host_visible, *size, *align);

    return size, align;
}

create_texture_heap :: (size: u64, host_visible: bool) -> Texture_Heap {
    metal_heap := create_metal_heap(size, host_visible);

    add_resident(metal_heap);

    return .{
        size = size,
        current_offset = 0,
        heap = metal_heap,
        host_visible = host_visible,
    };
}

destroy_texture_heap :: (texture_heap: Texture_Heap) {
    remove_resident(texture_heap.heap);
    CFRelease(texture_heap.heap);
}

create_texture_descriptor_heap :: (size: u64) -> Texture_Descriptor_Heap {
    heap: Texture_Descriptor_Heap;

    heap.texture_view_pool = create_metal_texture_view_pool(size, *heap.base_resource_id);
    heap.allocation = metal_allocate(8, true);
    heap.allocation.cpu.(*u64).* = heap.base_resource_id;

    return heap;
}

destroy_texture_descriptor_heap :: (heap: Texture_Descriptor_Heap) {
    CFRelease(heap.texture_view_pool);
    remove_resident(heap.allocation.buffer);
    CFRelease(heap.allocation.buffer);
}

write_texture_descriptor :: (heap: *Texture_Descriptor_Heap, index: u32, texture: Texture, descriptor_type: Texture_Descriptor_Type, desc: Texture_Descriptor_Desc) {
    write_metal_texture_view(heap.texture_view_pool, xx index, texture.handle, *desc);
}

copy_texture_descriptor :: (source: *Texture_Descriptor_Heap, source_index: u32, destination: *Texture_Descriptor_Heap, destination_index: u32, count: u32) {
    copy_metal_texture_view(source.texture_view_pool, xx source_index, destination.texture_view_pool, xx destination_index, xx count);
}

set_texture_descriptor_heap :: (command_buffer: *Command_Buffer, heap: Texture_Descriptor_Heap) {
    set_address_at_index(heap.allocation.gpu, 1);
}

create_sampler_descriptor_heap :: (capacity: u64) -> Sampler_Descriptor_Heap {
    heap: Sampler_Descriptor_Heap;

    heap.allocation = metal_allocate(capacity * 8, true);
    heap.sampler_resource_ids = .{count = xx capacity, data = heap.allocation.cpu};

    return heap;
}

set_sampler_descriptor_heap :: (command_buffer: *Command_Buffer, heap: Sampler_Descriptor_Heap) {
    set_address_at_index(heap.allocation.gpu, 2);
}

destroy_sampler_descriptor_heap :: (heap: Sampler_Descriptor_Heap) {
    remove_resident(heap.allocation.buffer);
    CFRelease(heap.allocation.buffer);
}

// Since there are finite number of sampler, we cache all created sampler.
write_sampler_descriptor :: (heap: *Sampler_Descriptor_Heap, index: u32, desc: Sampler_Desc) {
    sampler: Sampler;
    for all_created_samplers {
        equal := memcmp(*it.desc, *desc, size_of(Sampler_Desc)) == 0;
        if equal {
            sampler = it;
            break;
        }
    }
    if !sampler.handle {
        sampler.handle = create_metal_sampler_state(*desc, *sampler.resource_id);
        sampler.desc = desc;
        array_add(*all_created_samplers, sampler);
    }

    heap.sampler_resource_ids[index] = sampler.resource_id;
}

copy_sampler_descriptors :: (source: *Sampler_Descriptor_Heap, source_index: u32, destination: *Sampler_Descriptor_Heap, destination_index: u32, count: u32) {
    // Should I check the bound here? Or crash the program.
    dest := destination.sampler_resource_ids.data + destination_index;
    src  := source.sampler_resource_ids.data + source_index;
    memcpy(dest, src, 8 * count);
}

create_texture :: (texture_heap: *Texture_Heap, desc: Texture_Desc) -> bool, Texture {
    size, align := get_texture_size_align(desc, texture_heap.host_visible);

    next_offset := Align(texture_heap.current_offset, align);

    if next_offset + size > texture_heap.size {
        log("The current texture heap is full. remaining size = %; requested size plus alignment = %;", texture_heap.size - texture_heap.current_offset, next_offset + size - texture_heap.current_offset);
        return false, {};
    }
    defer texture_heap.current_offset = next_offset + size;

    texture: Texture;
    texture.format = desc.format;
    texture.extent = desc.extent;
    texture.layer_count = desc.layer_count;
    texture.type = desc.type;
    texture.handle = create_metal_texture(texture_heap.heap, next_offset, texture_heap.host_visible, *desc);
    texture.resource_id = get_metal_texture_resource_id(texture.handle);

    return true, texture;
}

destroy_texture :: (texture: Texture) {
    CFRelease(texture.handle);
}

// Metal has no image layouts; present for API parity with Vulkan,
// where this records UNDEFINED -> GENERAL before first use.
initialize_texture :: (command_buffer: *Command_Buffer, texture: Texture) {
    assert(command_buffer != null);
    assert(texture.handle != null);
}

create_command_pool :: () -> Command_Pool {
    pool: Command_Pool;
    pool.command_allocator = create_metal_command_allocator();
    pool.command_buffer.handle = create_metal_command_buffer();
    return pool;
}

destroy_command_pool :: (command_pool: Command_Pool) {
    CFRelease(command_pool.command_allocator);
    CFRelease(command_pool.command_buffer.handle);
}

reset_command_pool :: (command_pool: Command_Pool) {
    reset_metal_command_allocator(command_pool.command_allocator);
}

begin_commands :: (command_pool: *Command_Pool) -> *Command_Buffer {
    reset_metal_command_allocator(command_pool.command_allocator);
    begin_metal_command_buffer(command_pool.command_buffer.handle, command_pool.command_allocator);

    return *command_pool.command_buffer;
}

end_commands :: (command_buffer: *Command_Buffer) {
    if command_buffer.compute_encoder {
        end_encoder(command_buffer.compute_encoder);
        command_buffer.compute_encoder = null;
    }
    if command_buffer.render_encoder {
        log("end_commands is called before end_render_pass");
    }
    end_metal_command_buffer(command_buffer.handle);
}

submit :: (command_buffers: [] *Command_Buffer, waits: [] Timeline_Point = [], signals: [] Timeline_Point = []) {
    for waits {
        queue_wait_event(it.semaphore.shared_event, it.value);
    }

    metal_command_buffers := to_metal_command_buffers(command_buffers);
    commit_command_buffers(metal_command_buffers);

    for signals {
        queue_signal_event(it.semaphore.shared_event, it.value);
    }
}

create_timeline_semaphore :: (initial_value: u64) -> Timeline_Semaphore {
    timeline_semaphore: Timeline_Semaphore;
    timeline_semaphore.shared_event = create_metal_shared_event(initial_value);

    return timeline_semaphore;
}

destroy_timeline_semaphore :: (timeline_semaphore: Timeline_Semaphore) {
    CFRelease(timeline_semaphore.shared_event);
}

get_timeline_semaphore_value :: (timeline_semaphore: Timeline_Semaphore) -> u64 {
    return get_metal_shared_event_value(timeline_semaphore.shared_event);
}

wait_timeline :: (point: Timeline_Point, timeout: u64 = 10000) {
    wait_shared_event(point.semaphore.shared_event, point.value, timeout);
}

acquire :: (swapchain: *Swapchain, command_buffer: *Command_Buffer) -> Swapchain_Frame {
    swapchain_frame: Swapchain_Frame;

    swapchain_frame.drawable = next_drawable(swapchain, *swapchain_frame.render_view.handle);

    extent := get_metal_texture_extent(swapchain_frame.render_view.handle);
    swapchain_frame.extent = extent.xy;

    return swapchain_frame;
}

submit_and_present :: (swapchain: *Swapchain, swapchain_frame: Swapchain_Frame, command_buffers: [] *Command_Buffer, waits: [] Timeline_Point = [], signals: [] Timeline_Point = []) {
    for waits {
        queue_wait_event(it.semaphore.shared_event, it.value);
    }

    wait_drawable(swapchain_frame.drawable);

    metal_command_buffers := to_metal_command_buffers(command_buffers);
    commit_command_buffers(metal_command_buffers);

    for signals {
        queue_signal_event(it.semaphore.shared_event, it.value);
    }

    signal_drawable(swapchain_frame.drawable);
    present_drawable(swapchain_frame.drawable);
}

begin_render_pass :: (command_buffer: *Command_Buffer, desc: Rendering_Desc) {
    if command_buffer.compute_encoder {
        end_encoder(command_buffer.compute_encoder);
        command_buffer.compute_encoder = null;
    }
    command_buffer.render_encoder = begin_metal_render_encoder(command_buffer.handle, *desc);
}

end_render_pass :: (command_buffer: *Command_Buffer) {
    if command_buffer.render_encoder {
        end_encoder(command_buffer.render_encoder);
        command_buffer.render_encoder = null;
    } else {
        log("end_render_pass is called before begin_render_pass");
    }
}

create_graphics_pso :: (desc: Graphics_PSO_Desc) -> PSO {
    pso: PSO;
    pso.render = create_metal_render_pipeline_state(*desc);
    return pso;
}

create_compute_pso :: (stage: Shader_Stage) -> PSO {
    pso: PSO;
    pso.compute = create_metal_compute_pipeline_state(*stage);
    // Dispatch needs the threadgroup size again, so it rides along here.
    pso.threads = .{
        x = cast(u64) stage.threadgroup_size.x,
        y = cast(u64) stage.threadgroup_size.y,
        z = cast(u64) stage.threadgroup_size.z,
    };
    return pso;
}

destroy_pso :: (pso: PSO) {
    if pso.render CFRelease(pso.render);
    if pso.compute CFRelease(pso.compute);
}

// Graphics PSOs bind inside a render pass, compute PSOs outside one.
// Binding a compute PSO starts the compute encoder if needed; it
// stays open until begin_render_pass ends it.
bind_pso :: (command_buffer: *Command_Buffer, pso: *PSO) {
    if pso.compute {
        if command_buffer.render_encoder {
            log("bind_pso with a compute PSO inside a render pass");
            return;
        }
        if !command_buffer.compute_encoder {
            command_buffer.compute_encoder = begin_compute_encoder(command_buffer.handle);
        }
        bind_metal_compute_pipeline_state(command_buffer.compute_encoder, pso.compute);
        command_buffer.current_pso = pso;
    } else if pso.render {
        if !command_buffer.render_encoder {
            log("bind_pso with a graphics PSO outside a render pass");
            return;
        }
        bind_metal_render_pipeline_state(command_buffer.render_encoder, pso.render);
        command_buffer.current_pso = pso;
    } else {
        log("bind_pso with an empty PSO");
    }
}

// Cull mode and depth bias are dynamic state, not PSO state. Set
// them after bind_pso, before drawing; nothing defaults them for you.
set_cull_mode :: (command_buffer: *Command_Buffer, cull: Cull_Mode) {
    if !command_buffer.render_encoder {
        log("set_cull_mode outside a render pass");
        return;
    }
    set_metal_cull_mode(command_buffer.render_encoder, cull);
}

set_depth_bias :: (command_buffer: *Command_Buffer, constant: float, clamp: float, slope: float) {
    if !command_buffer.render_encoder {
        log("set_depth_bias outside a render pass");
        return;
    }
    set_metal_depth_bias(command_buffer.render_encoder, constant, clamp, slope);
}

set_viewport :: (command_buffer: *Command_Buffer, viewport: Viewport) {
    if !command_buffer.render_encoder {
        log("set_viewport outside a render pass");
        return;
    }
    set_metal_viewport(command_buffer.render_encoder, *viewport);
}

set_scissor :: (command_buffer: *Command_Buffer, scissor: Scissor) {
    if !command_buffer.render_encoder {
        log("set_scissor outside a render pass");
        return;
    }
    set_metal_scissor(command_buffer.render_encoder, *scissor);
}

// The view borrows the texture; destroy the view before the texture.
// A default desc (mip 0, slice 0) still creates a real view object,
// so destroy_render_view always releases.
create_render_view :: (texture: Texture, desc: Render_View_Desc = {}) -> Render_View {
    view: Render_View;
    view.handle = create_metal_texture_view(texture.handle, texture.format, texture.type, desc.mip_level, desc.slice);
    return view;
}

destroy_render_view :: (view: Render_View) {
    if view.handle CFRelease(view.handle);
}

create_depth_stencil_state :: (desc: Depth_Stencil_Desc) -> Depth_Stencil_State {
    state: Depth_Stencil_State;
    state.handle = create_metal_depth_stencil_state(*desc);
    return state;
}

destroy_depth_stencil_state :: (state: Depth_Stencil_State) {
    if state.handle CFRelease(state.handle);
}

set_depth_stencil :: (command_buffer: *Command_Buffer, state: Depth_Stencil_State) {
    if !command_buffer.render_encoder {
        log("set_depth_stencil outside a render pass");
        return;
    }
    set_metal_depth_stencil_state(command_buffer.render_encoder, state.handle);
}

// Stencil reference is dynamic state, separate from the
// depth-stencil state object.
set_stencil_reference :: (command_buffer: *Command_Buffer, front: u8, back: u8) {
    if !command_buffer.render_encoder {
        log("set_stencil_reference outside a render pass");
        return;
    }
    set_metal_stencil_reference(command_buffer.render_encoder, front, back);
}

// Global barrier between pipeline stages, like NoGraphicsAPI:
// work in `before` stages (and logically earlier) must finish and
// its `before_access` writes become visible to `after` stages (and
// logically later) performing `after_access`. Must be outside a
// render pass. Ends the compute encoder, like the reference.
barrier :: (command_buffer: *Command_Buffer, before: Stage, before_access: Access, after: Stage, after_access: Access) {
    if command_buffer.render_encoder {
        log("barrier inside a render pass");
        return;
    }
    if !command_buffer.compute_encoder {
        command_buffer.compute_encoder = begin_compute_encoder(command_buffer.handle);
    }
    if metal_barrier(command_buffer.compute_encoder, before, before_access, after, after_access) {
        end_encoder(command_buffer.compute_encoder);
        command_buffer.compute_encoder = null;
    }
}

draw :: (command_buffer: *Command_Buffer, root: GPU_Pointer, vertex_count: u32, instance_count: u32 = 1, first_vertex: u32 = 0, first_instance: u32 = 0, primitive: Primitive_Type = .TRIANGLE) {
    set_address_at_index(root, 0);
    set_render_argument_table(command_buffer.render_encoder);
    metal_draw(command_buffer.render_encoder, primitive, vertex_count, instance_count, first_vertex, first_instance);
}

draw_indexed :: (command_buffer: *Command_Buffer, root: GPU_Pointer, indices: GPU_Allocation, index_type: Index_Type, index_count: u32, instance_count: u32 = 1, first_index: u32 = 0, vertex_offset: s32 = 0, first_instance: u32 = 0, primitive: Primitive_Type = .TRIANGLE) {
    set_address_at_index(root, 0);
    set_render_argument_table(command_buffer.render_encoder);
    metal_draw_indexed(command_buffer.render_encoder, primitive, indices.gpu, indices.size, index_type, index_count, instance_count, first_index, vertex_offset, first_instance);
}

draw_indirect :: (command_buffer: *Command_Buffer, root: GPU_Pointer, arguments: GPU_Allocation, draw_count: u32 = 1, stride: u32 = 0, primitive: Primitive_Type = .TRIANGLE) {
    set_address_at_index(root, 0);
    set_render_argument_table(command_buffer.render_encoder);
    metal_draw_indirect(command_buffer.render_encoder, primitive, arguments.gpu, draw_count, stride);
}

draw_indexed_indirect :: (command_buffer: *Command_Buffer, root: GPU_Pointer, indices: GPU_Allocation, index_type: Index_Type, arguments: GPU_Allocation, draw_count: u32 = 1, stride: u32 = 0, primitive: Primitive_Type = .TRIANGLE) {
    set_address_at_index(root, 0);
    set_render_argument_table(command_buffer.render_encoder);
    metal_draw_indexed_indirect(command_buffer.render_encoder, primitive, indices.gpu, indices.size, index_type, arguments.gpu, draw_count, stride);
}

// The compute PSO must be bound first; its threadgroup size is
// baked into the PSO, so dispatch only takes the group count.
dispatch :: (command_buffer: *Command_Buffer, root: GPU_Pointer, group_count: u32x3) {
    if !command_buffer.compute_encoder {
        command_buffer.compute_encoder = begin_compute_encoder(command_buffer.handle);
    }

    set_address_at_index(root, 0);
    set_compute_argument_table(command_buffer.compute_encoder);
    threads := command_buffer.current_pso.threads;
    metal_dispatch(command_buffer.compute_encoder, group_count, threads.x, threads.y, threads.z);
}

dispatch_indirect :: (command_buffer: *Command_Buffer, root: GPU_Pointer, arguments: GPU_Allocation) {
    if !command_buffer.compute_encoder {
        command_buffer.compute_encoder = begin_compute_encoder(command_buffer.handle);
    }

    set_address_at_index(root, 0);
    set_compute_argument_table(command_buffer.compute_encoder);
    threads := command_buffer.current_pso.threads;
    metal_dispatch_indirect(command_buffer.compute_encoder, arguments.gpu, threads.x, threads.y, threads.z);
}

copy_memory :: (command_buffer: *Command_Buffer, destination: GPU_Allocation, source: GPU_Allocation, size: u64) {
    if !command_buffer.compute_encoder {
        command_buffer.compute_encoder = begin_compute_encoder(command_buffer.handle);
    }
    metal_copy_memory(command_buffer.compute_encoder, destination, source, size);
}


copy_memory_to_texture :: (command_buffer: *Command_Buffer, destination: Texture, source: GPU_Allocation, copy: Texture_Copy_Desc = {}) {
    if !command_buffer.compute_encoder {
        command_buffer.compute_encoder = begin_compute_encoder(command_buffer.handle);
    }

    extent, slices, row_pitch, image_pitch, slice_pitch := texture_copy_layout(destination, copy);
    metal_copy_memory_to_texture(command_buffer.compute_encoder, destination.handle, source, row_pitch, image_pitch, slice_pitch, extent, copy.base_slice, slices, copy.mip_level, copy.offset);
}

copy_texture_to_memory :: (command_buffer: *Command_Buffer, destination: GPU_Allocation, source: Texture, copy: Texture_Copy_Desc = {}) {
    if !command_buffer.compute_encoder {
        command_buffer.compute_encoder = begin_compute_encoder(command_buffer.handle);
    }

    extent, slices, row_pitch, image_pitch, slice_pitch := texture_copy_layout(source, copy);
    metal_copy_texture_to_memory(command_buffer.compute_encoder, destination, source.handle, row_pitch, image_pitch, slice_pitch, extent, copy.base_slice, slices, copy.mip_level, copy.offset);
}


#scope_module
Metal_Context :: struct {
    device:         *void; // MTLDevice
    residency_set:  *void; // MTLResidencySet
    queue:          *void; // MTL4CommandQueue
    argument_table: *void; // MTL4ArgumentTable
    compiler:       *void; // MTL4Compiler
}
metal_gpu_context: Metal_Context #elsewhere Metal_Impl;

to_metal_command_buffers :: (command_buffers: [] *Command_Buffer) -> [] *void {
    metal_command_buffers := NewArray(command_buffers.count, *void,, temp);

    for command_buffers {
        metal_command_buffers[it_index] = it.handle;
    }

    return metal_command_buffers;
}

Sampler :: struct {
    handle:      *void; // MTLSamplerState
    resource_id: u64;
    desc:        Sampler_Desc;
}

all_created_samplers: [..] Sampler;

allocation_compare :: (a: GPU_Allocation, b: GPU_Allocation) -> bool {
    return a.buffer == b.buffer;
}

metal_allocator_proc :: (mode: Allocator_Mode, allocation: GPU_Allocation, allocator_data: *void) -> GPU_Allocation {
    if mode == {
    case .ALLOCATE;
        a := metal_allocate(allocation.size, allocation.host_visible);
        array_add(*all_gpu_allocations, a);
        return a;
    case .FREE;
        if allocation.is_root {
            remove_resident(allocation.buffer);
            CFRelease(allocation.buffer);
            array_unordered_remove_by_value(*all_gpu_allocations, allocation, compare = allocation_compare);
        }
        return {};
    case;
        assert(false, "GPU allocator only supports ALLOCATE and FREE");
    }

    return {};
}

// I don't want the built-in "macOS" module, that name is cursed,
// shouldn't have called it macOS, should be something like Apple.
CFRelease :: (obj: *void) -> void #c_call #foreign CoreFoundation;
CoreFoundation :: #library,system,link_always "CoreFoundation";

Metal :: #library,system,link_always "Metal";
Metal_Impl :: #library,no_dll "metal_impl";

metal_init :: () -> bool #c_call #foreign Metal_Impl;
metal_deinit :: () -> void #c_call #foreign Metal_Impl;
metal_swapchain_init :: (swapchain: *Swapchain) -> void #c_call #foreign Metal_Impl;
metal_swapchain_deinit :: (swapchain: *Swapchain) -> void #c_call #foreign Metal_Impl;

get_texture_size_align :: (desc: *Texture_Desc, host_visible: bool, size: *u64, align: *u64) -> void #c_call #foreign Metal_Impl;

add_resident :: (allocation: *void) -> void #c_call #foreign Metal_Impl;
remove_resident :: (allocation: *void) -> void #c_call #foreign Metal_Impl;

create_metal_heap :: (size: u64, host_visible: bool) -> *void #c_call #foreign Metal_Impl;
heap_size :: (heap: *void) -> u64 #c_call #foreign Metal_Impl;
create_metal_buffer :: (size: u64, cpu: **void, gpu: *GPU_Pointer) -> *void #c_call #foreign Metal_Impl;

create_metal_texture_view_pool :: (size: u64, base_resource_id: *u64) -> *void #c_call #foreign Metal_Impl;
write_metal_texture_view :: (pool: *void, index: u64, texture: *void, desc: *Texture_Descriptor_Desc) -> void #c_call #foreign Metal_Impl;
copy_metal_texture_view :: (source: *void, source_index: u64, destination: *void, destination_index: u64, count: u64) -> void #c_call #foreign Metal_Impl;

create_metal_sampler_state :: (desc: *Sampler_Desc, resource_id: *u64) -> *void #c_call #foreign Metal_Impl;

create_metal_texture :: (metal_heap: *void, offset: u64, host_visible: bool, desc: *Texture_Desc) -> *void #c_call #foreign Metal_Impl;
get_metal_texture_extent :: (texture: *void) -> u32x3 #c_call #foreign Metal_Impl;
get_metal_texture_format :: (texture: *void) -> Format #c_call #foreign Metal_Impl;
get_metal_texture_layer :: (texture: *void) -> u32 #c_call #foreign Metal_Impl;
get_metal_texture_type :: (texture: *void) -> Texture_Type #c_call #foreign Metal_Impl;
get_metal_texture_resource_id :: (texture: *void) -> u64 #c_call #foreign Metal_Impl;

create_metal_command_allocator :: () -> *void #c_call #foreign Metal_Impl;
reset_metal_command_allocator :: (command_allocator: *void) -> void #c_call #foreign Metal_Impl;

create_metal_command_buffer :: () -> *void #c_call #foreign Metal_Impl;
begin_metal_command_buffer :: (command_buffer: *void, command_allocator: *void) -> void #c_call #foreign Metal_Impl;
end_metal_command_buffer :: (command_buffer: *void) -> void #c_call #foreign Metal_Impl;

create_metal_shared_event :: (initial_value: u64) -> *void #c_call #foreign Metal_Impl;
get_metal_shared_event_value :: (shared_event: *void) -> u64 #c_call #foreign Metal_Impl;
wait_shared_event :: (shared_event: *void, value: u64, timeout: u64) -> void #c_call #foreign Metal_Impl;

queue_wait_event :: (event: *void, value: u64) -> void #c_call #foreign Metal_Impl;
queue_signal_event :: (event: *void, value: u64) -> void #c_call #foreign Metal_Impl;
commit_command_buffers :: (metal_command_buffers: [] *void) -> void #c_call #foreign Metal_Impl;

next_drawable :: (swapchain: *Swapchain, metal_texture: **void) -> *void #c_call #foreign Metal_Impl;
wait_drawable :: (drawable: *void) -> void #c_call #foreign Metal_Impl;
signal_drawable :: (drawable: *void) -> void #c_call #foreign Metal_Impl;
present_drawable :: (drawable: *void) -> void #c_call #foreign Metal_Impl;

begin_metal_render_encoder :: (command_buffer: *void, desc: *Rendering_Desc) -> *void #c_call #foreign Metal_Impl;
begin_compute_encoder :: (command_buffer: *void) -> *void #c_call #foreign Metal_Impl;
end_encoder :: (encoder: *void) -> void #c_call #foreign Metal_Impl;

create_metal_render_pipeline_state :: (desc: *Graphics_PSO_Desc) -> *void #c_call #foreign Metal_Impl;
create_metal_compute_pipeline_state :: (stage: *Shader_Stage) -> *void #c_call #foreign Metal_Impl;
bind_metal_render_pipeline_state :: (encoder: *void, pso: *void) -> void #c_call #foreign Metal_Impl;
bind_metal_compute_pipeline_state :: (encoder: *void, pso: *void) -> void #c_call #foreign Metal_Impl;
set_metal_cull_mode :: (encoder: *void, cull: Cull_Mode) -> void #c_call #foreign Metal_Impl;
set_metal_depth_bias :: (encoder: *void, constant: float, clamp: float, slope: float) -> void #c_call #foreign Metal_Impl;
set_metal_viewport :: (encoder: *void, viewport: *Viewport) -> void #c_call #foreign Metal_Impl;
set_metal_scissor :: (encoder: *void, scissor: *Scissor) -> void #c_call #foreign Metal_Impl;
create_metal_depth_stencil_state :: (desc: *Depth_Stencil_Desc) -> *void #c_call #foreign Metal_Impl;
create_metal_texture_view :: (texture: *void, format: Format, type: Texture_Type, mip_level: u32, slice: u32) -> *void #c_call #foreign Metal_Impl;
set_metal_depth_stencil_state :: (encoder: *void, state: *void) -> void #c_call #foreign Metal_Impl;
set_metal_stencil_reference :: (encoder: *void, front: u8, back: u8) -> void #c_call #foreign Metal_Impl;
metal_barrier :: (encoder: *void, before: Stage, before_access: Access, after: Stage, after_access: Access) -> bool #c_call #foreign Metal_Impl;

metal_allocate :: (bytes: u64, host_visible: bool) -> GPU_Allocation #c_call #foreign Metal_Impl;
set_address_at_index :: (gpu_pointer: GPU_Pointer, index: u64) -> void #c_call #foreign Metal_Impl;

set_render_argument_table :: (encoder: *void) -> void #c_call #foreign Metal_Impl;
set_compute_argument_table :: (encoder: *void) -> void #c_call #foreign Metal_Impl;

metal_draw :: (encoder: *void, primitive: Primitive_Type, vertex_count: u32, instance_count: u32, first_vertex: u32, first_instance: u32) -> void #c_call #foreign Metal_Impl;
metal_draw_indexed :: (encoder: *void, primitive: Primitive_Type, indices: GPU_Pointer, indices_size: u64, index_type: Index_Type, index_count: u32, instance_count: u32, first_index: u32, vertex_offset: s32, first_instance: u32) -> void #c_call #foreign Metal_Impl;
metal_draw_indirect :: (encoder: *void, primitive: Primitive_Type, arguments: GPU_Pointer, draw_count: u32, stride: u32) -> void #c_call #foreign Metal_Impl;
metal_draw_indexed_indirect :: (encoder: *void, primitive: Primitive_Type, indices: GPU_Pointer, indices_size: u64, index_type: Index_Type, arguments: GPU_Pointer, draw_count: u32, stride: u32) -> void #c_call #foreign Metal_Impl;
metal_dispatch :: (encoder: *void, group_count: u32x3, threads_x: u64, threads_y: u64, threads_z: u64) -> void #c_call #foreign Metal_Impl;
metal_dispatch_indirect :: (encoder: *void, arguments: GPU_Pointer, threads_x: u64, threads_y: u64, threads_z: u64) -> void #c_call #foreign Metal_Impl;

metal_copy_memory :: (encoder: *void, destination: GPU_Allocation, source: GPU_Allocation, size: u64) -> void #c_call #foreign Metal_Impl;
metal_copy_memory_to_texture :: (encoder: *void, texture: *void, source: GPU_Allocation, row_pitch: u64, image_pitch: u64, slice_pitch: u64, extent: u32x3, base_slice: u32, slices: u32, mip_level: u32, origin: u32x3) -> void #c_call #foreign Metal_Impl;
metal_copy_texture_to_memory :: (encoder: *void, destination: GPU_Allocation, texture: *void, row_pitch: u64, image_pitch: u64, slice_pitch: u64, extent: u32x3, base_slice: u32, slices: u32, mip_level: u32, origin: u32x3) -> void #c_call #foreign Metal_Impl;

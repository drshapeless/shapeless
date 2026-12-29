GPU_Arena :: struct {
    alignment:     s32 = 256; // 256 bytes is a very common alignment for texture in Metal

    current_point: *u8;
    memory_base:   *u8;
    address_limit: *u8;
    allocation:    GPU_Allocation;
}

init :: (arena: *GPU_Arena, reserve: s64 = 256 * 1024 * 1024) {
    allocation := gpu_alloc(reserve);
    init(arena, allocation);
}

init :: (arena: *GPU_Arena, allocation: GPU_Allocation) {
    arena.allocation = allocation;
    assert(arena.allocation.host_visible, "GPU_Arena does not support non host visible allocation");
    arena.memory_base   = allocation.cpu;
    arena.current_point = arena.memory_base;
    arena.address_limit = arena.memory_base + allocation.size;
}

fini :: (arena: *GPU_Arena) {
    if !arena.memory_base return;
    if !arena.allocator.proc return;
    a := arena.allocator;
    a.proc(.FREE, 0, 0, arena.memory_base, a.data);
}

get :: (using arena: *GPU_Arena, size: s64, requested_alignment := -1) -> GPU_Allocation {
    assert(memory_base != null, "GPU_Arena % is not yet initialized!", arena);

    result: *u8;

    if requested_alignment >= 0 {
        result = Align(current_point, xx requested_alignment);
    } else {
        result = Align(current_point, xx alignment);
    }

    end := size + result;

    if end > address_limit {
        log("GPU_Arena % is full! (Allocation size %; alignment %; address space size %; already allocated %.)\n", arena, size, alignment, address_limit - memory_base, current_point - memory_base);
        return {};
    }

    a := gpu_sub_allocation(allocation, result - memory_base, size);

    current_point = end;

    return a;
}

reset :: (using arena: *GPU_Arena) {
    if !memory_base return;

    current_point = memory_base;
}

arena_allocator_proc :: (mode: Allocator_Mode, allocation: GPU_Allocation, allocator_data: *void) -> GPU_Allocation {
    if mode == {
    case .ALLOCATE;
        arena := cast(*GPU_Arena) allocator_data;
        assert(arena != null);
        return get(arena, xx allocation.size);
    case .FREE; return {};
    case;
        assert(false, "GPU_Arena does not support %", mode);
    }

    return {};
}

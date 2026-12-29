// A generic structure for Gap Buffer
// Originally, gap buffer is only used for text, but I think gap buffer can
// also be used in caching line breaks.

GAP_GROW_SIZE :: 4096;

Gap :: struct (Data_Type: Type = u8) {
    count: s64;
    data: *Data_Type;

    head: s64;
    tail: s64;

    stride :: size_of(Data_Type);
}

init :: (using gap: *Gap, size: s64) {
    data = alloc(size * gap.stride);
    count = size;
}

deinit :: (gap: *Gap) {
    free(gap.data);
}

// allocates memory
slice :: (using gap: *Gap, position: s64, size: s64) -> string {
    #assert Data_Type == u8 "slice is not supported in non u8 gap buffer";

    s := alloc_string(size);

    slice(gap, position, size, s.data);

    return s;
}

slice :: (using gap: *Gap, position: s64, size: s64, output: *u8) {
    #assert Data_Type == u8 "slice is not supported in non u8 gap buffer";

    if position < head {
        head_size := head - position;
        if head_size >= size {
            memcpy(output, data + position, size);
        } else {
            memcpy(output, data + position, head_size);
            memcpy(output + head_size, data + (count - tail), (size - head_size));
        }
    } else {
        offset := position - head;
        assert(offset + size <= tail, "The requested size is too big");

        memcpy(output, data + (count - tail + offset), size);
    }
}

to_string :: (using gap: *Gap) -> string {
    #assert Data_Type == u8;

    s := alloc_string(head + tail);

    memcpy(s.data, data, head);
    memcpy(s.data + head, data + count - tail, tail);

    return s;
}

// We don't check whether the position is valid
insert :: (using gap: *Gap, position: s64, s: string) {
    #assert Data_Type == u8 "You cannot insert string to a non u8 gap buffer!";

    if count - head - tail < s.count {
        gap_grow(gap, head + tail + s.count);
    }

    gap_move_to_position(gap, position);

    memcpy(data + head, s.data, s.count);

    head += s.count;
}

insert :: (using gap: *Gap, position: s64, arr: [] gap.Data_Type) {
    if count - head - tail < arr.count {
        gap_grow(gap, head + tail + arr.count);
    }

    gap_move_to_position(gap, position);

    memcpy(data + head * stride, arr.data, arr.count * stride);

    head += arr.count;
}

delete :: (using gap: *Gap, position: s64, size: s64) -> deleted_size: s64 {
    gap_move_to_position(gap, position);

    assert(size <= tail);
    tail -= size;
    return size;
}

gap_move_to_position :: (using gap: *Gap, position: s64) {
    size := gap_size(gap);

    pos := min(position, size);

    if head == pos return;

    size_to_move := pos - head;

    // The source and destination can overlap when the gap is smaller
    // than the distance moved, so this must be memmove, not memcpy.
    if size_to_move > 0 {
        memmove(data + (head * stride), data + (count - tail) * stride, size_to_move * stride);
    } else {
        memmove(data + (count - tail + size_to_move) * stride, data + (head + size_to_move) * stride, -(size_to_move * stride));
    }

    head += size_to_move;
    tail -= size_to_move;
}

// returns the size of items, not the gap
gap_size :: (using gap: *Gap) -> s64 {
    return head + tail;
}

gap_grow :: (using gap: *Gap, size: s64) {
    new_size := count;
    while new_size < size {
        new_size += GAP_GROW_SIZE;
    }

    old_data := data;
    data = alloc(new_size * stride);

    memcpy(data, old_data, head * stride);
    memcpy(data + (new_size - tail) * stride, old_data + (count - tail) * stride, tail * stride);

    count = new_size;

    free(old_data);
}

operator *[] :: (gap: *Gap, index: int) -> *u8 {
    #assert gap.Data_Type == u8;

    if index < gap.head {
        return *gap.data[index];
    } else {
        return *gap.data[gap.count - gap.tail + (index - gap.head)];
    }
}

for_expansion :: (using gap: *Gap, body: Code, flags: For_Flags, iterators: Scope, body_scope: Scope) #expand {
    #if flags & .POINTER {
        it: *u8;
    } else {
        it: u8;
    }
    it_index: s64;

    for <=cast(bool)(flags & .REVERSE) i: 0..gap_size(gap)-1 {
        // gap[i] would be pointer indexing here, since gap is already
        // a pointer; the operator *[] only applies to a Gap value.
        #if flags & .POINTER {
            it = ifx i < gap.head then gap.data + i else gap.data + (gap.count - gap.tail + (i - gap.head));
        } else {
            it = ifx i < gap.head then gap.data[i] else gap.data[gap.count - gap.tail + (i - gap.head)];
        }
        it_index = i;

        #scope_bind(iterators)(it, it_index);
        #insert,scope(body_scope) (remove=#assert(false), break=break i) body;
    }
}

// There is no memmove intrinsic in Jai 0.3, only memcpy/memset/memcmp.
memmove :: (dest: *void, source: *void, count: s64) -> *void #foreign libc;

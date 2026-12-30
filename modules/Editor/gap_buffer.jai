// We overallocate virtual memory in Gap_Buffer together with very big
// page size.

Gap_Buffer :: struct {
    data:                  *u8;
    virtual_memory_limit:  *u8;
    first_uncommited_page: *u8;

    head_end:   *u8;
    tail_start: *u8;
}

init :: (using gap_buffer: *Gap_Buffer, reserve: s64 = 256 * 1024 * 1024) {
    data = virtual_memory_reserve(reserve);
    assert(data != null, "Failed to reserve virtual memory in gap buffer");

    virtual_memory_limit  = data + reserve;
    first_uncommited_page = data;
    head_end              = data;
    tail_start            = data;
}

deinit :: (using gap_buffer: *Gap_Buffer) {
    virtual_memory_release(data, virtual_memory_limit - data);
}

insert :: (using gap_buffer: *Gap_Buffer, location: s64, s: string) {
    gap_size := tail_start - head_end;
    if gap_size < s.count {
        grow(gap_buffer, s.count - gap_size);
    }

    move_gap(gap_buffer, location);
    memcpy(head_end, s.data, s.count);
    head_end += s.count;
}

delete :: (using gap_buffer: *Gap_Buffer, location: s64, count: s64) {
    // There should be a more efficient way to do this.
    // It is clean now.
    move_gap(gap_buffer, location);

    tail_start += clamp(count, 0, first_uncommited_page - tail_start);
}

// The reason why this function exists instead of calling
// delete(gap_buffer, location-count, count) is to avoid unnecessary
// copy of data.
delete_backwards :: (using gap_buffer: *Gap_Buffer, location: s64, count: s64) {
    move_gap(gap_buffer, location);

    head_end -= clamp(count, 0, head_end - data);
}

grow :: (using gap_buffer: *Gap_Buffer, count: s64) {
    commit_size := virtual_memory_round_up(count, BLOCK_SIZE);
    virtual_memory_commit(first_uncommited_page, commit_size);
    old_end := first_uncommited_page;

    tail_size := old_end - tail_start;

    copy(tail_start + commit_size, tail_start, tail_size);
    tail_start += commit_size;
    first_uncommited_page += commit_size;
}

buffer_size :: (using gap_buffer: *Gap_Buffer) -> s64 {
    return first_uncommited_page - data - (tail_start - head_end);
}

move_gap :: (using gap_buffer: *Gap_Buffer, location: s64) {
    l := clamp(location, 0, buffer_size(gap_buffer));

    gap_position := head_end - data;
    if gap_position == l return;

    if l < gap_position {
        diff := gap_position - l;
        tail_start -= diff;
        head_end   -= diff;
        copy(tail_start, head_end, diff);
    } else {
        diff := l - gap_position;
        copy(head_end, tail_start, diff);
        head_end += diff;
        tail_start += diff;
    }
}

// If the count is invalid, bigger than the remaining starts from location, returns ""
// This function allocate string
slice :: (using gap_buffer: *Gap_Buffer, location: s64, count: s64) -> string {
    size := buffer_size(gap_buffer);

    if location < 0 || count < 0 || size - location < count return "";

    result := alloc_string(count);
    gap_position := head_end - data;

    if location + count <= gap_position {
        memcpy(result.data, data + location, count);
    } else if location >= gap_position {
        memcpy(result.data, tail_start + (location - gap_position), count);
    } else {
        head_count := gap_position - location;
        memcpy(result.data, data + location, head_count);
        memcpy(result.data + head_count, tail_start, count - head_count);
    }

    return result;
}

slice :: (sb: *String_Builder, using gap_buffer: *Gap_Buffer, location: s64, count: s64) {
    size := buffer_size(gap_buffer);

    if location < 0 || count < 0 || size - location < count return;

    gap_position := head_end - data;

    if location + count <= gap_position {
        append(sb, string.{data = data + location, count = count});
    } else if location >= gap_position {
        append(sb, string.{data = tail_start + (location - gap_position), count = count});
    } else {
        head_count := gap_position - location;
        append(sb, string.{data = data + location, count = head_count});
        append(sb, string.{data = tail_start, count = count - head_count});
    }
}

for_expansion :: (using gap_buffer: *Gap_Buffer, body: Code, flags: For_Flags, iterators: Scope, body_scope: Scope) #expand {
    REVERSE :: cast(bool) (flags & .REVERSE);
    POINTER :: cast(bool) (flags & .POINTER);

    segments: [2] string;
    segments[0] = .{count = head_end - data, data = data};
    segments[1] = .{count = first_uncommited_page - tail_start, data = tail_start};

    for <=REVERSE segment, segment_index: segments {
        for <=REVERSE *=POINTER it, i: segment {
            it_index := i + segment_index * segments[0].count;

            #scope_bind(iterators)(it, it_index);
            #insert,scope(body_scope) (remove=#assert(false, "remove is not supported for Gap_Buffer"), break=break segment) body;
        }
    }
}

// Invalid location always return 0
byte_at :: (using gap_buffer: *Gap_Buffer, location: s64) -> u8 {
    if location < 0 || location >= buffer_size(gap_buffer) return 0;

    if location < head_end - data {
        return data[location];
    } else {
        return tail_start[location - (head_end - data)];
    }
}

reset_keeping_memory :: (using gap_buffer: *Gap_Buffer) {
    head_end = data;
    tail_start = first_uncommited_page;
}

// 64KB as the block size, Windows virtual memory align at 64KB, that's why.
// Some would use 4KB page size, but that is not true in Apple Silicon.
BLOCK_SIZE :: 64 * 1024;

#import "Virtual_Memory";
#import "Memory";
#import "Basic";

// A pane is like a Emacs window, but a sane name also used by other code editors.
//
// This is the pane model only: cursor, mark, scrolling and the visual
// line cache. No input handling and no drawing. Shaping goes through
// the Font module directly (get_visual_lines), so visual lines match
// what the glyphs will actually render as.

// One visual row of a logical line. start and count are byte offsets
// within the logical line, excluding the trailing newline. width is
// in pixels.
Visual_Line :: struct {
    line_index: s64;
    start:      s64;
    count:      s64;
    width:      float;
}

// One cursor: point, mark (-1 means no mark), and the byte
// column within the visual line that vertical movement aims
// for (-1 unset; any horizontal movement unsets it).
// I am still deciding whether to use utf8 length as column or grapheme as column
Cursor :: struct {
    position:      s64; // byte offset in the buffer
    mark_position: s64 = -1;
    goal_column:   s64 = -1;
}

Cached_Line :: struct {
    index:        s64;
    visual_lines: [..] Visual_Line;
}

DEFAULT_LINE_CACHE_COUNT :: 128;

Pane :: struct {
    buffer: *Buffer;

    origin:    u32x2;
    viewport:  u32x2;
    font_size: float = 18;
    // Pixels per visual row. Zero means font_size * 1.25.
    line_height: float;

    // Visual line cache. Valid only for the buffer version, viewport
    // width and font size it was built with; sync_line_cache drops it
    // when any of those change. This replaces the shapeless2
    // line_modifications ring sync: shaping a line is cheap enough to
    // redo, and a stale-cache bug is worse than a reshaping hitch.
    line_cache:         [..] Cached_Line;
    cached_version:     u64;
    cached_width:       u32;
    cached_font_size:   float;
    cache_is_valid:     bool;

    // First logical line shown. Scrolling is by logical line, so a
    // wrapped line counts once even though it takes several rows.
    top_line_index: s64;

    // All cursors; cursors[0] is the primary cursor, the one
    // scrolling follows and mouse commands act on. Always at
    // least one. Cursors that land on the same position merge.
    cursors: [..] Cursor;

}

init :: (using pane: *Pane, given_buffer: *Buffer) {
    buffer = given_buffer;
    array_reserve(*line_cache, DEFAULT_LINE_CACHE_COUNT);
    array_add(*cursors, .{});
}

// The primary cursor. There is always at least one cursor;
// this recreates it if the array was somehow emptied.
primary_cursor :: (using pane: *Pane) -> *Cursor {
    if cursors.count == 0 array_add(*cursors, .{});
    return *cursors[0];
}

// Drop every extra cursor, keeping the primary. Cursor
// identity changes, so per-cursor sessions flush first.
reset_to_single_cursor :: (using pane: *Pane) {
    if cursors.count > 1 flush_multiple_sessions(buffer);
    primary := primary_cursor(pane).*;
    array_reset_keeping_memory(*cursors);
    array_add(*cursors, primary);
}

// Snapshot every cursor for the buffer's undo record. Temp;
// the buffer copies it into the undo allocator. The caller
// holds the auto_release_temp scope.
cursor_states :: (using pane: *Pane) -> [] Cursor_State {
    result: [..] Cursor_State;
    result.allocator = temp;
    for cursors {
        array_add(*result, .{
            position = it.position,
            mark_position = it.mark_position,
        });
    }
    return result;
}

// Replace the cursors with a recorded snapshot, after undo
// or redo. Positions clamp to the buffer; goal columns
// reset. Sessions are already flushed by undo/redo, so
// replacing cursor identity here starts no new history.
restore_cursors :: (using pane: *Pane, states: [] Cursor_State) {
    if states.count == 0 return;
    array_reset_keeping_memory(*cursors);
    for states {
        array_add(*cursors, .{
            position = min(max(it.position, 0),
                           buffer_size(buffer)),
            mark_position = ifx it.mark_position < 0 then -1
                            else min(it.mark_position,
                                     buffer_size(buffer)),
            goal_column = -1,
        });
    }
    ensure_cursor_visible(pane);
}

// Undo one step and restore the cursors recorded before that
// edit: point and marks return to where they were, all
// cursors. An edit with no record (made directly through
// the buffer API) leaves cursors clamped where they are and
// clears marks, the old behavior. Returns false at the root.
undo_with_cursors :: (using pane: *Pane) -> bool {
    // Flushing first turns an active session into the node
    // being undone, with its record attached.
    push_active_sessions_to_undo(buffer);
    if buffer.current_undo_index == 0 return false;
    states := buffer.undo_tree[buffer.current_undo_index]
                  .cursors_before;
    if !undo(buffer) return false;
    if states.count > 0 {
        restore_cursors(pane, states);
    } else {
        clear_all_marks(pane);
        ensure_cursor_visible(pane);
    }
    return true;
}

// Redo one step and restore the cursors recorded after that
// edit. Returns false when there is no redo child.
redo_with_cursors :: (using pane: *Pane) -> bool {
    push_active_sessions_to_undo(buffer);
    children := buffer.undo_tree[buffer.current_undo_index]
                    .children;
    if children.count == 0 return false;
    states := buffer.undo_tree[peek(children)].cursors_after;
    if !redo(buffer) return false;
    if states.count > 0 {
        restore_cursors(pane, states);
    } else {
        clear_all_marks(pane);
        ensure_cursor_visible(pane);
    }
    return true;
}

// Merge cursors that landed on the same position. Editing
// entry points call this first, so a duplicated cursor never
// edits twice; navigation deliberately does not, because
// cursors clamped onto the same spot (a short line, the
// buffer boundary) keep their goal columns and separate
// again on the next move. The primary
// wins over an extra; otherwise the first one wins. A survivor
// with no mark adopts the removed cursor's mark.
merge_cursors :: (using pane: *Pane) {
    // A merge changes cursor identity and index alignment, so
    // per-cursor sessions flush before it. No duplicate, no
    // flush: typing keystrokes call this every time.
    for i: 0..cursors.count - 1 {
        for j: i + 1..cursors.count - 1 {
            if cursors[j].position == cursors[i].position {
                flush_multiple_sessions(buffer);
            }
        }
    }
    i: s64 = 0;
    while i < cursors.count {
        j := i + 1;
        while j < cursors.count {
            if cursors[j].position == cursors[i].position {
                if cursors[i].mark_position < 0 {
                    cursors[i].mark_position =
                        cursors[j].mark_position;
                }
                array_ordered_remove_by_index(*cursors, j);
            } else {
                j += 1;
            }
        }
        i += 1;
    }
    if cursors.count == 0 array_add(*cursors, .{});
}

// Cursor indices sorted by position, descending, so edits at a
// later cursor do not move the positions of earlier ones.
// The array lives in temp; the caller holds the
// auto_release_temp scope.
cursor_indices_descending :: (using pane: *Pane) -> [] s64 {
    result: [..] s64;
    result.allocator = temp;
    for i: 0..cursors.count - 1 array_add(*result, i);
    // Insertion sort; cursor counts are small.
    for i: 1..result.count - 1 {
        key := result[i];
        j := i - 1;
        while j >= 0 &&
              cursors[result[j]].position < cursors[key].position {
            result[j + 1] = result[j];
            j -= 1;
        }
        result[j + 1] = key;
    }
    return result;
}

// After inserting count bytes at position, shift every cursor
// and mark after it. The acting cursor is excluded; its caller
// places it. A mark exactly at the insertion stays before the
// inserted text (Emacs marker semantics).
adjust_cursors_after_insert :: (using pane: *Pane, position: s64,
                                count: s64, except_index: s64) {
    for i: 0..cursors.count - 1 {
        if i == except_index continue;
        if cursors[i].position > position {
            cursors[i].position += count;
        }
        if cursors[i].mark_position > position {
            cursors[i].mark_position += count;
        }
    }
}

// After deleting [start, end), shift positions at or after end
// back, and clamp positions inside the range to start. The
// acting cursor is excluded; its caller places it.
adjust_cursors_after_delete :: (using pane: *Pane, start: s64,
                                end: s64, except_index: s64) {
    size := end - start;
    for i: 0..cursors.count - 1 {
        if i == except_index continue;
        if cursors[i].position >= end {
            cursors[i].position -= size;
        } else if cursors[i].position > start {
            cursors[i].position = start;
        }
        if cursors[i].mark_position >= end {
            cursors[i].mark_position -= size;
        } else if cursors[i].mark_position > start {
            cursors[i].mark_position = start;
        }
    }
}

deinit :: (using pane: *Pane) {
    clear_line_cache(pane);
    array_free(line_cache);
    array_free(cursors);
}

// Show another buffer in this pane, cursor at the start.
switch_buffer :: (using pane: *Pane, given_buffer: *Buffer) {
    flush_multiple_sessions(buffer);
    buffer = given_buffer;
    array_reset_keeping_memory(*cursors);
    array_add(*cursors, .{});
    top_line_index = 0;
    // Cache validity is keyed on buffer version, which another
    // buffer may share; drop it explicitly.
    cache_is_valid = false;
}

set_viewport :: (using pane: *Pane, extent: u32x2) {
    viewport = extent;
}

set_font_size :: (using pane: *Pane, size: float) {
    font_size = size;
}

clear_line_cache :: (using pane: *Pane) {
    for * line_cache {
        array_free(it.visual_lines);
    }
    array_reset_keeping_memory(*line_cache);
}

// Drop the cache when the buffer, viewport width or font size moved
// since it was built, and keep cursor and scroll inside the buffer.
// Call before reading visual lines or moving the cursor; every
// movement function here does.
sync_line_cache :: (using pane: *Pane) {
    if !cache_is_valid ||
       cached_version != buffer.version ||
       cached_width != viewport.x ||
       cached_font_size != font_size {
        clear_line_cache(pane);
        cached_version = buffer.version;
        cached_width = viewport.x;
        cached_font_size = font_size;
        cache_is_valid = true;
    }

    if cursors.count == 0 array_add(*cursors, .{});
    for * cursors {
        it.position = min(max(it.position, 0), buffer_size(buffer));
        if it.mark_position >= 0 {
            it.mark_position = min(it.mark_position,
                                   buffer_size(buffer));
        }
    }
    top_line_index = min(max(top_line_index, 0), max(line_count(buffer) - 1, 0));
}

// Visual lines of one logical line, shaping and caching on first use.
// The result borrows cache memory: it is invalid after the next edit,
// resize or font size change.
visual_lines_for_line :: (using pane: *Pane, index: s64) -> [] Visual_Line {
    sync_line_cache(pane);

    for * line_cache {
        if it.index == index {
            return it.visual_lines;
        }
    }

    if line_cache.count >= DEFAULT_LINE_CACHE_COUNT {
        clear_line_cache(pane);
    }

    auto_release_temp();
    text := get_line(buffer, index,, temp);
    // The newline is not shaped; segment offsets stay relative to the
    // line start either way.
    while text.count > 0 &&
          (text.data[text.count - 1] == #char "\n" || text.data[text.count - 1] == #char "\r") {
        text.count -= 1;
    }

    // Font is a single global size/style; set both before shaping so
    // the cached widths are at this pane's size, regular style.
    set_font_size(font_size);
    set_font_style(.NONE);
    lines := get_visual_lines(text, viewport.x,, temp);
    defer for lines destroy_line(it,, temp);

    visual_lines: [..] Visual_Line;
    for lines {
        array_add(*visual_lines, .{
            line_index = index,
            start = it.start,
            count = it.count,
            width = it.width,
        });
    }
    if visual_lines.count == 0 {
        array_add(*visual_lines, .{line_index = index});
    }

    array_add(*line_cache, .{index = index, visual_lines = visual_lines});
    return line_cache[line_cache.count - 1].visual_lines;
}

pane_line_height :: (using pane: *Pane) -> float {
    if line_height > 0 return line_height;
    return font_size * 1.25;
}

visible_line_count :: (using pane: *Pane) -> s64 {
    count := cast(s64) (cast(float) viewport.y / pane_line_height(pane));
    return max(count, 1);
}

ensure_cursor_visible :: (using pane: *Pane) {
    sync_line_cache(pane);

    line, _ := position_to_line_col(buffer,
                                    primary_cursor(pane).position);
    if line < top_line_index {
        top_line_index = line;
    } else if line >= top_line_index + visible_line_count(pane) {
        top_line_index = line - visible_line_count(pane) + 1;
    }
    top_line_index = min(max(top_line_index, 0), max(line_count(buffer) - 1, 0));
}

// Place the primary cursor.
set_cursor_position :: (using pane: *Pane, position: s64) {
    cursor := primary_cursor(pane);
    cursor.position = min(max(position, 0), buffer_size(buffer));
    cursor.goal_column = -1;
    ensure_cursor_visible(pane);
}

// Set the mark at every cursor.
set_mark :: (using pane: *Pane) {
    for * cursors it.mark_position = it.position;
}

clear_mark :: (cursor: *Cursor) {
    cursor.mark_position = -1;
}

clear_all_marks :: (using pane: *Pane) {
    for * cursors it.mark_position = -1;
}

// The selection between a cursor's mark and point, in buffer
// order. ok is false when there is no mark.
selection_range :: (cursor: *Cursor) -> (ok: bool, start: s64, end: s64) {
    if cursor.mark_position < 0 return false, 0, 0;
    return true, min(cursor.mark_position, cursor.position),
           max(cursor.mark_position, cursor.position);
}

// The primary cursor's selection.
selection_range :: (using pane: *Pane) -> (ok: bool, start: s64, end: s64) {
    result_ok, result_start, result_end :=
        selection_range(primary_cursor(pane));
    return result_ok, result_start, result_end;
}

buffer_byte :: (buffer: *Buffer, position: s64) -> u8 {
    return buffer.gap[position];
}

is_utf8_continuation :: (byte: u8) -> bool {
    return byte & 0xC0 == 0x80;
}

// Move by one codepoint. A newline is one codepoint, so this crosses
// lines. Invalid UTF-8 still moves by single bytes rather than
// getting stuck.
move_forward_char :: (using pane: *Pane, cursor: *Cursor) {
    sync_line_cache(pane);
    size := buffer_size(buffer);
    if cursor.position < size {
        cursor.position += 1;
        while cursor.position < size &&
              is_utf8_continuation(buffer_byte(buffer, cursor.position)) {
            cursor.position += 1;
        }
    }
    cursor.goal_column = -1;
}

move_backward_char :: (using pane: *Pane, cursor: *Cursor) {
    sync_line_cache(pane);
    if cursor.position > 0 {
        cursor.position -= 1;
        while cursor.position > 0 &&
              is_utf8_continuation(buffer_byte(buffer, cursor.position)) {
            cursor.position -= 1;
        }
    }
    cursor.goal_column = -1;
}

// Start and end of the visual line the cursor is on, so a wrapped
// line has several starts and ends.
move_to_line_start :: (using pane: *Pane, cursor: *Cursor) {
    line, col, segment := cursor_visual_line(pane, cursor);
    cursor.position = buffer.lines[line].offset + segment.start;
    cursor.goal_column = -1;
}

move_to_line_end :: (using pane: *Pane, cursor: *Cursor) {
    line, col, segment := cursor_visual_line(pane, cursor);
    cursor.position = buffer.lines[line].offset + segment.start + segment.count;
    cursor.goal_column = -1;
}

cursor_visual_line :: (using pane: *Pane, cursor: *Cursor) -> (line: s64, col: s64, segment: Visual_Line) {
    sync_line_cache(pane);
    line: s64;
    col: s64;
    line, col = position_to_line_col(buffer, cursor.position);
    segments := visual_lines_for_line(pane, line);
    return line, col, segments[segment_index_for_col(segments, col)];
}

segment_index_for_col :: (segments: [] Visual_Line, col: s64) -> s64 {
    for segments {
        if col < it.start + it.count {
            return it_index;
        }
    }
    return segments.count - 1;
}

move_line_down :: (using pane: *Pane, cursor: *Cursor) {
    move_visual_lines(pane, cursor, 1);
}

move_line_up :: (using pane: *Pane, cursor: *Cursor) {
    move_visual_lines(pane, cursor, -1);
}

// Move by visual rows, preserving cursor.goal_column across short lines.
move_visual_lines :: (using pane: *Pane, cursor: *Cursor, delta: s64) {
    if delta == 0 return;
    sync_line_cache(pane);

    line, col := position_to_line_col(buffer, cursor.position);
    segments := visual_lines_for_line(pane, line);
    segment_index := segment_index_for_col(segments, col);
    if cursor.goal_column < 0 {
        cursor.goal_column = col - segments[segment_index].start;
    }

    step := ifx delta > 0 then 1 else -1;
    remaining := ifx delta > 0 then delta else -delta;
    while remaining > 0 {
        remaining -= 1;
        if step > 0 {
            if segment_index + 1 < segments.count {
                segment_index += 1;
            } else if line + 1 < line_count(buffer) {
                line += 1;
                segments = visual_lines_for_line(pane, line);
                segment_index = 0;
            } else {
                cursor.position = buffer_size(buffer);
                            return;
            }
        } else {
            if segment_index > 0 {
                segment_index -= 1;
            } else if line > 0 {
                line -= 1;
                segments = visual_lines_for_line(pane, line);
                segment_index = segments.count - 1;
            } else {
                cursor.position = 0;
                            return;
            }
        }
    }

    segment := segments[segment_index];
    target_col := segment.start + min(cursor.goal_column, segment.count);
    cursor.position = buffer.lines[line].offset + target_col;
}

// Logical line start/end (Emacs C-a/C-e), unlike the visual
// move_to_line_start/end above.
move_to_logical_line_start :: (using pane: *Pane, cursor: *Cursor) {
    line, _ := position_to_line_col(buffer, cursor.position);
    cursor.position = buffer.lines[line].offset;
    cursor.goal_column = -1;
}

move_to_logical_line_end :: (using pane: *Pane, cursor: *Cursor) {
    line, _ := position_to_line_col(buffer, cursor.position);
    info := buffer.lines[line];
    cursor.position = info.offset + info.length;
    // Step back over the trailing newline, if any.
    while cursor.position > info.offset &&
          (buffer_byte(buffer, cursor.position - 1) == #char "\n" ||
           buffer_byte(buffer, cursor.position - 1) == #char "\r") {
        cursor.position -= 1;
    }
    cursor.goal_column = -1;
}

move_to_buffer_start :: (using pane: *Pane, cursor: *Cursor) {
    cursor.position = 0;
    cursor.goal_column = -1;
}

move_to_buffer_end :: (using pane: *Pane, cursor: *Cursor) {
    cursor.position = buffer_size(buffer);
    cursor.goal_column = -1;
}

// Word constituents for M-f/M-b: ASCII letters, digits, underscore,
// and any non-ASCII byte (a rough stand-in for Unicode letters).
is_word_byte :: (byte: u8) -> bool {
    return byte >= 128 ||
           (byte >= #char "a" && byte <= #char "z") ||
           (byte >= #char "A" && byte <= #char "Z") ||
           (byte >= #char "0" && byte <= #char "9") ||
           byte == #char "_";
}

move_forward_word :: (using pane: *Pane, cursor: *Cursor) {
    sync_line_cache(pane);
    size := buffer_size(buffer);
    while cursor.position < size &&
          !is_word_byte(buffer_byte(buffer, cursor.position)) {
        cursor.position += 1;
    }
    while cursor.position < size &&
          is_word_byte(buffer_byte(buffer, cursor.position)) {
        cursor.position += 1;
    }
    cursor.goal_column = -1;
}

move_backward_word :: (using pane: *Pane, cursor: *Cursor) {
    sync_line_cache(pane);
    while cursor.position > 0 &&
          !is_word_byte(buffer_byte(buffer, cursor.position - 1)) {
        cursor.position -= 1;
    }
    while cursor.position > 0 &&
          is_word_byte(buffer_byte(buffer, cursor.position - 1)) {
        cursor.position -= 1;
    }
    cursor.goal_column = -1;
}


// Pane-level movement: every cursor moves, scrolling follows
// the primary. No merge here: navigation never collapses
// cursors, even when clamping lands several on one position.
move_all_cursors :: (using pane: *Pane, move: #type (pane: *Pane, cursor: *Cursor)) {
    for * cursors move(pane, it);
    ensure_cursor_visible(pane);
}

move_forward_char :: (using pane: *Pane) {
    move_all_cursors(pane, move_forward_char);
}

move_backward_char :: (using pane: *Pane) {
    move_all_cursors(pane, move_backward_char);
}

move_to_line_start :: (using pane: *Pane) {
    move_all_cursors(pane, move_to_line_start);
}

move_to_line_end :: (using pane: *Pane) {
    move_all_cursors(pane, move_to_line_end);
}

move_line_down :: (using pane: *Pane) {
    move_all_cursors(pane, move_line_down);
}

move_line_up :: (using pane: *Pane) {
    move_all_cursors(pane, move_line_up);
}

move_to_logical_line_start :: (using pane: *Pane) {
    move_all_cursors(pane, move_to_logical_line_start);
}

move_to_logical_line_end :: (using pane: *Pane) {
    move_all_cursors(pane, move_to_logical_line_end);
}

move_to_buffer_start :: (using pane: *Pane) {
    move_all_cursors(pane, move_to_buffer_start);
}

move_to_buffer_end :: (using pane: *Pane) {
    move_all_cursors(pane, move_to_buffer_end);
}

move_forward_word :: (using pane: *Pane) {
    move_all_cursors(pane, move_forward_word);
}

move_backward_word :: (using pane: *Pane) {
    move_all_cursors(pane, move_backward_word);
}

// Width of a text prefix at this pane's font size, measured the
// same way it was shaped. Temporary allocations are temp.
measure_text :: (using pane: *Pane, text: string) -> float {
    auto_release_temp();
    if text.count == 0 return 0;
    set_font_size(font_size);
    set_font_style(.NONE);
    lines := get_visual_lines(text, 0xFFFF_FFFF,, temp);
    defer for lines destroy_line(it,, temp);
    if !lines.count return 0;
    // Advance, not Line.width: width trims trailing spaces.
    draws, advance := get_draws(lines[0], .{0, 0},, temp);
    return xx advance.x;
}

// Byte offset nearest to a point in pane pixel coordinates
// (origin top-left of the viewport). y picks the visual row
// counting from top_line_index; x picks the nearest codepoint
// boundary in that segment by shaped prefix width. Clicks past
// the text clamp to the segment/buffer end.
position_at_point :: (using pane: *Pane, x: float, y: float) -> s64 {
    sync_line_cache(pane);
    auto_release_temp();

    target_row: s64 = 0;
    if y > 0 {
        target_row = cast(s64) (y / pane_line_height(pane));
    }

    line_index := top_line_index;
    while line_index < line_count(buffer) {
        segments := visual_lines_for_line(pane, line_index);
        for segments {
            segment := it;
            if target_row > 0 {
                target_row -= 1;
                continue;
            }

            text := get_line(buffer, line_index,, temp);
            while text.count > 0 &&
                  (text.data[text.count - 1] == #char "\n" ||
                   text.data[text.count - 1] == #char "\r") {
                text.count -= 1;
            }
            segment_text: string;
            segment_text.data = text.data + segment.start;
            segment_text.count = segment.count;

            // Codepoint boundaries within the segment, temp.
            boundaries: [..] s64;
            boundaries.allocator = temp;
            array_add(*boundaries, 0);
            i: s64 = 1;
            while i < segment_text.count {
                if !is_utf8_continuation(segment_text.data[i]) {
                    array_add(*boundaries, i);
                }
                i += 1;
            }
            array_add(*boundaries, segment_text.count);

            // Binary search: last boundary whose prefix fits in x,
            // then take the nearer of it and the next boundary.
            lo: s64 = 0;
            hi := boundaries.count - 1;
            while lo < hi {
                mid := (lo + hi + 1) / 2;
                prefix: string;
                prefix.data = segment_text.data;
                prefix.count = boundaries[mid];
                if measure_text(pane, prefix) <= x {
                    lo = mid;
                } else {
                    hi = mid - 1;
                }
            }
            chosen := boundaries[lo];
            if lo + 1 < boundaries.count {
                before: string;
                before.data = segment_text.data;
                before.count = boundaries[lo];
                after: string;
                after.data = segment_text.data;
                after.count = boundaries[lo + 1];
                midpoint := (measure_text(pane, before) +
                             measure_text(pane, after)) * 0.5;
                if x >= midpoint {
                    chosen = boundaries[lo + 1];
                }
            }
            return buffer.lines[line_index].offset + segment.start + chosen;
        }
        line_index += 1;
    }

    return buffer_size(buffer);
}

move_page_down :: (using pane: *Pane) {
    page := visible_line_count(pane);
    top_line_index = min(top_line_index + page, max(line_count(buffer) - 1, 0));
    for * cursors move_visual_lines(pane, it, page);
    ensure_cursor_visible(pane);
}

move_page_up :: (using pane: *Pane) {
    page := visible_line_count(pane);
    top_line_index = max(top_line_index - page, 0);
    for * cursors move_visual_lines(pane, it, -page);
    ensure_cursor_visible(pane);
}

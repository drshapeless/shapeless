// Multiple cursors, after multiple-cursors.el. The pane holds
// every cursor (pane.cursors, primary first); movement applies
// to all of them (pane.jai), and the editing helpers here apply
// an edit at every cursor. Edits run in descending position
// order and adjust the other cursors' positions and marks, so
// offsets stay valid. Typing and delete coalesce through
// per-cursor sessions in the buffer (multiple_sessions);
// other multi-cursor edits are one undo group.
// C-g (keyboard_quit) drops the extra cursors, and a mouse
// click resets to one. The add/mark commands are unbound by
// default (M-x reaches them); bind C-> to mark_next_like_this
// for the multiple-cursors.el default.

Range :: struct {
    start: s64;
    end:   s64;
}

// Insert text at every cursor. Typing (single characters,
// newline, tab) coalesces into one undo step across
// consecutive keystrokes: one cursor through the buffer
// session, several through per-cursor sessions, so a word
// typed char by char undoes whole. Marks clear, unless
// mark_start (yank: mark at the start of the inserted text,
// point at the end). Yank is not typing: it is one undo group.
insert_text_at_cursors :: (pane: *Pane, text: string,
                           typing := false, mark_start := false) {
    if text.count == 0 return;
    auto_release_temp();
    // Navigation may leave duplicated cursors; an edit must
    // not apply twice at one position.
    merge_cursors(pane);
    if pane.cursors.count == 1 {
        cursor := primary_cursor(pane);
        start := cursor.position;
        // Continuing the typing session keeps the cursor
        // record from its first keystroke.
        session := *pane.buffer.session;
        coalesce := typing &&
            text.count <= MAX_SESSION_SIZE &&
            session.kind == .INSERT &&
            session.count > 0 &&
            session.expected_position == start &&
            session.count + text.count <= MAX_SESSION_SIZE;
        begin_cursor_record(pane.buffer, cursor_states(pane),
                            coalesce);
        if typing {
            insert_typing(pane.buffer, start, text);
        } else {
            insert(pane.buffer, start, text);
        }
        cursor.mark_position = ifx mark_start then start else -1;
        cursor.position = start + text.count;
        cursor.goal_column = -1;
        ensure_cursor_visible(pane);
        end_cursor_record(pane.buffer, cursor_states(pane));
        return;
    }

    if typing && text.count <= MAX_SESSION_SIZE {
        // Continue the per-cursor sessions, or flush and start
        // fresh ones when the keystroke does not continue them
        // (movement, cursor change, another pane) or a session
        // would overflow MAX_SESSION_SIZE.
        positions: [..] s64;
        positions.allocator = temp;
        counts: [..] s64;
        counts.allocator = temp;
        for pane.cursors {
            array_add(*positions, it.position);
            array_add(*counts, text.count);
        }
        coalesce :=
            multiple_sessions_match(pane.buffer, pane, .INSERT,
                                    positions) &&
            !multiple_sessions_would_overflow(pane.buffer, counts);
        begin_cursor_record(pane.buffer, cursor_states(pane),
                            coalesce);
        if !coalesce {
            start_multiple_sessions(pane.buffer, pane,
                                    pane.cursors.count, .INSERT);
        }
        for i: cursor_indices_descending(pane) {
            position := pane.cursors[i].position;
            session := *pane.buffer.multiple_sessions[i];
            ok := session_record_insert(pane.buffer, session,
                                        position, text);
            assert(ok, "session insert must coalesce");
            adjust_cursors_after_insert(pane, position,
                                        text.count, i);
            adjust_multiple_sessions_after_insert(pane.buffer,
                                                  position,
                                                  text.count, i);
            pane.cursors[i].mark_position =
                ifx mark_start then position else -1;
            pane.cursors[i].position = position + text.count;
            pane.cursors[i].goal_column = -1;
        }
    } else {
        begin_cursor_record(pane.buffer, cursor_states(pane),
                            false);
        begin_undo_group(pane.buffer);
        for i: cursor_indices_descending(pane) {
            position := pane.cursors[i].position;
            insert(pane.buffer, position, text);
            adjust_cursors_after_insert(pane, position,
                                        text.count, i);
            pane.cursors[i].mark_position =
                ifx mark_start then position else -1;
            pane.cursors[i].position = position + text.count;
            pane.cursors[i].goal_column = -1;
        }
        end_undo_group(pane.buffer);
    }
    merge_cursors(pane);
    ensure_cursor_visible(pane);
    end_cursor_record(pane.buffer, cursor_states(pane));
}

// Delete one codepoint at every cursor, forward or backward.
// Consecutive deletes coalesce into one undo step, one cursor
// through the buffer session and several through per-cursor
// sessions; switching direction breaks the session. Marks
// clear (delete-selection-mode off).
delete_at_cursors :: (pane: *Pane, forward: bool) {
    auto_release_temp();
    merge_cursors(pane);
    if pane.cursors.count == 1 {
        cursor := primary_cursor(pane);
        size: s64;
        if forward {
            if cursor.position < buffer_size(pane.buffer) {
                size = codepoint_size_forward(pane.buffer,
                                              cursor.position);
            }
        } else if cursor.position > 0 {
            size = codepoint_size_backward(pane.buffer,
                                           cursor.position);
        }
        session := *pane.buffer.session;
        coalesce := size > 0 && size <= MAX_SESSION_SIZE &&
            session.kind == .DELETE &&
            session.count > 0 &&
            session.expected_position == cursor.position &&
            session.count + size <= MAX_SESSION_SIZE;
        begin_cursor_record(pane.buffer, cursor_states(pane),
                            coalesce);
        if forward {
            if cursor.position < buffer_size(pane.buffer) {
                size := codepoint_size_forward(pane.buffer,
                                               cursor.position);
                delete_forward(pane.buffer, cursor.position, size);
            }
        } else if cursor.position > 0 {
            size := codepoint_size_backward(pane.buffer,
                                            cursor.position);
            delete_backward(pane.buffer, cursor.position, size);
            cursor.position -= size;
        }
        cursor.goal_column = -1;
        clear_mark(cursor);
        ensure_cursor_visible(pane);
        end_cursor_record(pane.buffer, cursor_states(pane));
        return;
    }

    kind := ifx forward then Session_Kind.DELETE_FORWARD
            else Session_Kind.DELETE_BACKWARD;
    // Per-cursor delete sizes first: a cursor at the buffer
    // edge deletes nothing and its session stays empty.
    positions: [..] s64;
    positions.allocator = temp;
    sizes: [..] s64;
    sizes.allocator = temp;
    for pane.cursors {
        size: s64;
        if forward {
            if it.position < buffer_size(pane.buffer) {
                size = codepoint_size_forward(pane.buffer,
                                              it.position);
            }
        } else if it.position > 0 {
            size = codepoint_size_backward(pane.buffer,
                                           it.position);
        }
        array_add(*positions, it.position);
        array_add(*sizes, size);
    }
    coalesce :=
        multiple_sessions_match(pane.buffer, pane, kind,
                                positions) &&
        !multiple_sessions_would_overflow(pane.buffer, sizes);
    begin_cursor_record(pane.buffer, cursor_states(pane),
                        coalesce);
    if !coalesce {
        start_multiple_sessions(pane.buffer, pane,
                                pane.cursors.count, kind);
    }
    for i: cursor_indices_descending(pane) {
        position := pane.cursors[i].position;
        size := sizes[i];
        if size > 0 {
            session := *pane.buffer.multiple_sessions[i];
            ok: bool;
            if forward {
                ok = session_record_delete_forward(pane.buffer,
                                                   session,
                                                   position, size);
            } else {
                ok = session_record_delete_backward(pane.buffer,
                                                    session,
                                                    position, size);
            }
            assert(ok, "session delete must coalesce");
            start := ifx forward then position else position - size;
            adjust_cursors_after_delete(pane, start, start + size,
                                        i);
            adjust_multiple_sessions_after_delete(pane.buffer,
                                                  start,
                                                  start + size, i);
            pane.cursors[i].position = start;
        }
        pane.cursors[i].goal_column = -1;
        pane.cursors[i].mark_position = -1;
    }
    merge_cursors(pane);
    ensure_cursor_visible(pane);
    end_cursor_record(pane.buffer, cursor_states(pane));
}

// Sort ranges by start and merge overlapping or adjacent ones.
// Input and result live in temp.
merge_ranges :: (ranges: [] Range) -> [] Range {
    result: [..] Range;
    result.allocator = temp;
    // Insertion sort by start; range counts are small.
    sorted: [..] Range;
    sorted.allocator = temp;
    for ranges {
        if it.end <= it.start continue;
        index := sorted.count;
        while index > 0 && sorted[index - 1].start > it.start {
            index -= 1;
        }
        array_insert_at(*sorted, it, index);
    }
    for sorted {
        if result.count > 0 &&
           it.start <= result[result.count - 1].end {
            if it.end > result[result.count - 1].end {
                result[result.count - 1].end = it.end;
            }
        } else {
            array_add(*result, it);
        }
    }
    return result;
}

// The regions of every cursor, merged. Temp.
cursor_regions :: (pane: *Pane) -> [] Range {
    ranges: [..] Range;
    ranges.allocator = temp;
    for * pane.cursors {
        ok, start, end := selection_range(it);
        if ok && end > start {
            array_add(*ranges, .{start = start, end = end});
        }
    }
    return merge_ranges(ranges);
}

// Kill-ring text for several ranges: joined with newlines in
// buffer order. The result is heap, owned by the caller (the
// kill ring). One range is its exact text.
ranges_text :: (pane: *Pane, ranges: [] Range) -> string {
    auto_release_temp();
    if ranges.count == 1 {
        return get_range(pane.buffer, ranges[0].start,
                         ranges[0].end);
    }
    builder: String_Builder;
    for ranges {
        if it_index > 0 print_to_builder(*builder, "\n");
        text := get_range(pane.buffer, it.start, it.end,, temp);
        print_to_builder(*builder, "%", text);
    }
    return builder_to_string(*builder);
}

// Delete merged ranges (ascending) as one undo group, highest
// first. Cursors inside a range land at its start; marks clear.
delete_ranges :: (pane: *Pane, ranges: [] Range) {
    if ranges.count == 0 return;
    auto_release_temp();
    merge_cursors(pane);
    begin_cursor_record(pane.buffer, cursor_states(pane), false);
    begin_undo_group(pane.buffer);
    i := ranges.count - 1;
    while i >= 0 {
        range := ranges[i];
        delete(pane.buffer, range.start, range.end - range.start);
        adjust_cursors_after_delete(pane, range.start, range.end,
                                    -1);
        i -= 1;
    }
    end_undo_group(pane.buffer);
    clear_all_marks(pane);
    for * pane.cursors it.goal_column = -1;
    merge_cursors(pane);
    ensure_cursor_visible(pane);
    end_cursor_record(pane.buffer, cursor_states(pane));
}

// Word bounds around a position. ok is false when the position
// is not on a word byte.
word_bounds_at :: (buffer: *Buffer, position: s64)
        -> (ok: bool, start: s64, end: s64) {
    size := buffer_size(buffer);
    start := min(max(position, 0), size);
    // Point just after a word still counts as on it.
    if start == size ||
       !is_word_byte(buffer_byte(buffer, start)) {
        if start > 0 && is_word_byte(buffer_byte(buffer, start - 1)) {
            start -= 1;
        } else {
            return false, 0, 0;
        }
    }
    end := start;
    while start > 0 && is_word_byte(buffer_byte(buffer, start - 1)) {
        start -= 1;
    }
    while end < size && is_word_byte(buffer_byte(buffer, end)) {
        end += 1;
    }
    return true, start, end;
}

// The primary cursor's region, selecting the word at point
// first when there is no region (multiple-cursors.el style).
// ok is false when there is neither.
ensure_primary_region :: (pane: *Pane)
        -> (ok: bool, start: s64, end: s64) {
    cursor := primary_cursor(pane);
    ok: bool;
    start: s64;
    end: s64;
    ok, start, end = selection_range(cursor);
    if ok && end > start return true, start, end;
    word_ok, word_start, word_end :=
        word_bounds_at(pane.buffer, cursor.position);
    if !word_ok return false, 0, 0;
    cursor.mark_position = word_start;
    cursor.position = word_end;
    cursor.goal_column = -1;
    return true, word_start, word_end;
}

// Is this exact range already some cursor's region?
region_is_selected :: (pane: *Pane, start: s64, end: s64) -> bool {
    for * pane.cursors {
        ok, region_start, region_end := selection_range(it);
        if ok && region_start == start && region_end == end {
            return true;
        }
    }
    return false;
}

// Byte search; -1 when absent.
find_occurrence :: (text: string, needle: string, from: s64) -> s64 {
    i := max(from, 0);
    while i + needle.count <= text.count {
        match := true;
        for j: 0..needle.count - 1 {
            if text.data[i + j] != needle.data[j] {
                match = false;
                break;
            }
        }
        if match return i;
        i += 1;
    }
    return -1;
}

cursor_at_position :: (pane: *Pane, position: s64) -> bool {
    for pane.cursors {
        if it.position == position return true;
    }
    return false;
}

add_cursor_at_region :: (pane: *Pane, start: s64, end: s64) {
    // Cursor identity changes; sessions flush first.
    flush_multiple_sessions(pane.buffer);
    array_add(*pane.cursors, .{
        position = end,
        mark_position = start,
        goal_column = -1,
    });
}

// mc/mark-next-like-this: select the word at point if needed,
// then add a cursor selecting the next occurrence of the
// region, wrapping around and skipping occurrences already
// selected.
mark_next_like_this :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    auto_release_temp();
    ok, start, end := ensure_primary_region(pane);
    if !ok return .{handled = true};
    text := get_text(pane.buffer,, temp);
    needle: string;
    needle.data = text.data + start;
    needle.count = end - start;

    // Search after the region, then wrap to the beginning.
    search_from := end;
    wrapped := false;
    while true {
        found := find_occurrence(text, needle, search_from);
        if found < 0 {
            if wrapped break;
            wrapped = true;
            search_from = 0;
            continue;
        }
        if found == start && wrapped break;
        if !region_is_selected(pane, found, found + needle.count) {
            add_cursor_at_region(pane, found, found + needle.count);
            break;
        }
        search_from = found + 1;
    }
    ensure_cursor_visible(pane);
    return .{handled = true};
} @interactive

// mc/mark-all-like-this: a cursor on every occurrence.
mark_all_like_this :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    auto_release_temp();
    ok, start, end := ensure_primary_region(pane);
    if !ok return .{handled = true};
    text := get_text(pane.buffer,, temp);
    needle: string;
    needle.data = text.data + start;
    needle.count = end - start;

    search_from: s64 = 0;
    while true {
        found := find_occurrence(text, needle, search_from);
        if found < 0 break;
        if !region_is_selected(pane, found, found + needle.count) {
            add_cursor_at_region(pane, found, found + needle.count);
        }
        search_from = found + 1;
    }
    ensure_cursor_visible(pane);
    return .{handled = true};
} @interactive

// Add a cursor one visual line below the lowest cursor, or
// above the highest, same goal column, so repeating the
// command stacks cursors line by line. No-op at the buffer
// edge or when a cursor is already there.
add_cursor_below :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    add_cursor_vertical(pane, 1);
    return .{handled = true};
} @interactive

add_cursor_above :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    add_cursor_vertical(pane, -1);
    return .{handled = true};
} @interactive

// delta is +1 below, -1 above. At the first/last visual row
// vertical movement clamps to buffer start/end instead of
// changing row; that is a no-op here, detected by the visual
// segment not changing.
add_cursor_vertical :: (pane: *Pane, delta: s64) {
    // Base is the extreme cursor in the direction of travel,
    // not the primary: below the lowest, above the highest.
    base := primary_cursor(pane);
    for * pane.cursors {
        if delta > 0 {
            if it.position > base.position base = it;
        } else if it.position < base.position {
            base = it;
        }
    }
    before_line, _, before_segment :=
        cursor_visual_line(pane, base);
    cursor := base.*;
    move_visual_lines(pane, *cursor, delta);
    after_line, _, after_segment :=
        cursor_visual_line(pane, *cursor);
    if after_line == before_line &&
       after_segment.start == before_segment.start {
        return;
    }
    if cursor_at_position(pane, cursor.position) return;
    flush_multiple_sessions(pane.buffer);
    cursor.mark_position = -1;
    array_add(*pane.cursors, cursor);
}

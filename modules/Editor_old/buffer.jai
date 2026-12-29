MAX_SESSION_SIZE :: 256;

Buffer :: struct {
    name: string;
    file_path: string;
    gap: Gap;

    lines: [..] Line_Info;

    undo_tree: [..] Undo_Node;
    current_undo_index: s64;
    // Undo grouping: while group_depth > 0, pushed actions
    // become children of one GROUP node instead of separate
    // history steps, so a multi-cursor command undoes as one.
    // The group node is created lazily on the first action, so
    // an empty group leaves no trace. group_index is that node,
    // -1 until created.
    group_depth: s64;
    group_index: s64 = -1;
    undo_pool: Flat_Pool;
    undo_allocator: Allocator;

    session_pool: Flat_Pool;
    session_allocator: Allocator;
    // The single-cursor typing/delete session.
    session: Edit_Session;
    // For multiple cursors: one typing/delete session per
    // cursor, index-aligned with the owning pane's cursors.
    // Each session coalesces its own cursor's keystrokes, like
    // the single session above; on a break they flush together
    // as one SESSION_GROUP undo step, so a word typed at
    // several cursors undoes whole. Non-typing multi-cursor
    // edits (kill, yank) use a plain GROUP instead.
    multiple_sessions: [..] Edit_Session;
    multiple_session_kind: Session_Kind;
    // The pane that owns multiple_sessions, so another pane on
    // the same buffer does not append to its sessions. The
    // buffer does not know the Pane type; identity only.
    multiple_session_owner: *void;

    // Cursor record for the edit in progress (see
    // begin_cursor_record): the pane snapshots its cursors
    // before and after an edit command, and the snapshots
    // attach to the undo node the edit creates, so undo and
    // redo restore cursor positions, not just text. Pending
    // state covers sessions, whose node is only created at
    // flush time, long after the keystrokes. Snapshots live
    // in the undo allocator and are never freed individually.
    pending_cursors_before: [] Cursor_State;
    pending_cursors_after:  [] Cursor_State;
    pending_cursors_valid:  bool;
    // Node already created for the edit in progress, waiting
    // for its after snapshot; -1 when the node does not exist
    // yet (session) or no edit is being recorded.
    cursors_after_node: s64 = -1;

    // An ever increasing number the track the line changes for
    // outside pane to catch up.
    version: u64;
    line_modifications: [1024] Line_Modification;
    line_modification_index: s64;
}

Line_Info :: struct {
    offset: s64;
    length: s64;
}

Action_Kind :: enum {
    NONE;
    INSERT;
    DELETE;
    GROUP;
    REPLACE;
    // A flushed set of per-cursor sessions. Its children are
    // one coalesced action per cursor, positions in the
    // coordinates from before the session, stored descending.
    // Applying differs from GROUP: see apply_undo_node.
    SESSION_GROUP;
}

// What kind of edit a session is coalescing. Backward and
// forward delete are separate sessions, matching the
// single-cursor session's expected-position check.
Session_Kind :: enum {
    NONE;
    INSERT;
    DELETE_BACKWARD;
    DELETE_FORWARD;
}

Edit_Action :: struct {
    kind: Action_Kind;
    position: s64;
    text: string;
}

// One cursor's restorable state: point and mark. The buffer
// does not know the Pane Cursor type (goal column and all);
// this is the part undo restores.
Cursor_State :: struct {
    position:      s64;
    mark_position: s64 = -1;
}

// The undo history is a tree, so undoing and then editing does not
// destroy the redo branch: the new edit becomes another child, and
// redo follows the last child. Node 0 is always the root, with kind
// NONE and no parent. Children are node indices, not pointers, so
// the tree array can reallocate freely.
Undo_Node :: struct {
    action: Edit_Action;
    parent: s64 = -1;
    // History children: edits made after this node. Redo follows the
    // last one.
    children: [..] s64;
    // For GROUP and REPLACE nodes only: the actions that make up the
    // group. These are separate from children, because the group node
    // is also the current tip after a replace, so the next edit would
    // otherwise become a group child and be re-applied when the group
    // is undone.
    group_children: [..] s64;
    // Cursor snapshots from before and after the edit, for
    // the pane that made it. Empty when the edit was made
    // directly through the buffer API with no pane recording
    // (loading a file, tests); undo then leaves cursors
    // where they are. Only the history-step node carries
    // them: group children do not.
    cursors_before: [] Cursor_State;
    cursors_after:  [] Cursor_State;
}

Edit_Session :: struct {
    using action: Edit_Action;

    expected_position: s64 = -1;

    memory: [MAX_SESSION_SIZE] u8;
    count: s64;
}

Line_Modification_Kind :: enum {
    MODIFIED;
    INSERT;
    DELETE;
}

Line_Modification :: struct {
    version: u64;
    kind: Line_Modification_Kind;
    line_index: s64;
    count: s64;
}

init :: (using buffer: *Buffer, size: s64) {
    init(*gap, size);
    init_buffer_common(buffer);
    index_lines(buffer);
}

init :: (using buffer: *Buffer, s: string) {
    init(*gap, max(s.count, GAP_GROW_SIZE));
    insert(*gap, 0, s);
    init_buffer_common(buffer);
    index_lines(buffer);
}

// Both init paths go through here, so a buffer created from a string
// has the same undo tree and allocators as an empty one.
init_buffer_common :: (using buffer: *Buffer) {
    undo_allocator = .{flat_pool_allocator_proc, *undo_pool};
    session_allocator = .{flat_pool_allocator_proc, *session_pool};

    array_reset_keeping_memory(*undo_tree);
    tree_new(*undo_tree, .{kind = .NONE});
    current_undo_index = 0;
    group_depth = 0;
    group_index = -1;
    multiple_session_kind = .NONE;
    multiple_session_owner = null;
    pending_cursors_before = .{};
    pending_cursors_after = .{};
    pending_cursors_valid = false;
    cursors_after_node = -1;
    array_reset_keeping_memory(*multiple_sessions);

    session.kind = .NONE;
    session.position = 0;
    session.text = "";
    session.expected_position = -1;
    session.count = 0;

    version = 0;
    line_modification_index = 0;
}

deinit :: (using buffer: *Buffer) {
    deinit(*gap);
    for undo_tree {
        array_free(it.children);
        array_free(it.group_children);
    }
    array_free(undo_tree);
    array_free(multiple_sessions);
    fini(*undo_pool);
    fini(*session_pool);
    array_free(lines);
}

tree_new :: (tree: *[..] Undo_Node, action: Edit_Action) -> s64 {
    array_add(tree, .{action = action});
    return tree.count - 1;
}

tree_add_child :: (tree: *[..] Undo_Node, parent: s64, child: s64) {
    array_add(*tree.data[parent].children, child);
    tree.data[child].parent = parent;
}

tree_add_group_child :: (tree: *[..] Undo_Node, parent: s64, child: s64) {
    array_add(*tree.data[parent].group_children, child);
    tree.data[child].parent = parent;
}

insert :: (using buffer: *Buffer, position: s64, s: string) {
    push_active_sessions_to_undo(buffer);

    insert(*gap, position, s);

    action := Edit_Action.{
        kind = .INSERT,
        position = position,
        text = copy_string(s,, undo_allocator),
    };

    push_action(buffer, action);

    update_line_index_after_insertion(buffer, position, s);
}

// Session recording, shared by the single-cursor session and
// the per-cursor multiple_sessions. A session coalesces
// consecutive inserts or deletes at one cursor: expected_position
// is where the cursor must be for the next keystroke to
// continue it (it mirrors the cursor, so movement breaks the
// session by mismatch), and position is where the coalesced
// action sits in the coordinates from before the session.
// Other cursors' edits shift expected_position but never
// position; that is what makes a flushed SESSION_GROUP apply
// correctly in both directions. Deleted text is stored at the
// end of session.memory, so a backward delete can prepend the
// chunk it just removed and the session text stays in buffer
// order.
//
// Each record function returns false, editing nothing, when
// the keystroke cannot coalesce into the session (wrong kind,
// cursor moved, or MAX_SESSION_SIZE would overflow); the
// caller flushes and retries on a fresh session. An empty
// session always accepts and starts at the given position.
session_record_insert :: (using buffer: *Buffer,
                          edit_session: *Edit_Session,
                          position: s64, s: string) -> bool {
    if edit_session.count > 0 {
        if edit_session.kind != .INSERT ||
           edit_session.expected_position != position ||
           edit_session.count + s.count > MAX_SESSION_SIZE {
            return false;
        }
    } else {
        edit_session.kind = .INSERT;
        edit_session.position = position;
        edit_session.count = 0;
    }
    edit_session.expected_position = position + s.count;
    memcpy(edit_session.memory.data + edit_session.count, s.data, s.count);
    edit_session.count += s.count;

    insert(*gap, position, s);
    update_line_index_after_insertion(buffer, position, s);
    return true;
}

session_record_delete_backward :: (using buffer: *Buffer,
                                   edit_session: *Edit_Session,
                                   position: s64,
                                   size: s64) -> bool {
    if edit_session.count > 0 {
        if edit_session.kind != .DELETE ||
           edit_session.expected_position != position ||
           edit_session.count + size > MAX_SESSION_SIZE {
            return false;
        }
        edit_session.position -= size;
    } else {
        edit_session.kind = .DELETE;
        edit_session.position = position - size;
        edit_session.count = 0;
    }
    edit_session.expected_position = position - size;
    chunk: string;
    chunk.count = size;
    chunk.data = edit_session.memory.data + edit_session.memory.count -
                 edit_session.count - size;
    slice(*gap, position - size, size, chunk.data);
    edit_session.count += size;

    delete(*gap, position - size, size);
    // The deleted text starts at position - size, not at position.
    chunk.data = edit_session.memory.data + edit_session.memory.count -
                 edit_session.count;
    chunk.count = size;
    update_line_index_after_deletion(buffer, position - size, chunk);
    return true;
}

session_record_delete_forward :: (using buffer: *Buffer,
                                  edit_session: *Edit_Session,
                                  position: s64,
                                  size: s64) -> bool {
    if edit_session.count > 0 {
        if edit_session.kind != .DELETE ||
           edit_session.expected_position != position ||
           edit_session.count + size > MAX_SESSION_SIZE {
            return false;
        }
        // The cursor does not move on a forward delete, so the
        // next forward delete is expected at the same position.
        // The new chunk belongs after the text already in the
        // session, so shift that text towards the front to make
        // room at the end.
        memmove(edit_session.memory.data + edit_session.memory.count -
                edit_session.count - size,
                edit_session.memory.data + edit_session.memory.count -
                edit_session.count,
                edit_session.count);
    } else {
        edit_session.kind = .DELETE;
        edit_session.position = position;
        edit_session.count = 0;
    }
    edit_session.expected_position = position;
    chunk: string;
    chunk.count = size;
    chunk.data = edit_session.memory.data + edit_session.memory.count - size;
    slice(*gap, position, size, chunk.data);
    edit_session.count += size;

    delete(*gap, position, size);
    update_line_index_after_deletion(buffer, position, chunk);
    return true;
}

// insert_typing should never insert a string larger than 256 bytes,
// which does not make sense anyway.
insert_typing :: (using buffer: *Buffer, position: s64, s: string) {
    if s.count > MAX_SESSION_SIZE {
        insert(buffer, position, s);
        return;
    }
    flush_multiple_sessions(buffer);
    if !session_record_insert(buffer, *session, position, s) {
        push_active_session_to_undo(buffer);
        session_record_insert(buffer, *session, position, s);
    }
}

delete :: (using buffer: *Buffer, position: s64, size: s64) {
    auto_release_temp();
    push_active_sessions_to_undo(buffer);

    action := Edit_Action.{
        kind = .DELETE,
        position = position,
        text = slice(*gap, position, size,, undo_allocator),
    };

    push_action(buffer, action);

    delete(*gap, position, size);

    // Reusing the text from action to avoid calling slice again.
    update_line_index_after_deletion(buffer, position, action.text);
}

delete_backward :: (using buffer: *Buffer, position: s64, size: s64) {
    if size > MAX_SESSION_SIZE {
        delete(buffer, position - size, size);
        return;
    }
    flush_multiple_sessions(buffer);
    if !session_record_delete_backward(buffer, *session,
                                       position, size) {
        push_active_session_to_undo(buffer);
        session_record_delete_backward(buffer, *session,
                                       position, size);
    }
}

delete_forward :: (using buffer: *Buffer, position: s64, size: s64) {
    if size > MAX_SESSION_SIZE {
        delete(buffer, position, size);
        return;
    }
    flush_multiple_sessions(buffer);
    if !session_record_delete_forward(buffer, *session,
                                      position, size) {
        push_active_session_to_undo(buffer);
        session_record_delete_forward(buffer, *session,
                                      position, size);
    }
}

// replace is just a group of delete and insert
replace :: (using buffer: *Buffer, position: s64, size: s64, s: string) {
    push_active_sessions_to_undo(buffer);

    replace_action := Edit_Action.{
        kind = .REPLACE,
        position = position,
    };

    replace_action_index := tree_new(*buffer.undo_tree, replace_action);

    delete_action := Edit_Action.{
        kind = .DELETE,
        position = position,
        text = slice(*buffer.gap, position, size,, buffer.undo_allocator),
    };

    insert_action := Edit_Action.{
        kind = .INSERT,
        position = position,
        text = copy_string(s,, buffer.undo_allocator)
    };

    delete_action_index := tree_new(*buffer.undo_tree, delete_action);
    insert_action_index := tree_new(*buffer.undo_tree, insert_action);

    tree_add_group_child(*buffer.undo_tree, replace_action_index, delete_action_index);
    tree_add_group_child(*buffer.undo_tree, replace_action_index, insert_action_index);
    tree_add_child(*buffer.undo_tree, buffer.current_undo_index, replace_action_index);
    buffer.current_undo_index = replace_action_index;
    attach_cursor_record(buffer, replace_action_index);

    delete(*gap, position, size);
    insert(*gap, position, s);

    update_line_index_after_replacement(buffer, position, delete_action.text, s);
}

// The coalesced action a session flushes as. Text is copied
// into the undo allocator; the session memory is reused.
session_action :: (using buffer: *Buffer,
                   edit_session: *Edit_Session) -> Edit_Action {
    action := edit_session.action;
    if action.kind == {
    case .INSERT;
        action.text = .{count = edit_session.count,
                        data = edit_session.memory.data};
    case .DELETE;
        action.text = .{count = edit_session.count,
                        data = edit_session.memory.data +
                               edit_session.memory.count - edit_session.count};
    }
    action.text = copy_string(action.text,, undo_allocator);
    return action;
}

reset_session :: (edit_session: *Edit_Session) {
    edit_session.count = 0;
    edit_session.kind = .NONE;
    edit_session.position = 0;
    edit_session.expected_position = -1;
}

push_active_session_to_undo :: (using buffer: *Buffer) {
    if session.kind == .NONE || session.count == 0 return;
    push_action(buffer, session_action(buffer, *session));
    reset_session(*session);
}

// Flush every active session, single and per-cursor, as its
// own undo step. Plain edits, groups, undo, redo, and saving
// all break sessions this way.
push_active_sessions_to_undo :: (using buffer: *Buffer) {
    push_active_session_to_undo(buffer);
    flush_multiple_sessions(buffer);
}

// Does this keystroke continue the per-cursor sessions? Owner,
// kind, cursor count, and every nonempty session's expected
// position must match. Empty sessions (a cursor that could not
// edit, e.g. backward delete at buffer start) match anywhere;
// they start when their cursor first edits.
multiple_sessions_match :: (using buffer: *Buffer, owner: *void,
                            kind: Session_Kind,
                            positions: [] s64) -> bool {
    if multiple_session_kind != kind ||
       multiple_session_owner != owner ||
       multiple_sessions.count != positions.count {
        return false;
    }
    for i: 0..positions.count - 1 {
        edit_session := *multiple_sessions[i];
        if edit_session.count > 0 &&
           edit_session.expected_position != positions[i] {
            return false;
        }
    }
    return true;
}

// Would any session overflow MAX_SESSION_SIZE with this
// keystroke's per-cursor byte counts? The caller flushes and
// starts fresh sessions, so a session longer than
// MAX_SESSION_SIZE splits into several undo steps.
multiple_sessions_would_overflow :: (using buffer: *Buffer,
                                     counts: [] s64) -> bool {
    for i: 0..counts.count - 1 {
        if multiple_sessions[i].count + counts[i] >
           MAX_SESSION_SIZE {
            return true;
        }
    }
    return false;
}

// Start fresh per-cursor sessions for count cursors. Any
// active sessions flush first, as their own undo step.
start_multiple_sessions :: (using buffer: *Buffer, owner: *void,
                            count: s64, kind: Session_Kind) {
    push_active_sessions_to_undo(buffer);
    while multiple_sessions.count < count {
        array_add(*multiple_sessions, .{});
    }
    multiple_sessions.count = count;
    for * multiple_sessions reset_session(it);
    multiple_session_kind = kind;
    multiple_session_owner = owner;
}

// Flush the per-cursor sessions as one SESSION_GROUP undo
// step: one coalesced action per cursor that edited, stored
// descending by position. A single edited cursor flushes as a
// plain action; its position needs no group arithmetic.
flush_multiple_sessions :: (using buffer: *Buffer) {
    if multiple_session_kind == .NONE return;
    auto_release_temp();

    // Indices of sessions that edited, descending by position.
    indices: [..] s64;
    indices.allocator = temp;
    for i: 0..multiple_sessions.count - 1 {
        if multiple_sessions[i].count == 0 continue;
        index := indices.count;
        while index > 0 &&
              multiple_sessions[indices[index - 1]].position <
              multiple_sessions[i].position {
            index -= 1;
        }
        array_insert_at(*indices, i, index);
    }

    if indices.count == 1 {
        edit_session := *multiple_sessions[indices[0]];
        push_action(buffer, session_action(buffer, edit_session));
    } else if indices.count > 1 {
        group := tree_new(*undo_tree, .{kind = .SESSION_GROUP});
        tree_add_child(*undo_tree, current_undo_index, group);
        current_undo_index = group;
        attach_cursor_record(buffer, group);
        for indices {
            edit_session := *multiple_sessions[it];
            child := tree_new(*undo_tree,
                              session_action(buffer, edit_session));
            tree_add_group_child(*undo_tree, group, child);
        }
    }

    for * multiple_sessions reset_session(it);
    multiple_session_kind = .NONE;
    multiple_session_owner = null;
}

// After another cursor inserts or deletes, shift the sessions'
// expected positions with their cursors. Session positions
// stay in pre-session coordinates (see session_record_insert).
// The acting cursor is excluded; its record function already
// set its expected position.
adjust_multiple_sessions_after_insert :: (using buffer: *Buffer,
                                          position: s64,
                                          count: s64,
                                          except_index: s64) {
    for i: 0..multiple_sessions.count - 1 {
        if i == except_index continue;
        edit_session := *multiple_sessions[i];
        if edit_session.count > 0 &&
           edit_session.expected_position > position {
            edit_session.expected_position += count;
        }
    }
}

adjust_multiple_sessions_after_delete :: (using buffer: *Buffer,
                                          start: s64, end: s64,
                                          except_index: s64) {
    size := end - start;
    for i: 0..multiple_sessions.count - 1 {
        if i == except_index continue;
        edit_session := *multiple_sessions[i];
        if edit_session.count == 0 continue;
        if edit_session.expected_position >= end {
            edit_session.expected_position -= size;
        } else if edit_session.expected_position > start {
            edit_session.expected_position = start;
        }
    }
}

push_action :: (using buffer: *Buffer, action: Edit_Action) {
    i := tree_new(*undo_tree, action);
    if group_depth > 0 {
        if group_index < 0 {
            group_index = tree_new(*undo_tree, .{kind = .GROUP});
            tree_add_child(*undo_tree, current_undo_index,
                           group_index);
            current_undo_index = group_index;
            attach_cursor_record(buffer, group_index);
        }
        tree_add_group_child(*undo_tree, group_index, i);
    } else {
        tree_add_child(*undo_tree, current_undo_index, i);
        current_undo_index = i;
        attach_cursor_record(buffer, i);
    }
}

// Cursor recording. The pane calls begin_cursor_record with
// its cursor snapshot before an edit command and
// end_cursor_record after it. coalesce is true when the edit
// continues a typing/delete session: the before snapshot
// from the session's first keystroke stands, only the after
// snapshot updates, so undoing the session returns cursors
// to where the word started. A non-coalescing begin flushes
// active sessions first, attaching their record to the node
// the flush creates, then starts a fresh record.
//
// The record attaches to the history-step node when it is
// created (attach_cursor_record, from push_action, replace,
// and the session-group flush). Plain and group edits create
// their node mid-command, before the after snapshot exists,
// so cursors_after_node remembers where to write it; session
// edits create theirs at flush, when both snapshots are
// already pending.
copy_cursor_states :: (using buffer: *Buffer,
                       states: [] Cursor_State)
        -> [] Cursor_State {
    if states.count == 0 return .{};
    result := NewArray(states.count, Cursor_State,,
                       undo_allocator);
    for i: 0..states.count - 1 result[i] = states[i];
    return result;
}

begin_cursor_record :: (using buffer: *Buffer,
                        states: [] Cursor_State,
                        coalesce: bool) {
    if coalesce && pending_cursors_valid return;
    push_active_sessions_to_undo(buffer);
    pending_cursors_before = copy_cursor_states(buffer, states);
    pending_cursors_after = .{};
    pending_cursors_valid = true;
    cursors_after_node = -1;
}

end_cursor_record :: (using buffer: *Buffer,
                      states: [] Cursor_State) {
    if cursors_after_node >= 0 {
        undo_tree[cursors_after_node].cursors_after =
            copy_cursor_states(buffer, states);
        cursors_after_node = -1;
        pending_cursors_valid = false;
    } else if pending_cursors_valid {
        pending_cursors_after = copy_cursor_states(buffer, states);
    }
}

attach_cursor_record :: (using buffer: *Buffer,
                         node_index: s64) {
    if !pending_cursors_valid return;
    undo_tree[node_index].cursors_before = pending_cursors_before;
    undo_tree[node_index].cursors_after = pending_cursors_after;
    pending_cursors_before = .{};
    pending_cursors_after = .{};
    if undo_tree[node_index].cursors_after.count == 0 {
        // The after snapshot has not been taken yet; the
        // edit command is still running.
        cursors_after_node = node_index;
    } else {
        pending_cursors_valid = false;
    }
}

// Drop a record whose edit created no node (delete at the
// buffer edge, kill with nothing to kill), so it does not
// attach to a later edit. Undo and redo call this after
// flushing sessions.
clear_pending_cursor_record :: (using buffer: *Buffer) {
    pending_cursors_before = .{};
    pending_cursors_after = .{};
    pending_cursors_valid = false;
    cursors_after_node = -1;
}

// Begin/end an undo group, for a non-typing multi-cursor edit
// (kill, yank, delete ranges): its actions become children of
// one GROUP node and undo as one step. Nesting is counted;
// only the outermost pair matters. Active sessions flush
// before the group starts, so they stay their own undo step.
begin_undo_group :: (using buffer: *Buffer) {
    if group_depth == 0 {
        push_active_sessions_to_undo(buffer);
        group_index = -1;
    }
    group_depth += 1;
}

end_undo_group :: (using buffer: *Buffer) {
    if group_depth > 0 group_depth -= 1;
    if group_depth == 0 group_index = -1;
}

// Undo flushes any active sessions first, so a session is
// undone as one step. Returns false at the root.
undo :: (using buffer: *Buffer) -> bool {
    push_active_sessions_to_undo(buffer);
    clear_pending_cursor_record(buffer);

    if current_undo_index == 0 return false;

    apply_undo_node(buffer, current_undo_index, true);
    current_undo_index = undo_tree[current_undo_index].parent;

    return true;
}

// Redo follows the last child, which is the newest branch after an
// undo followed by a new edit. Returns false when there is no child.
redo :: (using buffer: *Buffer) -> bool {
    push_active_sessions_to_undo(buffer);
    clear_pending_cursor_record(buffer);

    children := undo_tree[current_undo_index].children;
    if children.count == 0 return false;

    current_undo_index = peek(children);
    apply_undo_node(buffer, current_undo_index, false);

    return true;
}

// Apply a node forwards or inversely, updating the gap and the line
// index without recording a new action. A group applies its children
// in order forwards, and in reverse order inversely, so a replace
// undoes its insert before restoring the deleted text.
//
// A session group is different: its children are coalesced
// per-cursor actions with positions from before the session,
// stored descending, and both directions apply descending.
// Forwards that is exact, since a higher edit does not move a
// lower position. Inversely the buffer is in post-session
// coordinates, so each position shifts by the total size of
// the session edits below it: inserted text sits that much
// later, deleted text left a gap that much earlier.
apply_undo_node :: (using buffer: *Buffer, node_index: s64, inverse: bool) {
    node := undo_tree[node_index];

    if node.action.kind == .SESSION_GROUP {
        total: s64;
        for node.group_children {
            total += undo_tree[it].action.text.count;
        }
        applied: s64; // size of children already applied (higher)
        for node.group_children {
            action := undo_tree[it].action;
            below := total - applied - action.text.count;
            position := action.position;
            if inverse {
                if action.kind == .INSERT {
                    position += below;
                } else {
                    position -= below;
                }
            }
            if (action.kind == .INSERT) != inverse {
                insert(*gap, position, action.text);
                update_line_index_after_insertion(buffer, position,
                                                  action.text);
            } else {
                delete(*gap, position, action.text.count);
                update_line_index_after_deletion(buffer, position,
                                                 action.text);
            }
            applied += action.text.count;
        }
        return;
    }

    if node.action.kind == .GROUP || node.action.kind == .REPLACE {
        if inverse {
            for < node.group_children {
                apply_undo_node(buffer, it, inverse);
            }
        } else {
            for node.group_children {
                apply_undo_node(buffer, it, inverse);
            }
        }
        return;
    }

    if node.action.kind == .NONE return;

    // INSERT forwards and DELETE inversely both insert the text;
    // the other two combinations delete it.
    if (node.action.kind == .INSERT) != inverse {
        insert(*gap, node.action.position, node.action.text);
        update_line_index_after_insertion(buffer, node.action.position, node.action.text);
    } else {
        delete(*gap, node.action.position, node.action.text.count);
        update_line_index_after_deletion(buffer, node.action.position, node.action.text);
    }
}

buffer_size :: (buffer: *Buffer) -> s64 {
    return gap_size(*buffer.gap);
}

line_count :: (buffer: *Buffer) -> s64 {
    return buffer.lines.count;
}

// Allocates. The line includes its trailing newline if it has one.
get_line :: (buffer: *Buffer, index: s64) -> string {
    if index < 0 || index >= buffer.lines.count return "";
    line := buffer.lines[index];
    return slice(*buffer.gap, line.offset, line.length);
}

// Allocates.
get_text :: (buffer: *Buffer) -> string {
    return to_string(*buffer.gap);
}

// Allocates with the context allocator; pass ,, temp for a
// temporary copy (kill ring passes nothing and owns the result).
get_range :: (buffer: *Buffer, start: s64, end: s64) -> string {
    size := buffer_size(buffer);
    from := min(max(start, 0), size);
    to := min(max(end, from), size);
    return slice(*buffer.gap, from, to - from);
}

// col is a byte offset within the line.
position_to_line_col :: (buffer: *Buffer, position: s64) -> (line: s64, col: s64) {
    line: s64;
    col: s64;

    pos := min(max(position, 0), buffer_size(buffer));
    line = find_line_index_of_position(buffer.lines, pos);
    col = pos - buffer.lines[line].offset;

    return line, col;
}

line_col_to_position :: (buffer: *Buffer, line: s64, col: s64) -> s64 {
    index := min(max(line, 0), buffer.lines.count - 1);
    info := buffer.lines[index];
    return info.offset + min(max(col, 0), info.length);
}

index_lines :: (using buffer: *Buffer) {
    array_reset_keeping_memory(*lines);

    start := 0;
    i := 0;
    max_size := gap_size(*gap);
    while i < max_size {
        c := gap[i];

        if c == #char "\n" {
            array_add(*lines, .{offset = start, length = i - start + 1});
            start = i + 1;
        } else if c == #char "\r" {
            if i + 1 < max_size && gap[i+1] == #char "\n" {
                i += 1;
            }

            array_add(*lines, .{offset = start, length = i - start + 1});
            start = i + 1;
        }

        i += 1;
    }

    // Always emit the final line, even when it has no terminating
    // newline. An empty buffer is one empty line, and a buffer
    // ending in a newline has an empty final line.
    array_add(*lines, .{offset = start, length = max_size - start});
}

is_string_hard_line_break :: (s: string) -> bool {
    if s.count == 0 return false;

    last_byte := s.data[s.count-1];

    if last_byte == #char "\n" ||    // 0x0A - Line Feed (LF)
       last_byte == #char "\r" ||    // 0x0D - Carriage Return (CR)
       last_byte == 0x0B       ||    // Line Tabulation (VT)
       last_byte == 0x0C       {     // Form Feed (FF)
        return true;
    }

    if s.count >= 2 {
        // U+0085 (NEL) encodes to: C2 85
        if last_byte == 0x85 && s.data[s.count - 2] == 0xC2 {
            return true;
        }
    }

    if s.count >= 3 {
        // U+2028 (LS) encodes to: E2 80 A8
        // U+2029 (PS) encodes to: E2 80 A9
        if (last_byte == 0xA8 || last_byte == 0xA9) &&
           s.data[s.count - 2] == 0x80 &&
           s.data[s.count - 3] == 0xE2 {
            return true;
        }
    }

    return false;
}

// returns -1 when find nothing, which should not be the case.
// The position at the very end of the buffer belongs to the last
// line, so position == buffer size is valid.
find_line_index_of_position :: (lines: [] Line_Info, position: s64) -> s64 {
    if lines.count == 0 return -1;

    last := lines[lines.count - 1];
    if position >= last.offset + last.length {
        return lines.count - 1;
    }

    for lines {
        if it.offset <= position && position < it.offset + it.length {
            return it_index;
        }
    }

    return -1;
}

break_into_lines :: (s: string) -> positions: [..] s64 {
    positions: [..] s64;
    for c: s {
        if c == #char "\n" {
            array_add(*positions, it_index+1);
        }
    }

    return positions;
}

update_line_index_after_insertion :: (using buffer: *Buffer, position: s64, s: string) {
    line_index := find_line_index_of_position(lines, position);
    assert(line_index >= 0, "The current position is invalid.");

    auto_release_temp();
    newline_positions := break_into_lines(s,, temp);

    version += 1;

    if newline_positions.count > 0 {
        array_reserve(*lines, lines.count + newline_positions.count);

        lines.count += newline_positions.count;

        old_end := lines[line_index].offset + lines[line_index].length;

        for < line_index + newline_positions.count+1..lines.count-1 {
            lines[it] = .{
                offset = lines[it - newline_positions.count].offset + s.count,
                length = lines[it - newline_positions.count].length
            };
        }

        lines[line_index].length = position + newline_positions[0] - lines[line_index].offset;

        for 1..newline_positions.count-1 {
            prev_offset := position + newline_positions[it - 1];
            curr_offset := position + newline_positions[it];
            lines[line_index + it] = .{
                offset = prev_offset,
                length = curr_offset - prev_offset
            };
        }

        last_offset := position + peek(newline_positions);

        lines[line_index + newline_positions.count] = .{
            offset = last_offset,
            length = old_end + s.count - last_offset
        };

        append_modification(buffer, .{
            version = version,
            kind    = .INSERT,
            line_index = line_index + 1,
            count = newline_positions.count,
        });
        append_modification(buffer, .{
            version = version,
            kind    = .MODIFIED,
            line_index = line_index,
            count = newline_positions.count + 1,
        });

    } else {
        lines[line_index].length += s.count;

        for line_index+1..lines.count-1 {
            lines[it].offset += s.count;
        }

        append_modification(buffer, .{
            version = version,
            kind    = .MODIFIED,
            line_index = line_index,
            count =  1,
        });
    }
}

update_line_index_after_deletion :: (using buffer: *Buffer, position: s64, s: string) {
    auto_release_temp();

    line_index := find_line_index_of_position(lines, position);
    assert(line_index >= 0, "The current position is invalid.");
    version += 1;

    newline_positions := break_into_lines(s,, temp);

    if newline_positions.count > 0 {
        end_line_index := find_line_index_of_position(lines, position + s.count);
        assert(end_line_index >= 0, "The end line index is invalid");

        old_end := lines[end_line_index].offset + lines[end_line_index].length;

        lines[line_index].length = (position - lines[line_index].offset) + (old_end - (position + s.count));

        removed_line_count := end_line_index - line_index;

        for end_line_index+1..lines.count-1 {
            lines[it - removed_line_count] = .{
                offset = lines[it].offset - s.count,
                length = lines[it].length
            };
        }
        lines.count -= removed_line_count;

        append_modification(buffer, .{
            version = version,
            kind    = .DELETE,
            line_index = end_line_index + 1,
            count = newline_positions.count,
        });
        append_modification(buffer, .{
            version = version,
            kind    = .MODIFIED,
            line_index = line_index,
            count = 1,
        });
    } else {
        lines[line_index].length -= s.count;

        for line_index+1..lines.count-1 {
            lines[it].offset -= s.count;
        }

        append_modification(buffer, .{
            version = version,
            kind    = .MODIFIED,
            line_index = line_index,
            count = 1,
        });
    }
}

// At some point, I just think whether it is worth doing a separate
// function for replacement over calling delete and insert in this function.
// My rational is it save a hell lot of unnecessary movements and loops.
update_line_index_after_replacement :: (using buffer: *Buffer, position: s64, original: string, s: string) {
    auto_release_temp();

    start_line_index := find_line_index_of_position(lines, position);
    end_line_index := find_line_index_of_position(lines, position + original.count);
    version += 1;

    original_newlines := break_into_lines(original,, temp);
    replaced_newlines := break_into_lines(s,, temp);

    net_lines := replaced_newlines.count - original_newlines.count;
    net_bytes := s.count - original.count;

    old_end := lines[end_line_index].offset + lines[end_line_index].length;

    // This is so ugly to have a dummy macros here. But because we
    // don't have goto in Jai. If we want to avoid the check of
    // replaced_newlines.count == 0 when net_lines > 0, which is always
    // true, this is the only way. Otherwise we just copy two blocks of identical
    // code.
    my_macros :: () #expand {
        lines[start_line_index].length = position + replaced_newlines[0] - lines[start_line_index].offset;

        for 1..replaced_newlines.count-1 {
            start := position + replaced_newlines[it-1];
            end := position + replaced_newlines[it];
            lines[start_line_index + it] = .{
                offset = start,
                length = end - start,
            };
        }

        last_offset := position + peek(replaced_newlines);
        lines[start_line_index + replaced_newlines.count] = .{
            offset = last_offset,
            length = old_end + net_bytes - last_offset
        };
    }

    if net_lines > 0 {
        array_reserve(*lines, lines.count + net_lines);

        lines.count += net_lines;

        // Lines after the replaced range move by net_lines slots, not
        // by replaced_newlines.count: the original lines in between
        // are being removed at the same time.
        for < start_line_index + replaced_newlines.count + 1 .. lines.count - 1 {
            src := lines[it - net_lines];

            lines[it] = .{
                offset = src.offset + net_bytes,
                length = src.length,
            };
        }

        my_macros();

        append_modification(buffer, .{
            version = version,
            kind    = .INSERT,
            line_index = start_line_index + 1,
            count = net_lines,
        });
        append_modification(buffer, .{
            version = version,
            kind    = .MODIFIED,
            line_index = start_line_index,
            count = replaced_newlines.count + 1,
        });

        return;

    } else if net_lines < 0 {
        for end_line_index+1..lines.count-1 {
            src := lines[it];
            lines[it + net_lines] = .{
                offset = src.offset + net_bytes,
                length = src.length
            };
        }

        lines.count += net_lines;

        append_modification(buffer, .{
            version = version,
            kind    = .DELETE,
            line_index = start_line_index + 1,
            count = -net_lines,
        });
        append_modification(buffer, .{
            version = version,
            kind    = .MODIFIED,
            line_index = start_line_index,
            count = replaced_newlines.count + 1,
        });

    } else {
        for start_line_index+1..lines.count-1 {
            lines[it].offset += net_bytes;
        }

        append_modification(buffer, .{
            version = version,
            kind    = .MODIFIED,
            line_index = start_line_index,
            count = replaced_newlines.count,
        });
    }

    if replaced_newlines.count == 0 {
        lines[start_line_index].length = old_end + net_bytes - lines[start_line_index].offset;
    } else {
        my_macros();
    }
}

append_modification :: (using buffer: *Buffer, modification: Line_Modification) {
    if line_modification_index >= line_modifications.count {
        line_modification_index = 0;
    }
    line_modifications[line_modification_index] = modification;
    line_modification_index += 1;
}

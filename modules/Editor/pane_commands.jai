// Pane commands (Emacs windows are our panes): split the
// selected pane, cycle selection, delete panes. The tree and
// layout live in frame.jai; commands reach the frame through
// ctx.frame, falling back to editor.current_frame for M-x.

// C-x 2: split the selected pane, new pane below showing the
// same buffer with the same cursors and scroll. Selection
// stays in the original pane, as in Emacs.
split_pane_below :: (ctx: *Command_Context) -> Command_Result {
    return split_pane(ctx, .BELOW);
} @interactive

// C-x 3: split the selected pane, new pane on the right.
split_pane_right :: (ctx: *Command_Context) -> Command_Result {
    return split_pane(ctx, .RIGHT);
} @interactive

split_pane :: (ctx: *Command_Context,
                 direction: Split_Direction) -> Command_Result {
    editor := ctx.editor;
    frame := command_frame(ctx);
    if frame == null return .{};

    node := find_pane_node(frame.root, frame.selected_pane);
    if node == null return .{};

    // Too small to split usefully: keep both halves at least
    // two lines / a few columns.
    pane := frame.selected_pane;
    if direction == .BELOW &&
       cast(float) node.rect.height < pane_line_height(pane) * 4 {
        set_message(editor, "Window too small to split");
        return .{handled = true};
    }
    if direction == .RIGHT && node.rect.width < 80 {
        set_message(editor, "Window too small to split");
        return .{handled = true};
    }

    // The new pane views the same buffer; cursors and scroll
    // copy over, then the two panes are independent.
    new_pane := New(Pane);
    init(new_pane, pane.buffer);
    new_pane.font_size = pane.font_size;
    new_pane.line_height = pane.line_height;
    new_pane.top_line_index = pane.top_line_index;
    array_reset_keeping_memory(*new_pane.cursors);
    for pane.cursors array_add(*new_pane.cursors, it);
    array_add(*editor.panes, new_pane);

    first := New(Pane_Node);
    first.pane = pane;
    second := New(Pane_Node);
    second.pane = new_pane;
    node.pane = null;
    node.direction = direction;
    node.ratio = 0.5;
    node.first = first;
    node.second = second;

    layout_panes(frame);
    select_pane(editor, frame, pane);
    return .{handled = true};
}

// C-x o: select the next pane in tree order, wrapping.
other_pane :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    frame := command_frame(ctx);
    if frame == null return .{};
    auto_release_temp();

    panes := frame_panes(frame);
    if panes.count < 2 return .{handled = true};
    for it, index: panes {
        if it == frame.selected_pane {
            select_pane(editor, frame,
                        panes[(index + 1) % panes.count]);
            break;
        }
    }
    return .{handled = true};
} @interactive

// C-x 0: delete the selected pane; its sibling takes the
// space. The last pane in a frame stays.
delete_pane :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    frame := command_frame(ctx);
    if frame == null return .{};
    if frame.root.pane != null {
        set_message(editor, "Attempt to delete sole pane");
        return .{handled = true};
    }

    pane := frame.selected_pane;
    parent, node := find_parent_node(frame.root, pane);
    if parent == null return .{};
    sibling := parent.second;
    if sibling == node sibling = parent.first;

    // The sibling subtree replaces the parent in place.
    parent.pane = sibling.pane;
    parent.direction = sibling.direction;
    parent.ratio = sibling.ratio;
    parent.first = sibling.first;
    parent.second = sibling.second;
    free(node);
    free(sibling);

    remove_pane(editor, pane);
    layout_panes(frame);

    // Select the first pane of what took the space.
    auto_release_temp();
    panes := frame_panes(frame);
    if panes.count > 0 select_pane(editor, frame, panes[0]);
    return .{handled = true};
} @interactive

// C-x 1: delete every pane but the selected one.
delete_other_panes :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    frame := command_frame(ctx);
    if frame == null return .{};
    auto_release_temp();

    pane := frame.selected_pane;
    for frame_panes(frame) {
        if it != pane remove_pane(editor, it);
    }
    free_pane_tree(frame.root);
    frame.root = New(Pane_Node);
    frame.root.pane = pane;
    layout_panes(frame);
    select_pane(editor, frame, pane);
    return .{handled = true};
} @interactive

// The frame a command acts in: the event's frame for keys
// and mouse, the editor's current frame for M-x.
command_frame :: (ctx: *Command_Context) -> *Frame {
    if ctx.frame != null return ctx.frame;
    return ctx.editor.current_frame;
}

// Parent of the leaf showing pane, and the leaf itself.
find_parent_node :: (node: *Pane_Node,
                     pane: *Pane) -> (*Pane_Node, *Pane_Node) {
    if node == null || node.pane != null return null, null;
    if node.first.pane == pane return node, node.first;
    if node.second.pane == pane return node, node.second;
    parent, leaf := find_parent_node(node.first, pane);
    if parent != null return parent, leaf;
    parent, leaf = find_parent_node(node.second, pane);
    return parent, leaf;
}

// Take a pane out of the editor and free it. Its buffer
// stays; other panes may show it.
remove_pane :: (editor: *Editor, pane: *Pane) {
    flush_multiple_sessions(pane.buffer);
    for it, index: editor.panes {
        if it == pane {
            for j: index..editor.panes.count - 2 {
                editor.panes[j] = editor.panes[j + 1];
            }
            editor.panes.count -= 1;
            break;
        }
    }
    deinit(pane);
    free(pane);
}

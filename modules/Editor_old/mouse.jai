// Mouse input, Emacs style: mouse events are key events.
// <down-mouse-1> presses, <mouse-1> releases, <drag-mouse-1>
// is motion while held, <wheel-up>/<wheel-down> scroll. They
// dispatch through the same keymap string table as keys, so
// global_set_key can rebind them and a frame keymap overrides.
//
// Motion generates no event in either backend (it only updates
// the mouse_x/y globals), so the application polls the globals
// while a button is held and calls handle_mouse with a
// synthesized event and action .DRAG. Everything else derives
// the action from the event.
//
// The event carries no position: handle_mouse reads the
// mouse_x/y globals (logical points) and scales them to
// framebuffer pixels with frame.mouse_scale, handing commands
// ctx.mouse_x/mouse_y and ctx.frame.

handle_mouse :: (editor: *Editor, frame: *Frame, event: Event,
                 action: Mouse_Action = .NONE) -> Command_Result {
    auto_release_temp();
    // Mouse does nothing while the minibuffer reads.
    if editor.minibuffer.active return .{};
    if event.modifier_flags & .CMD != 0 return .{};

    mouse_action := action;
    if mouse_action == .NONE {
        if event.kind == .MOUSE {
            if mouse_button_number(event.key_code) == 0 return .{};
            mouse_action = ifx event.key_pressed then .DOWN else .CLICK;
        } else if event.kind == .MOUSE_SCROLL {
            if event.scroll_y == 0 return .{};
            // Convention: scroll_y positive is wheel-down
            // (Wayland axis). macOS scrollingDeltaY has the
            // opposite sign, so flip it there.
            scroll_y := event.scroll_y;
            #if OS == .MACOS {
                scroll_y = -scroll_y;
            }
            mouse_action = ifx scroll_y > 0 then .WHEEL_DOWN
                           else .WHEEL_UP;
        } else {
            return .{};
        }
    }

    clear_message(editor);

    // The click selects the pane under it; drag keeps the
    // pane the drag started in. Coordinates handed to
    // commands are relative to the selected pane's origin.
    mouse_px := mouse_x * frame.mouse_scale;
    mouse_py := mouse_y * frame.mouse_scale;
    if !frame.dragging {
        clicked := pane_at_point(frame, mouse_px, mouse_py);
        if clicked != null {
            select_pane(editor, frame, clicked);
        }
    }
    editor.current_pane = frame.selected_pane;
    editor.current_frame = frame;
    editor.current_frame_keymap = frame.keymap;
    mouse_px -= xx frame.selected_pane.origin.x;
    mouse_py -= xx frame.selected_pane.origin.y;

    step: Key_Binding_Step = .{
        key = event.key_code,
        modifiers = event.modifier_flags,
        mouse_action = mouse_action,
    };
    // Same shift-ignored matching as keys: try as pressed, then
    // with shift dropped, so <down-mouse-1> still fires under
    // shift when S-<down-mouse-1> is unbound in both keymaps.
    candidates: [2] string;
    candidate_count := 1;
    candidates[0] = format_step_chord(step);
    if step.modifiers & .SHIFT != 0 {
        step.modifiers &= ~.SHIFT;
        candidates[1] = format_step_chord(step);
        candidate_count = 2;
    }

    keymaps: [2] *Keymap;
    keymaps[0] = frame.keymap;
    keymaps[1] = *editor.global_keymap;
    for keymap: keymaps {
        if keymap == null continue;
        for i: 0..candidate_count - 1 {
            ok, command := table_find(*keymap.bindings, candidates[i]);
            if ok {
                ctx: Command_Context = .{
                    editor = editor,
                    event = event,
                    frame = frame,
                    mouse_x = mouse_px,
                    mouse_y = mouse_py,
                };
                return command(*ctx);
            }
        }
    }
    return .{};
}

// Buffer position under the mouse, in framebuffer pixels.
mouse_position :: (ctx: *Command_Context) -> s64 {
    return position_at_point(ctx.editor.current_pane,
                             ctx.mouse_x, ctx.mouse_y);
}

// <down-mouse-1>: point at the click, mark cleared, drag
// anchored here. A click drops extra cursors.
mouse_set_point :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    frame := ctx.frame;
    position := mouse_position(ctx);
    frame.dragging = true;
    frame.drag_anchor = position;
    frame.last_mouse_x = mouse_x;
    frame.last_mouse_y = mouse_y;
    reset_to_single_cursor(pane);
    cursor := primary_cursor(pane);
    clear_mark(cursor);
    cursor.position = position;
    cursor.goal_column = -1;
    ensure_cursor_visible(pane);
    return .{handled = true};
} @interactive

// S-<down-mouse-1>: extend the region to the click. The mark
// stays (or starts at the old point); dragging continues from
// the mark.
mouse_extend_region :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    frame := ctx.frame;
    position := mouse_position(ctx);
    cursor := primary_cursor(pane);
    if cursor.mark_position < 0 {
        cursor.mark_position = cursor.position;
    }
    frame.dragging = true;
    frame.drag_anchor = cursor.mark_position;
    frame.last_mouse_x = mouse_x;
    frame.last_mouse_y = mouse_y;
    cursor.position = position;
    cursor.goal_column = -1;
    ensure_cursor_visible(pane);
    return .{handled = true};
} @interactive

// <drag-mouse-1>: mark at the anchor, point follows.
mouse_drag_region :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    frame := ctx.frame;
    if !frame.dragging return .{};
    position := mouse_position(ctx);
    cursor := primary_cursor(pane);
    cursor.position = position;
    cursor.goal_column = -1;
    if position != frame.drag_anchor {
        cursor.mark_position = frame.drag_anchor;
    }
    ensure_cursor_visible(pane);
    return .{handled = true};
} @interactive

// <mouse-1>: release ends the drag; a plain click (point back
// at the mark) leaves no region.
mouse_finish_drag :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    frame := ctx.frame;
    if !frame.dragging return .{};
    frame.dragging = false;
    cursor := primary_cursor(pane);
    if cursor.position == cursor.mark_position {
        clear_mark(cursor);
    }
    return .{handled = true};
} @interactive

mouse_wheel_up :: (ctx: *Command_Context) -> Command_Result {
    scroll_pane_lines(ctx.editor.current_pane, -3);
    return .{handled = true};
} @interactive

mouse_wheel_down :: (ctx: *Command_Context) -> Command_Result {
    scroll_pane_lines(ctx.editor.current_pane, 3);
    return .{handled = true};
} @interactive

// Scroll the view by lines; point stays unless it would leave
// the window, then it moves to the nearest visible line.
scroll_pane_lines :: (pane: *Pane, delta: s64) {
    last := max(line_count(pane.buffer) - 1, 0);
    pane.top_line_index = min(max(pane.top_line_index + delta, 0),
                              last);
    cursor := primary_cursor(pane);
    cursor_line, _ := position_to_line_col(pane.buffer,
                                           cursor.position);
    bottom := pane.top_line_index + visible_line_count(pane) - 1;
    if cursor_line < pane.top_line_index {
        cursor.position =
            pane.buffer.lines[pane.top_line_index].offset;
        cursor.goal_column = -1;
    } else if cursor_line > bottom {
        cursor.position =
            pane.buffer.lines[min(bottom, last)].offset;
        cursor.goal_column = -1;
    }
}

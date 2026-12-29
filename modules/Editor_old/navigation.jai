// Cursor navigation commands: char/word/line/buffer movement,
// scrolling, and the arrow/home/end/page keys. The pane owns
// cursor state and the movement primitives (move_forward_char
// and friends in pane.jai); these are the interactive commands
// over them.

forward_char :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    move_forward_char(pane);
    return .{handled = true};
} @interactive

backward_char :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    move_backward_char(pane);
    return .{handled = true};
} @interactive

next_line :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    move_line_down(pane);
    return .{handled = true};
} @interactive

previous_line :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    move_line_up(pane);
    return .{handled = true};
} @interactive

beginning_of_line :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    move_to_logical_line_start(pane);
    return .{handled = true};
} @interactive

end_of_line :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    move_to_logical_line_end(pane);
    return .{handled = true};
} @interactive

scroll_up :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    move_page_down(pane);
    return .{handled = true};
} @interactive

scroll_down :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    move_page_up(pane);
    return .{handled = true};
} @interactive

forward_word :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    move_forward_word(pane);
    return .{handled = true};
} @interactive

backward_word :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    move_backward_word(pane);
    return .{handled = true};
} @interactive

beginning_of_buffer :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    move_to_buffer_start(pane);
    return .{handled = true};
} @interactive

end_of_buffer :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    move_to_buffer_end(pane);
    return .{handled = true};
} @interactive

// Movement for shift+arrows: set mark if none, then move.
// Applies to every cursor.
extend_selection :: (pane: *Pane) {
    for * pane.cursors {
        if it.mark_position < 0 {
            it.mark_position = it.position;
        }
    }
}

// Plain Left/Right collapse an active region to its start/end
// instead of moving; shift extends. Per cursor.
left :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    if event.modifier_flags & .SHIFT != 0 {
        extend_selection(pane);
        move_backward_char(pane);
    } else {
        for * pane.cursors {
            ok, start, end := selection_range(it);
            if ok && end > start {
                it.position = start;
                it.goal_column = -1;
            } else {
                move_backward_char(pane, it);
            }
        }
        clear_all_marks(pane);
        ensure_cursor_visible(pane);
    }
    return .{handled = true};
} @interactive

right :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    if event.modifier_flags & .SHIFT != 0 {
        extend_selection(pane);
        move_forward_char(pane);
    } else {
        for * pane.cursors {
            ok, start, end := selection_range(it);
            if ok && end > start {
                it.position = end;
                it.goal_column = -1;
            } else {
                move_forward_char(pane, it);
            }
        }
        clear_all_marks(pane);
        ensure_cursor_visible(pane);
    }
    return .{handled = true};
} @interactive

up :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    shift := event.modifier_flags & .SHIFT != 0;
    if shift extend_selection(pane);
    move_line_up(pane);
    if !shift clear_all_marks(pane);
    return .{handled = true};
} @interactive

down :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    shift := event.modifier_flags & .SHIFT != 0;
    if shift extend_selection(pane);
    move_line_down(pane);
    if !shift clear_all_marks(pane);
    return .{handled = true};
} @interactive

home :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    shift := event.modifier_flags & .SHIFT != 0;
    if shift extend_selection(pane);
    move_to_line_start(pane);
    if !shift clear_all_marks(pane);
    return .{handled = true};
} @interactive

end :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    shift := event.modifier_flags & .SHIFT != 0;
    if shift extend_selection(pane);
    move_to_line_end(pane);
    if !shift clear_all_marks(pane);
    return .{handled = true};
} @interactive

page_up :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    shift := event.modifier_flags & .SHIFT != 0;
    if shift extend_selection(pane);
    move_page_up(pane);
    if !shift clear_all_marks(pane);
    return .{handled = true};
} @interactive

page_down :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    shift := event.modifier_flags & .SHIFT != 0;
    if shift extend_selection(pane);
    move_page_down(pane);
    if !shift clear_all_marks(pane);
    return .{handled = true};
} @interactive

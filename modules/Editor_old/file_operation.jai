// File operations: visiting and saving files, and the
// interactive commands over them (C-x C-f, C-x C-s).

// Load filename into a new buffer named after the file. Returns null
// when the file cannot be read.
visit_file :: (editor: *Editor, filename: string) -> *Buffer {
    auto_release_temp();

    s, ok := read_entire_file(filename, log_errors=false,, temp);
    if !ok {
        return null;
    }

    buffer := New(Buffer);
    buffer.name = filename;
    buffer.file_path = filename;
    init(buffer, s);
    array_add(*editor.buffers, buffer);

    return buffer;
}

// Write the buffer to filename, or to its file_path when no filename
// is given. A given filename becomes the buffer's file_path.
write_buffer_to_file :: (buffer: *Buffer, filename: string = "") -> bool {
    path := filename;
    if path.count == 0 {
        path = buffer.file_path;
    }
    if path.count == 0 {
        return false;
    }

    // Saving breaks typing sessions, so undo stops at the
    // saved state instead of coalescing across it.
    push_active_sessions_to_undo(buffer);

    auto_release_temp();
    text := get_text(buffer,, temp);

    if !write_entire_file(path, text) {
        return false;
    }

    buffer.file_path = path;
    return true;
}

// C-x C-f: prompt for a file and show it in the current pane.
// An existing buffer of that name is reused; a file that does
// not exist yet opens as an empty buffer visiting it, as in
// Emacs. No path completion yet.
find_file :: (ctx: *Command_Context) -> Command_Result {
    read_minibuffer(ctx.editor, "Find file: ", .NONE,
                    find_file_finish);
    return .{handled = true};
} @interactive

find_file_finish :: (editor: *Editor, input: string) -> Command_Result {
    filename := trim_spaces(input);
    if filename.count == 0 return .{handled = true};

    buffer := find_buffer(editor, filename);
    if buffer == null {
        // Buffer name and file_path are stored by reference;
        // give the buffer its own copy of the path.
        path := copy_string(filename);
        buffer = visit_file(editor, path);
        if buffer == null {
            buffer = new_buffer(editor, path);
            buffer.file_path = path;
            set_message(editor, "(New file)");
        }
    }
    switch_buffer(editor.current_pane, buffer);
    return .{handled = true};
}

// C-x C-s: saving is an application action for now; the
// application calls write_buffer_to_file on the current buffer.
save_buffer :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    return .{action = .SAVE_BUFFER};
} @interactive

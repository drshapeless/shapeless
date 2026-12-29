// Minibuffer: prompt and read a line at the bottom of the
// frame, Emacs style. M-x, global_set_key, local_set_key and
// find_file read through it. The application draws prompt +
// input (or the echo message when inactive) and routes keys
// through handle_key, which forwards here while active.
//
// A read is a continuation: read_minibuffer stores a callback,
// RET deactivates and calls it with the input. The callback may
// read again (global_set_key prompts for key, then command).
// Input borrows temp memory during the callback; copy to keep.

Completion_Kind :: enum {
    NONE;
    COMMAND; // TAB completes interactive command names
}

Minibuffer_Callback :: #type (editor: *Editor, input: string) -> Command_Result;

Minibuffer :: struct {
    active:     bool;
    prompt:     string; // heap, owned
    input:      [..] u8;
    cursor:     s64; // byte offset into input
    completion: Completion_Kind;
    callback:   Minibuffer_Callback;

    // Completion candidates for display, refreshed on TAB.
    // The strings borrow interactive_commands keys.
    candidates: [..] string;

    // Two-step set-key state between the Key: and Command:
    // prompts.
    pending_key_sequence: string; // heap, owned
    pending_local:        bool;
}

// Echo area: shown when the minibuffer is inactive, cleared by
// the next key.
set_message :: (editor: *Editor, text: string) {
    if editor.message.data free(editor.message.data);
    editor.message = copy_string(text);
}

clear_message :: (editor: *Editor) {
    if editor.message.data {
        free(editor.message.data);
        editor.message = .{};
    }
}

read_minibuffer :: (editor: *Editor, prompt: string,
                    completion: Completion_Kind,
                    callback: Minibuffer_Callback) {
    minibuffer := *editor.minibuffer;
    if minibuffer.prompt.data free(minibuffer.prompt.data);
    minibuffer.prompt = copy_string(prompt);
    array_reset(*minibuffer.input);
    array_reset(*minibuffer.candidates);
    minibuffer.cursor = 0;
    minibuffer.completion = completion;
    minibuffer.callback = callback;
    minibuffer.active = true;
    clear_message(editor);
}

deinit_minibuffer :: (editor: *Editor) {
    minibuffer := *editor.minibuffer;
    if minibuffer.prompt.data free(minibuffer.prompt.data);
    if minibuffer.pending_key_sequence.data {
        free(minibuffer.pending_key_sequence.data);
    }
    array_free(minibuffer.input);
    array_free(minibuffer.candidates);
    clear_message(editor);
}

minibuffer_input :: (editor: *Editor) -> string {
    input: string;
    input.data = editor.minibuffer.input.data;
    input.count = editor.minibuffer.input.count;
    return input;
}

// Keys while the minibuffer is active. Editing is Emacs
// minibuffer-local: typing, DEL, C-a/e/f/b/d/k, M-b/f,
// M-DEL and C-w kill word back, TAB completes, RET submits,
// C-g cancels. ESC is Meta for the next key, as elsewhere.
handle_minibuffer_key :: (editor: *Editor, state: *Input_State,
                          given_event: Event) -> Command_Result {
    minibuffer := *editor.minibuffer;
    event := given_event;

    if event.key_code == .ESCAPE &&
       event.modifier_flags & (.CONTROL | .ALT) == 0 {
        state.esc_pending = true;
        return .{handled = true};
    }
    if state.esc_pending {
        event.modifier_flags |= .ALT;
        state.esc_pending = false;
    }

    modifiers := event.modifier_flags & ~.SHIFT;
    shift := event.modifier_flags & .SHIFT != 0;

    if modifiers == .CONTROL {
        if event.key_code == {
        case .G;
            minibuffer.active = false;
            array_reset(*minibuffer.candidates);
            set_message(editor, "Quit");
            return .{handled = true};
        case .A; minibuffer.cursor = 0;
        case .E; minibuffer.cursor = minibuffer.input.count;
        case .F; minibuffer_move(editor, 1);
        case .B; minibuffer_move(editor, -1);
        case .D; minibuffer_delete(editor, 1);
        case .K;
            minibuffer.input.count = minibuffer.cursor;
            array_reset(*minibuffer.candidates);
        case .W; minibuffer_kill_word_backward(editor);
        case .M; return submit_minibuffer(editor);
        case .J; return submit_minibuffer(editor);
        case;
            return .{handled = true};
        }
        return .{handled = true};
    }

    if modifiers == .ALT {
        if event.key_code == {
        case .F; minibuffer_word_move(editor, 1);
        case .B; minibuffer_word_move(editor, -1);
        case .BACKSPACE; minibuffer_kill_word_backward(editor);
        case;
        }
        return .{handled = true};
    }
    if modifiers != .NONE return .{handled = true};

    if event.key_code == {
    case .ENTER;
        return submit_minibuffer(editor);
    case .TAB;
        if minibuffer.completion == .COMMAND {
            complete_command_name(editor);
        }
        return .{handled = true};
    case .BACKSPACE;
        minibuffer_delete(editor, -1);
        return .{handled = true};
    case .DELETE;
        minibuffer_delete(editor, 1);
        return .{handled = true};
    case .LEFT;
        minibuffer_move(editor, -1);
        return .{handled = true};
    case .RIGHT;
        minibuffer_move(editor, 1);
        return .{handled = true};
    case .HOME;
        minibuffer.cursor = 0;
        return .{handled = true};
    case .END;
        minibuffer.cursor = minibuffer.input.count;
        return .{handled = true};
    case;
    }

    character := key_to_character(event.key_code, shift);
    if character != 0 {
        array_insert_at(*minibuffer.input, character, minibuffer.cursor);
        minibuffer.cursor += 1;
        array_reset(*minibuffer.candidates);
    }
    return .{handled = true};
}

submit_minibuffer :: (editor: *Editor) -> Command_Result {
    minibuffer := *editor.minibuffer;
    auto_release_temp();
    input := copy_string(minibuffer_input(editor),, temp);
    callback := minibuffer.callback;
    // Deactivate before the callback so it can read again.
    minibuffer.active = false;
    minibuffer.callback = null;
    array_reset(*minibuffer.input);
    array_reset(*minibuffer.candidates);
    minibuffer.cursor = 0;
    if callback == null return .{handled = true};
    result := callback(editor, input);
    result.handled = true;
    return result;
}

minibuffer_move :: (editor: *Editor, direction: s64) {
    minibuffer := *editor.minibuffer;
    // Byte-wise: input is typed ASCII in practice. UTF-8
    // codepoint movement can come with text input support.
    minibuffer.cursor = min(max(minibuffer.cursor + direction, 0),
                            minibuffer.input.count);
}

minibuffer_delete :: (editor: *Editor, direction: s64) {
    minibuffer := *editor.minibuffer;
    if direction < 0 && minibuffer.cursor > 0 {
        minibuffer_delete_range(editor, minibuffer.cursor - 1,
                                minibuffer.cursor);
        minibuffer.cursor -= 1;
    }
    if direction > 0 && minibuffer.cursor < minibuffer.input.count {
        minibuffer_delete_range(editor, minibuffer.cursor,
                                minibuffer.cursor + 1);
    }
    array_reset(*minibuffer.candidates);
}

minibuffer_delete_range :: (editor: *Editor, start: s64, end: s64) {
    minibuffer := *editor.minibuffer;
    count := minibuffer.input.count;
    if end < count {
        memmove(minibuffer.input.data + start,
                minibuffer.input.data + end, count - end);
    }
    minibuffer.input.count = count - (end - start);
}

minibuffer_is_word_byte :: (byte: u8) -> bool {
    return byte == #char "_" ||
           (byte >= #char "a" && byte <= #char "z") ||
           (byte >= #char "A" && byte <= #char "Z") ||
           (byte >= #char "0" && byte <= #char "9");
}

minibuffer_word_move :: (editor: *Editor, direction: s64) {
    minibuffer := *editor.minibuffer;
    cursor := minibuffer.cursor;
    if direction > 0 {
        while cursor < minibuffer.input.count &&
              !minibuffer_is_word_byte(minibuffer.input[cursor]) cursor += 1;
        while cursor < minibuffer.input.count &&
              minibuffer_is_word_byte(minibuffer.input[cursor]) cursor += 1;
    } else {
        while cursor > 0 &&
              !minibuffer_is_word_byte(minibuffer.input[cursor - 1]) cursor -= 1;
        while cursor > 0 &&
              minibuffer_is_word_byte(minibuffer.input[cursor - 1]) cursor -= 1;
    }
    minibuffer.cursor = cursor;
}

minibuffer_kill_word_backward :: (editor: *Editor) {
    minibuffer := *editor.minibuffer;
    end := minibuffer.cursor;
    minibuffer_word_move(editor, -1);
    minibuffer_delete_range(editor, minibuffer.cursor, end);
    array_reset(*minibuffer.candidates);
}

// TAB completion over interactive command names. Hyphens in the
// input match underscores, so "forward-ch" completes to
// forward_char. One match completes fully; several extend to
// the common prefix and fill candidates for display; none
// leaves the input and echoes no match.
complete_command_name :: (editor: *Editor) {
    minibuffer := *editor.minibuffer;
    auto_release_temp();
    prefix := copy_string(minibuffer_input(editor),, temp);
    for 0..prefix.count - 1 {
        if prefix.data[it] == #char "-" prefix.data[it] = #char "_";
    }

    matches: [..] string;
    matches.allocator = temp;
    for _, name: interactive_commands {
        if string_has_prefix(name, prefix) {
            array_add(*matches, name);
        }
    }
    // Table order is hash order; sort for a stable display.
    sort_strings(matches);

    array_reset(*minibuffer.candidates);
    if matches.count == 0 {
        set_message(editor, sprint("No match for %", prefix,, temp));
        return;
    }
    clear_message(editor);

    completed := matches[0];
    if matches.count > 1 {
        // Common prefix of all matches.
        length := completed.count;
        for matches {
            length = min(length, common_prefix_length(completed, it));
        }
        completed.count = length;
        for matches array_add(*minibuffer.candidates, it);
    }

    array_reset(*minibuffer.input);
    for 0..completed.count - 1 {
        array_add(*minibuffer.input, completed.data[it]);
    }
    minibuffer.cursor = minibuffer.input.count;
}

string_has_prefix :: (text: string, prefix: string) -> bool {
    if prefix.count > text.count return false;
    for 0..prefix.count - 1 {
        if text.data[it] != prefix.data[it] return false;
    }
    return true;
}

common_prefix_length :: (a: string, b: string) -> s64 {
    length: s64 = 0;
    while length < a.count && length < b.count &&
          a.data[length] == b.data[length] {
        length += 1;
    }
    return length;
}

string_compare :: (a: string, b: string) -> s64 {
    length := common_prefix_length(a, b);
    if length < a.count && length < b.count {
        return cast(s64) a.data[length] - cast(s64) b.data[length];
    }
    return a.count - b.count;
}

sort_strings :: (strings: [] string) {
    // Insertion sort; candidate counts are small.
    for i: 1..strings.count - 1 {
        value := strings[i];
        j := i - 1;
        while j >= 0 && string_compare(strings[j], value) > 0 {
            strings[j + 1] = strings[j];
            j -= 1;
        }
        strings[j + 1] = value;
    }
}

// Command names accept Emacs hyphens: forward-char runs
// forward_char.
normalize_command_name :: (name: string) -> string {
    normalized := copy_string(name,, temp);
    for 0..normalized.count - 1 {
        if normalized.data[it] == #char "-" {
            normalized.data[it] = #char "_";
        }
    }
    return normalized;
}

trim_spaces :: (given: string) -> string {
    text := given;
    while text.count > 0 && text.data[0] == #char " " {
        text.data += 1;
        text.count -= 1;
    }
    while text.count > 0 && text.data[text.count - 1] == #char " " {
        text.count -= 1;
    }
    return text;
}

// M-x: read a command name and run it.
execute_extended_command :: (ctx: *Command_Context) -> Command_Result {
    read_minibuffer(ctx.editor, "M-x ", .COMMAND,
                    run_named_command);
    return .{handled = true};
} @interactive

run_named_command :: (editor: *Editor, input: string) -> Command_Result {
    auto_release_temp();
    name := normalize_command_name(trim_spaces(input));
    if name.count == 0 return .{handled = true};
    ok, command := find_interactive_command(name);
    if !ok {
        set_message(editor, sprint("No such command: %", name,, temp));
        return .{handled = true};
    }
    ctx: Command_Context = .{editor = editor, frame = editor.current_frame};
    return command(*ctx);
}

// Prompt for a kbd string, then a command name, and bind it.
// global_set_key binds in the global keymap, local_set_key in
// the current frame's keymap (editor.current_frame_keymap, set
// by the application). Unbound by default, as in Emacs; run
// them through M-x.
global_set_key :: (ctx: *Command_Context) -> Command_Result {
    ctx.editor.minibuffer.pending_local = false;
    read_minibuffer(ctx.editor, "Key: ", .NONE, set_key_read_command);
    return .{handled = true};
} @interactive

local_set_key :: (ctx: *Command_Context) -> Command_Result {
    if ctx.editor.current_frame_keymap == null {
        set_message(ctx.editor, "No local keymap for this frame");
        return .{handled = true};
    }
    ctx.editor.minibuffer.pending_local = true;
    read_minibuffer(ctx.editor, "Key: ", .NONE, set_key_read_command);
    return .{handled = true};
} @interactive

set_key_read_command :: (editor: *Editor, input: string) -> Command_Result {
    auto_release_temp();
    sequence := trim_spaces(input);
    ok, _ := parse_key_sequence(sequence);
    if !ok {
        set_message(editor,
            sprint("Cannot parse key sequence: %", sequence,, temp));
        return .{handled = true};
    }
    minibuffer := *editor.minibuffer;
    if minibuffer.pending_key_sequence.data {
        free(minibuffer.pending_key_sequence.data);
    }
    minibuffer.pending_key_sequence = copy_string(sequence);
    read_minibuffer(editor, "Command: ", .COMMAND, set_key_finish);
    return .{handled = true};
}

set_key_finish :: (editor: *Editor, input: string) -> Command_Result {
    auto_release_temp();
    minibuffer := *editor.minibuffer;
    sequence := minibuffer.pending_key_sequence;
    name := normalize_command_name(trim_spaces(input));

    keymap := *editor.global_keymap;
    if minibuffer.pending_local {
        keymap = editor.current_frame_keymap;
    }
    if keymap == null {
        set_message(editor, "No local keymap for this frame");
        return .{handled = true};
    }
    if !define_key_sequence(keymap, sequence, name) {
        set_message(editor,
            sprint("Cannot bind % to %", sequence, name,, temp));
        return .{handled = true};
    }
    set_message(editor, sprint("% bound to %", sequence, name,, temp));
    return .{handled = true};
}

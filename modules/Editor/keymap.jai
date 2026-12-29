// Key handling: Emacs bindings, kill ring, per-frame keymap
// overrides. Key types are Window_Framework's (Key_Code,
// Modifier_Flags, Event); the application passes its keyboard
// events straight in and acts on Command_Action results (save,
// quit). Everything else happens here.

// Actions only the application can perform. The command returns
// one and the application acts on it.
Command_Action :: enum {
    NONE;
    SAVE_BUFFER;
    QUIT;
}

Command_Result :: struct {
    // The key did something; redraw.
    handled: bool;
    action:  Command_Action;
}

// Uniform interactive command signature. Commands reach the pane
// through editor.current_pane; prefix_arg is for C-u later.
Command_Context :: struct {
    editor:     *Editor;
    event:      Event;
    prefix_arg: s64;

    // Mouse commands only: the frame the event landed in and
    // the position in framebuffer pixels (the event itself
    // carries no position; handle_mouse scales the mouse_x/y
    // globals by frame.mouse_scale). Null/zero for keys.
    frame:   *Frame;
    mouse_x: float;
    mouse_y: float;
}

Command_Proc :: #type (ctx: *Command_Context) -> Command_Result;

// Interactive command registry. Mark a command with a trailing
// @interactive note; build.jai's metaprogram scans for the note
// and generates init_interactive_commands into this module scope
// (filling the placeholder), one table_set per command. Keys
// bind by name and M-x can look commands up by name later.
#scope_module
#placeholder init_interactive_commands;
#scope_export

interactive_commands: Table(string, Command_Proc);

// ok is false when no interactive command has that name.
find_interactive_command :: (name: string) -> (ok: bool, proc: Command_Proc) {
    ok, proc := table_find(*interactive_commands, name);
    return ok, proc;
}

// A keymap is two hash tables keyed by canonical key sequence
// string ("C-x C-f"): bindings maps a full sequence to its
// command, prefixes holds every proper prefix of a bound
// sequence ("C-x") so dispatch knows to wait for more keys
// instead of reporting the chord unbound. Keys are heap copies
// owned by the keymap; see canonical_key_sequence for the
// canonical spelling both the parser and event formatting
// produce.
Keymap :: struct {
    bindings: Table(string, Command_Proc);
    prefixes: Table(string, bool);
}

// Chord state, one per frame: the canonical sequence pressed so
// far (heap, owned; empty when no chord is pending), and ESC as
// Meta prefix for the next key.
Input_State :: struct {
    pending:     string;
    esc_pending: bool;
}

deinit_keymap :: (keymap: *Keymap) {
    for _, key: keymap.bindings  free(key.data);
    for _, key: keymap.prefixes  free(key.data);
    table_reset(*keymap.bindings);
    table_reset(*keymap.prefixes);
}

// table_set with a heap-owned key copy. Rebinding reuses the
// existing key string instead of leaking a fresh copy; the
// table itself never frees keys.
set_binding :: (keymap: *Keymap, sequence: string, command: Command_Proc) {
    for _, key: keymap.bindings {
        if key == sequence {
            table_set(*keymap.bindings, key, command);
            return;
        }
    }
    table_set(*keymap.bindings, copy_string(sequence), command);
}

set_prefix :: (keymap: *Keymap, sequence: string) {
    for _, key: keymap.prefixes {
        if key == sequence return;
    }
    table_set(*keymap.prefixes, copy_string(sequence), true);
}

remove_binding :: (keymap: *Keymap, sequence: string) {
    for _, key: keymap.bindings {
        if key == sequence {
            table_remove(*keymap.bindings, key);
            free(key.data);
            return;
        }
    }
}

remove_prefix :: (keymap: *Keymap, sequence: string) {
    for _, key: keymap.prefixes {
        if key == sequence {
            table_remove(*keymap.prefixes, key);
            free(key.data);
            return;
        }
    }
}

// All bound sequences, for describe-key style listing. The
// strings borrow the keymap's keys; the array lives in temp.
list_bindings :: (keymap: *Keymap) -> [] string {
    result: [..] string;
    result.allocator = temp;
    for _, key: keymap.bindings  array_add(*result, key);
    return result;
}

// Mouse events are key events, Emacs style: <down-mouse-1>,
// <mouse-1> (release), <drag-mouse-1> (motion while held),
// <wheel-up>/<wheel-down>. The action rides along in the step;
// key holds the button (UNKNOWN for wheel).
Mouse_Action :: enum {
    NONE;
    DOWN;
    CLICK;
    DRAG;
    WHEEL_UP;
    WHEEL_DOWN;
}

// One chord of a key sequence: a key plus its modifiers.
Key_Binding_Step :: struct {
    key:          Key_Code;
    modifiers:    Modifier_Flags;
    mouse_action: Mouse_Action;
}

// Parse an Emacs kbd string: space-separated chords, each with
// optional C- M- S- A- modifier prefixes (A- is an alias for
// M-, our ALT is Meta) and a final key. The final key is a
// single character (uppercase and shifted punctuation imply
// SHIFT, so "A" is S-a and "C-_" is C-S--), a named key (RET,
// TAB, SPC, DEL, ESC, LEFT, HOME, PAGE_UP, F1..F12), or an
// angle form (<left>, <prior>, <next>, <f5>, <delete>). DEL is
// the backspace key, as in Emacs; <delete> is the Delete key.
// steps lives in temp; copy it to keep it.
parse_key_sequence :: (text: string) -> (ok: bool, steps: [] Key_Binding_Step) {
    result: [..] Key_Binding_Step;
    result.allocator = temp;

    i: s64 = 0;
    while i < text.count {
        while i < text.count && text.data[i] == #char " " i += 1;
        if i >= text.count break;
        start := i;
        while i < text.count && text.data[i] != #char " " i += 1;
        chord: string;
        chord.data = text.data + start;
        chord.count = i - start;
        chord_ok, step := parse_chord(chord);
        if !chord_ok return false, .[];
        array_add(*result, step);
    }
    if result.count == 0 return false, .[];
    return true, result;
}

parse_chord :: (chord: string) -> (ok: bool, step: Key_Binding_Step) {
    modifiers: Modifier_Flags = .NONE;
    rest := chord;
    while rest.count >= 3 && rest.data[1] == #char "-" {
        if rest.data[0] == {
        case #char "C"; modifiers |= .CONTROL;
        case #char "M"; modifiers |= .ALT;
        case #char "A"; modifiers |= .ALT;
        case #char "S"; modifiers |= .SHIFT;
        case;
            break;
        }
        rest.data += 2;
        rest.count -= 2;
    }
    if rest.count == 0 return false, .{};

    // Angle form: <left>, <f5>, <prior>. A lone < or > is the
    // shifted comma/period key, handled as a character below.
    if rest.count > 2 && rest.data[0] == #char "<" &&
       rest.data[rest.count - 1] == #char ">" {
        name: string;
        name.data = rest.data + 1;
        name.count = rest.count - 2;
        named_ok, named_step := parse_named_key(name, modifiers);
        return named_ok, named_step;
    }
    if rest.count == 1 {
        char_ok, char_step := parse_character_key(rest.data[0], modifiers);
        return char_ok, char_step;
    }
    named_ok, named_step := parse_named_key(rest, modifiers);
    return named_ok, named_step;
}

name_prefix :: (name: string, count: s64) -> string {
    result: string;
    result.data = name.data;
    result.count = count;
    return result;
}

// Named keys, case-insensitive: RET, <left>, prior, f5.
parse_named_key :: (name: string, modifiers: Modifier_Flags)
        -> (ok: bool, step: Key_Binding_Step) {
    // Mouse: down-mouse-1, mouse-1, drag-mouse-1, wheel-up.
    // Emacs numbering: 1 left, 2 middle, 3 right, 4/5 extra.
    if string_equal_fold(name, "wheel-up") {
        return true, .{modifiers = modifiers,
                       mouse_action = .WHEEL_UP};
    }
    if string_equal_fold(name, "wheel-down") {
        return true, .{modifiers = modifiers,
                       mouse_action = .WHEEL_DOWN};
    }
    mouse_prefixes: [3] string = .["down-mouse-", "drag-mouse-",
                                   "mouse-"];
    mouse_actions: [3] Mouse_Action = .[.DOWN, .DRAG, .CLICK];
    for i: 0..2 {
        prefix := mouse_prefixes[i];
        if name.count == prefix.count + 1 &&
           string_equal_fold(name_prefix(name, prefix.count), prefix) {
            digit := name.data[prefix.count];
            if digit < #char "1" || digit > #char "5" {
                return false, .{};
            }
            buttons: [5] Key_Code = .[.MOUSE_LEFT, .MOUSE_MIDDLE,
                .MOUSE_RIGHT, .MOUSE_BUTTON_4, .MOUSE_BUTTON_5];
            return true, .{key = buttons[digit - #char "1"],
                           modifiers = modifiers,
                           mouse_action = mouse_actions[i]};
        }
    }

    // F1..F12, with or without angle brackets (stripped above).
    if name.count >= 2 && name.count <= 3 &&
       (name.data[0] == #char "f" || name.data[0] == #char "F") {
        number: s64 = 0;
        for 1..name.count - 1 {
            digit := name.data[it];
            if digit < #char "0" || digit > #char "9" {
                return false, .{};
            }
            number = number * 10 + xx (digit - #char "0");
        }
        if number < 1 || number > 12 return false, .{};
        key := cast(Key_Code) (cast(u32) Key_Code.F1 + xx (number - 1));
        return true, .{key = key, modifiers = modifiers};
    }

    key: Key_Code;
    if      string_equal_fold(name, "ret")       key = .ENTER;
    else if string_equal_fold(name, "return")    key = .ENTER;
    else if string_equal_fold(name, "enter")     key = .ENTER;
    else if string_equal_fold(name, "tab")       key = .TAB;
    else if string_equal_fold(name, "spc")       key = .SPACE;
    else if string_equal_fold(name, "space")     key = .SPACE;
    else if string_equal_fold(name, "del")       key = .BACKSPACE;
    else if string_equal_fold(name, "backspace") key = .BACKSPACE;
    else if string_equal_fold(name, "delete")    key = .DELETE;
    else if string_equal_fold(name, "esc")       key = .ESCAPE;
    else if string_equal_fold(name, "escape")    key = .ESCAPE;
    else if string_equal_fold(name, "left")      key = .LEFT;
    else if string_equal_fold(name, "right")     key = .RIGHT;
    else if string_equal_fold(name, "up")        key = .UP;
    else if string_equal_fold(name, "down")      key = .DOWN;
    else if string_equal_fold(name, "home")      key = .HOME;
    else if string_equal_fold(name, "end")       key = .END;
    else if string_equal_fold(name, "prior")     key = .PAGE_UP;
    else if string_equal_fold(name, "page_up")   key = .PAGE_UP;
    else if string_equal_fold(name, "pageup")    key = .PAGE_UP;
    else if string_equal_fold(name, "next")      key = .PAGE_DOWN;
    else if string_equal_fold(name, "page_down") key = .PAGE_DOWN;
    else if string_equal_fold(name, "pagedown")  key = .PAGE_DOWN;
    else if string_equal_fold(name, "insert")    key = .INSERT;
    else return false, .{};
    return true, .{key = key, modifiers = modifiers};
}

// A single character key. Key_Code is the unshifted physical
// key, so uppercase and shifted punctuation add SHIFT.
parse_character_key :: (character: u8, modifiers: Modifier_Flags)
        -> (ok: bool, step: Key_Binding_Step) {
    if character >= #char "a" && character <= #char "z" {
        return true, .{key = cast(Key_Code) (character - 32),
                       modifiers = modifiers};
    }
    if character >= #char "A" && character <= #char "Z" {
        return true, .{key = cast(Key_Code) character,
                       modifiers = modifiers | .SHIFT};
    }
    if character >= #char "0" && character <= #char "9" {
        return true, .{key = cast(Key_Code) character,
                       modifiers = modifiers};
    }
    key: Key_Code;
    shifted := false;
    if character == {
    case #char "-";  key = .MINUS;
    case #char "=";  key = .EQUALS;
    case #char "[";  key = .LEFT_BRACKET;
    case #char "]";  key = .RIGHT_BRACKET;
    case #char "\\"; key = .BACKSLASH;
    case #char ";";  key = .SEMICOLON;
    case #char "'";  key = .SINGLE_QUOTE;
    case #char ",";  key = .COMMA;
    case #char ".";  key = .PERIOD;
    case #char "/";  key = .SLASH;
    case #char "`";  key = .BACKTICK;
    case #char "!";  key = ._1;           shifted = true;
    case #char "@";  key = ._2;           shifted = true;
    case #char "#";  key = ._3;           shifted = true;
    case #char "$";  key = ._4;           shifted = true;
    case #char "%";  key = ._5;           shifted = true;
    case #char "^";  key = ._6;           shifted = true;
    case #char "&";  key = ._7;           shifted = true;
    case #char "*";  key = ._8;           shifted = true;
    case #char "(";  key = ._9;           shifted = true;
    case #char ")";  key = ._0;           shifted = true;
    case #char "_";  key = .MINUS;        shifted = true;
    case #char "+";  key = .EQUALS;       shifted = true;
    case #char "{";  key = .LEFT_BRACKET; shifted = true;
    case #char "}";  key = .RIGHT_BRACKET; shifted = true;
    case #char "|";  key = .BACKSLASH;    shifted = true;
    case #char ":";  key = .SEMICOLON;    shifted = true;
    case #char "\""; key = .SINGLE_QUOTE; shifted = true;
    case #char "<";  key = .COMMA;        shifted = true;
    case #char ">";  key = .PERIOD;       shifted = true;
    case #char "?";  key = .SLASH;        shifted = true;
    case #char "~";  key = .BACKTICK;     shifted = true;
    case;
        return false, .{};
    }
    if shifted modifiers |= .SHIFT;
    return true, .{key = key, modifiers = modifiers};
}

string_equal_fold :: (a: string, b: string) -> bool {
    if a.count != b.count return false;
    for 0..a.count - 1 {
        x := a.data[it];
        y := b.data[it];
        if x >= #char "A" && x <= #char "Z" x += 32;
        if y >= #char "A" && y <= #char "Z" y += 32;
        if x != y return false;
    }
    return true;
}

// Canonical spelling of one chord. Modifiers come first in
// C-M order. SHIFT is spelled by the key itself when it has a
// shifted form: "A", "M-<", "C-_", "!". With C or M, a shifted
// letter needs an explicit S-: "C-S-a". Named keys keep their
// kbd names: RET, TAB, SPC, DEL, ESC, <left>, <prior>, <f5>;
// shift on those is explicit too: "S-<left>". The result lives
// in temp. CMD is not representable (Cmd chords are inert and
// never reach dispatch); unknown and modifier-only keys format
// as the empty string, which matches no binding.
format_chord :: (key: Key_Code, modifiers: Modifier_Flags) -> string {
    // Shift is spelled by the key name itself ("A", "M-<")
    // unless the key has no shifted form (named keys, space)
    // or a C/M modifier is present on a letter ("C-S-a"); then
    // it is an explicit S- and the name is unshifted.
    shift := modifiers & .SHIFT != 0;
    shift_explicit := false;
    if shift {
        code := cast(u32) key;
        letter := code >= #char "A" && code <= #char "Z";
        if letter {
            shift_explicit = modifiers & (.CONTROL | .ALT) != 0;
        } else {
            shift_explicit = key_to_character(key, true) == 0 ||
                              key == .SPACE;
        }
    }
    name := format_key_name(key, shift && !shift_explicit);
    if name.count == 0 return "";
    prefix := "";
    if modifiers & .CONTROL != 0 prefix = sprint("%C-", prefix,, temp);
    if modifiers & .ALT     != 0 prefix = sprint("%M-", prefix,, temp);
    if shift_explicit            prefix = sprint("%S-", prefix,, temp);
    return sprint("%%", prefix, name,, temp);
}

// Canonical spelling of a parsed step, mouse included:
// "S-<down-mouse-1>", "<wheel-down>". Shift is always explicit
// on mouse chords; they have no shifted form.
format_step_chord :: (step: Key_Binding_Step) -> string {
    if step.mouse_action == .NONE {
        return format_chord(step.key, step.modifiers);
    }
    name := "";
    if step.mouse_action == {
    case .WHEEL_UP;   name = "<wheel-up>";
    case .WHEEL_DOWN; name = "<wheel-down>";
    case .DOWN;  name = sprint("<down-mouse-%>",
                               mouse_button_number(step.key),, temp);
    case .CLICK; name = sprint("<mouse-%>",
                               mouse_button_number(step.key),, temp);
    case .DRAG;  name = sprint("<drag-mouse-%>",
                               mouse_button_number(step.key),, temp);
    }
    prefix := "";
    if step.modifiers & .CONTROL != 0 {
        prefix = sprint("%C-", prefix,, temp);
    }
    if step.modifiers & .ALT != 0 {
        prefix = sprint("%M-", prefix,, temp);
    }
    if step.modifiers & .SHIFT != 0 {
        prefix = sprint("%S-", prefix,, temp);
    }
    return sprint("%%", prefix, name,, temp);
}

// Emacs button number for a mouse Key_Code; 0 when not a button.
mouse_button_number :: (key: Key_Code) -> s64 {
    if key == {
    case .MOUSE_LEFT;     return 1;
    case .MOUSE_MIDDLE;   return 2;
    case .MOUSE_RIGHT;    return 3;
    case .MOUSE_BUTTON_4; return 4;
    case .MOUSE_BUTTON_5; return 5;
    }
    return 0;
}

// The key part of a canonical chord: shifted character when
// shift is held and the key has one, lowercase letter, or the
// named-key spelling. Empty for keys with no kbd name.
format_key_name :: (key: Key_Code, shift: bool) -> string {
    if key == {
    case .ENTER;     return "RET";
    case .TAB;       return "TAB";
    case .SPACE;     return "SPC";
    case .BACKSPACE; return "DEL";
    case .ESCAPE;    return "ESC";
    case .DELETE;    return "<delete>";
    case .LEFT;      return "<left>";
    case .RIGHT;     return "<right>";
    case .UP;        return "<up>";
    case .DOWN;      return "<down>";
    case .HOME;      return "<home>";
    case .END;       return "<end>";
    case .PAGE_UP;   return "<prior>";
    case .PAGE_DOWN; return "<next>";
    case .INSERT;    return "<insert>";
    }
    code := cast(u32) key;
    if code >= cast(u32) Key_Code.F1 && code <= cast(u32) Key_Code.F12 {
        return sprint("<f%>", code - cast(u32) Key_Code.F1 + 1,, temp);
    }
    character := key_to_character(key, shift);
    if character == 0 return "";
    result: string;
    result.data = *character;
    result.count = 1;
    return copy_string(result,, temp);
}

// Canonical form of a kbd string: parse, then format each
// chord. "C-S-f" and "C-F" both canonicalize to "C-S-f";
// "M-S-," to "M-<". The result lives in temp.
canonical_key_sequence :: (text: string) -> (ok: bool, sequence: string) {
    parse_ok, steps := parse_key_sequence(text);
    if !parse_ok return false, "";
    result := "";
    for steps {
        chord := format_step_chord(it);
        if result.count == 0 {
            result = chord;
        } else {
            result = sprint("% %", result, chord,, temp);
        }
    }
    return true, result;
}

// Bind a kbd string like "C-x C-f" to a command by name. The
// sequence is canonicalized, stored in the bindings table, and
// every proper prefix registered so dispatch waits on it.
// Binding a sequence that was a prefix removes the longer
// bindings under it, and binding under a sequence that was a
// command replaces that command, matching Emacs keymap
// semantics. False when the sequence does not parse or the
// command does not exist.
define_key_sequence :: (keymap: *Keymap, sequence: string,
                        command_name: string) -> bool {
    ok, command := find_interactive_command(command_name);
    if !ok {
        log("define_key_sequence: no interactive command named %\n",
            command_name);
        return false;
    }
    return define_key_sequence(keymap, sequence, command);
}

define_key_sequence :: (keymap: *Keymap, sequence: string,
                        command: Command_Proc) -> bool {
    auto_release_temp();
    ok, canonical := canonical_key_sequence(sequence);
    if !ok {
        log("define_key_sequence: cannot parse %\n", sequence);
        return false;
    }

    // A command on a proper prefix would shadow this binding;
    // the prefix wins, as in Emacs.
    for i: 0..canonical.count - 1 {
        if canonical.data[i] == #char " " {
            prefix: string;
            prefix.data = canonical.data;
            prefix.count = i;
            remove_binding(keymap, prefix);
            set_prefix(keymap, prefix);
        }
    }

    // Binding a sequence that was a prefix drops everything
    // under it.
    if table_contains(*keymap.prefixes, canonical) {
        longer: [..] string;
        longer.allocator = temp;
        for _, key: keymap.bindings {
            if key.count > canonical.count &&
               string_has_prefix(key, canonical) &&
               key.data[canonical.count] == #char " " {
                array_add(*longer, key);
            }
        }
        for longer  remove_binding(keymap, it);
        stale: [..] string;
        stale.allocator = temp;
        for _, key: keymap.prefixes {
            if key.count >= canonical.count &&
               string_has_prefix(key, canonical) &&
               (key.count == canonical.count ||
                key.data[canonical.count] == #char " ") {
                array_add(*stale, key);
            }
        }
        for stale  remove_prefix(keymap, it);
    }

    set_binding(keymap, canonical, command);
    return true;
}

// Handle one key press. frame_keymap may be null (global only);
// its bindings win over editor.global_keymap, including inside
// a chord, so overriding one chord key keeps the rest of the
// global chord.
//
// The pressed chord is appended to the pending sequence and
// looked up in the frame keymap, then the global one: a binding
// runs, a prefix waits for the next key. Modifier matching
// ignores SHIFT unless the binding requires it, exactly as
// before: each lookup tries the sequence as pressed, then with
// shift dropped from the last chord, so "C-f" fires on C-S-f
// and "<left>" on S-<left>, while "M-<" still requires shift
// (M-, canonicalizes to "M-," and matches neither form).
handle_key :: (editor: *Editor, frame_keymap: *Keymap,
               state: *Input_State, given_event: Event) -> Command_Result {
    auto_release_temp();
    pane := editor.current_pane;
    event := given_event;
    // No conventional shortcuts: Cmd chords do nothing, and do
    // not disturb a pending chord.
    if event.modifier_flags & .CMD != 0 return .{};

    // The minibuffer reads keys until RET or C-g.
    if editor.minibuffer.active {
        return handle_minibuffer_key(editor, state, event);
    }
    // A fresh key clears the echo area; commands below may set
    // a new message.
    clear_message(editor);

    // ESC is the Meta prefix; it also cancels a pending chord.
    if event.key_code == .ESCAPE &&
       event.modifier_flags & (.CONTROL | .ALT) == 0 {
        state.esc_pending = true;
        clear_pending(state);
        return .{handled = true};
    }
    if state.esc_pending {
        event.modifier_flags |= .ALT;
        state.esc_pending = false;
    }

    had_pending := state.pending.count > 0;
    chord := format_chord(event.key_code, event.modifier_flags);
    dropped := chord;
    if event.modifier_flags & .SHIFT != 0 {
        dropped = format_chord(event.key_code,
                               event.modifier_flags & ~.SHIFT);
    }
    candidates: [2] string;
    candidate_count := 1;
    candidates[0] = join_sequence(state.pending, chord);
    if dropped != chord {
        candidates[1] = join_sequence(state.pending, dropped);
        candidate_count = 2;
    }

    keymaps: [2] *Keymap;
    keymaps[0] = frame_keymap;
    keymaps[1] = *editor.global_keymap;
    for keymap: keymaps {
        if keymap == null continue;
        for i: 0..candidate_count - 1 {
            sequence := candidates[i];
            ok, command := table_find(*keymap.bindings, sequence);
            if ok {
                clear_pending(state);
                ctx: Command_Context = .{editor = editor, event = event, frame = editor.current_frame};
                return command(*ctx);
            }
            if table_contains(*keymap.prefixes, sequence) {
                set_pending(state, sequence);
                set_message(editor, sequence);
                return .{handled = true};
            }
        }
    }

    // Unbound. Inside a chord that cancels it (C-g included);
    // otherwise printable characters insert. Control/Alt chords
    // that are not bound do nothing.
    clear_pending(state);
    if had_pending return .{};
    if event.modifier_flags & (.CONTROL | .ALT) != 0 return .{};
    character := key_to_character(event.key_code,
                                  event.modifier_flags & .SHIFT != 0);
    if character == 0 return .{};
    text: string;
    text.data = *character;
    text.count = 1;
    // Insert at every cursor; regions are not deleted (Emacs
    // default, delete-selection-mode off). Marks deactivate.
    insert_text_at_cursors(pane, text, true);
    return .{handled = true};
}

join_sequence :: (pending: string, chord: string) -> string {
    if pending.count == 0 return chord;
    return sprint("% %", pending, chord,, temp);
}

set_pending :: (state: *Input_State, sequence: string) {
    if state.pending.data free(state.pending.data);
    state.pending = copy_string(sequence);
}

clear_pending :: (state: *Input_State) {
    if state.pending.data free(state.pending.data);
    state.pending = .{};
}

// The default Emacs bindings, built once in Editor init. A frame
// overrides by defining the same key in its own keymap.
init_global_keymap :: (editor: *Editor) {
    global := *editor.global_keymap;

    // Dogfood the kbd parser: every default binding is a
    // sequence string, the same form global_set_key accepts.
    define_key_sequence(global, "C-x C-s", "save_buffer");
    define_key_sequence(global, "C-x C-c", "quit");
    define_key_sequence(global, "C-x C-f", "find_file");
    define_key_sequence(global, "C-x h", "mark_whole_buffer");
    define_key_sequence(global, "C-x 2", "split_pane_below");
    define_key_sequence(global, "C-x 3", "split_pane_right");
    define_key_sequence(global, "C-x o", "other_pane");
    define_key_sequence(global, "C-x 0", "delete_pane");
    define_key_sequence(global, "C-x 1", "delete_other_panes");

    define_key_sequence(global, "M-x", "execute_extended_command");
    define_key_sequence(global, "C-g", "keyboard_quit");
    define_key_sequence(global, "C-SPC", "set_mark");

    define_key_sequence(global, "C-f", "forward_char");
    define_key_sequence(global, "C-b", "backward_char");
    define_key_sequence(global, "C-n", "next_line");
    define_key_sequence(global, "C-p", "previous_line");
    define_key_sequence(global, "C-a", "beginning_of_line");
    define_key_sequence(global, "C-e", "end_of_line");
    define_key_sequence(global, "C-v", "scroll_up");
    define_key_sequence(global, "C-d", "delete_char");
    define_key_sequence(global, "C-k", "kill_line");
    define_key_sequence(global, "C-w", "kill_region");
    define_key_sequence(global, "C-y", "yank");
    define_key_sequence(global, "C-/", "undo");
    // C-_ requires shift now; unshifted C-- is unbound.
    define_key_sequence(global, "C-_", "undo");
    define_key_sequence(global, "C-m", "newline");
    define_key_sequence(global, "C-j", "newline");

    define_key_sequence(global, "M-f", "forward_word");
    define_key_sequence(global, "M-b", "backward_word");
    define_key_sequence(global, "M-v", "scroll_down");
    define_key_sequence(global, "M-w", "copy_region");
    define_key_sequence(global, "M-<", "beginning_of_buffer");
    define_key_sequence(global, "M->", "end_of_buffer");

    // Arrows/Home/End/Page: shift extends the selection, plain
    // movement clears the mark (command reads shift from event).
    define_key_sequence(global, "<left>", "left");
    define_key_sequence(global, "<right>", "right");
    define_key_sequence(global, "<up>", "up");
    define_key_sequence(global, "<down>", "down");
    define_key_sequence(global, "<home>", "home");
    define_key_sequence(global, "<end>", "end");
    define_key_sequence(global, "<prior>", "page_up");
    define_key_sequence(global, "<next>", "page_down");

    // Mouse, Emacs style. Shift-click extends the region;
    // drag is synthesized by the application polling motion
    // while the button is held (no motion events).
    define_key_sequence(global, "<down-mouse-1>", "mouse_set_point");
    define_key_sequence(global, "S-<down-mouse-1>",
                        "mouse_extend_region");
    define_key_sequence(global, "<drag-mouse-1>",
                        "mouse_drag_region");
    define_key_sequence(global, "<mouse-1>", "mouse_finish_drag");
    define_key_sequence(global, "<wheel-up>", "mouse_wheel_up");
    define_key_sequence(global, "<wheel-down>", "mouse_wheel_down");

    define_key_sequence(global, "DEL", "delete_backward_char");
    define_key_sequence(global, "<delete>", "delete_char");
    define_key_sequence(global, "RET", "newline");
    define_key_sequence(global, "TAB", "tab");
}

// Kill ring: one heap string owned by the editor, replaced on
// each kill/copy.
set_kill_ring :: (editor: *Editor, text: string) {
    if editor.kill_ring.data free(editor.kill_ring.data);
    editor.kill_ring = text;
}

quit :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    return .{action = .QUIT};
} @interactive

mark_whole_buffer :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    reset_to_single_cursor(pane);
    cursor := primary_cursor(pane);
    cursor.mark_position = 0;
    cursor.position = buffer_size(pane.buffer);
    cursor.goal_column = -1;
    ensure_cursor_visible(pane);
    return .{handled = true};
} @interactive

// C-g: clear the mark and drop extra cursors.
keyboard_quit :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    reset_to_single_cursor(pane);
    clear_mark(primary_cursor(pane));
    return .{handled = true};
} @interactive

set_mark :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    set_mark(pane);
    return .{handled = true};
} @interactive

delete_char :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    // Emacs: deleting does not delete the region
    // (delete-selection-mode off); marks deactivate.
    delete_at_cursors(pane, true);
    return .{handled = true};
} @interactive

delete_backward_char :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    delete_at_cursors(pane, false);
    return .{handled = true};
} @interactive

// Kill to end of logical line at every cursor; at end, kill
// the newline. Ranges are recomputed per cursor in descending
// order, so two cursors on one line still kill correctly; the
// kill ring gets the killed texts joined with newlines in
// buffer order.
kill_line :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    auto_release_temp();
    buffer := pane.buffer;
    killed: [..] string;
    killed.allocator = temp;
    merge_cursors(pane);
    begin_cursor_record(buffer, cursor_states(pane), false);
    begin_undo_group(buffer);
    for i: cursor_indices_descending(pane) {
        position := pane.cursors[i].position;
        line, _ := position_to_line_col(buffer, position);
        info := buffer.lines[line];
        line_end := info.offset + info.length;
        kill_end := line_end;
        while kill_end > position &&
              (buffer_byte(buffer, kill_end - 1) == #char "\n" ||
               buffer_byte(buffer, kill_end - 1) == #char "\r") {
            kill_end -= 1;
        }
        if kill_end == position {
            kill_end = line_end;
        }
        if kill_end > position {
            array_add(*killed,
                      get_range(buffer, position, kill_end,, temp));
            delete(buffer, position, kill_end - position);
            adjust_cursors_after_delete(pane, position, kill_end, i);
        }
        pane.cursors[i].goal_column = -1;
        pane.cursors[i].mark_position = -1;
    }
    end_undo_group(buffer);
    if killed.count > 0 {
        builder: String_Builder;
        i := killed.count - 1;
        while i >= 0 {
            if i < killed.count - 1 {
                print_to_builder(*builder, "\n");
            }
            print_to_builder(*builder, "%", killed[i]);
            i -= 1;
        }
        set_kill_ring(editor, builder_to_string(*builder));
    }
    merge_cursors(pane);
    ensure_cursor_visible(pane);
    end_cursor_record(buffer, cursor_states(pane));
    return .{handled = true};
} @interactive

// Kill every cursor's region. Overlapping regions merge; the
// kill ring gets the texts joined with newlines in buffer
// order (one region is its exact text).
kill_region :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    auto_release_temp();
    ranges := cursor_regions(pane);
    if ranges.count > 0 {
        set_kill_ring(editor, ranges_text(pane, ranges));
        delete_ranges(pane, ranges);
    }
    return .{handled = true};
} @interactive

copy_region :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    auto_release_temp();
    ranges := cursor_regions(pane);
    if ranges.count > 0 {
        set_kill_ring(editor, ranges_text(pane, ranges));
        clear_all_marks(pane);
    }
    return .{handled = true};
} @interactive

// Yank the kill ring at every cursor; mark at the start of
// the yanked text, point at the end, per cursor.
yank :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    if editor.kill_ring.count > 0 {
        insert_text_at_cursors(pane, editor.kill_ring,
                               false, true);
    }
    return .{handled = true};
} @interactive

// Undo restores the cursors recorded before the edit, point
// and marks, at every cursor.
undo :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    undo_with_cursors(pane);
    return .{handled = true};
} @interactive

// Redo restores the cursors recorded after the edit. Unbound
// by default, like Emacs redo through undo; M-x reaches it.
redo :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    redo_with_cursors(pane);
    return .{handled = true};
} @interactive

newline :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    insert_text_at_cursors(pane, "\n", true);
    return .{handled = true};
} @interactive

tab :: (ctx: *Command_Context) -> Command_Result {
    editor := ctx.editor;
    pane := editor.current_pane;
    event := ctx.event;
    insert_text_at_cursors(pane, "\t", true);
    return .{handled = true};
} @interactive

codepoint_size_forward :: (buffer: *Buffer, position: s64) -> s64 {
    size: s64 = 1;
    while position + size < buffer_size(buffer) &&
          is_utf8_continuation(buffer_byte(buffer, position + size)) {
        size += 1;
    }
    return size;
}

codepoint_size_backward :: (buffer: *Buffer, position: s64) -> s64 {
    size: s64 = 1;
    while position - size > 0 &&
          is_utf8_continuation(buffer_byte(buffer, position - size)) {
        size += 1;
    }
    return size;
}

// Key_Code is the unshifted ASCII of the physical key; shift maps
// letters to uppercase and digits/punctuation to their symbols.
// Zero means not a printable character.
key_to_character :: (key: Key_Code, shift: bool) -> u8 {
    code := cast(u32) key;
    if code >= #char "A" && code <= #char "Z" {
        if shift return xx code;
        return xx (code + 32);
    }
    if !shift {
        if code >= 32 && code < 127 return xx code;
        return 0;
    }
    if key == {
    case ._1;           return #char "!";
    case ._2;           return #char "@";
    case ._3;           return #char "#";
    case ._4;           return #char "$";
    case ._5;           return #char "%";
    case ._6;           return #char "^";
    case ._7;           return #char "&";
    case ._8;           return #char "*";
    case ._9;           return #char "(";
    case ._0;           return #char ")";
    case .MINUS;        return #char "_";
    case .EQUALS;       return #char "+";
    case .LEFT_BRACKET; return #char "{";
    case .RIGHT_BRACKET; return #char "}";
    case .BACKSLASH;    return #char "|";
    case .SEMICOLON;    return #char ":";
    case .SINGLE_QUOTE; return #char "\"";
    case .COMMA;        return #char "<";
    case .PERIOD;       return #char ">";
    case .SLASH;        return #char "?";
    case .BACKTICK;     return #char "~";
    }
    if code == 32 return 32;
    return 0;
}

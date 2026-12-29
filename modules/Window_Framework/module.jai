// This is a module for Window creation and input handling.

// I don't really understand why Jai built-in modules separate
// Window_Creation and Input. Also the macos window uses a OpenGL
// context, which is not what I want for Metal.

// SDL is too heavy for me. I don't need that much code for basic
// Window creation.

// create_window :: (width: s32, height: s32, title: string) -> Window;
// destroy_window :: (window: Window);

// Window count is small and bounded by human use, so
// per-window state lives in fixed arrays sized by this,
// no heap. Creating more windows than this asserts.
// Override at import: #import "Window_Framework" (MAX_WINDOW_COUNT = 64);
#module_parameters (MAX_WINDOW_COUNT := 32);

Event_Kind :: enum u32 {
    NONE;
    QUIT;
    WINDOW;
    KEYBOARD;
    MOUSE;
    MOUSE_SCROLL;
    TEXT;         // IME committed text, event_text()
    TEXT_PREEDIT; // IME composition in progress, event_text()
}

Key_Code :: enum u32 {
    UNKNOWN :: 0;

    // Control
    BACKSPACE :: 8;
    TAB       :: 9;
    ENTER     :: 13;
    ESCAPE    :: 27;
    SPACE     :: 32;

    // Digits
    _0 :: #char "0";
    _1 :: #char "1";
    _2 :: #char "2";
    _3 :: #char "3";
    _4 :: #char "4";
    _5 :: #char "5";
    _6 :: #char "6";
    _7 :: #char "7";
    _8 :: #char "8";
    _9 :: #char "9";

    // Letters
    A :: #char "A";
    B :: #char "B";
    C :: #char "C";
    D :: #char "D";
    E :: #char "E";
    F :: #char "F";
    G :: #char "G";
    H :: #char "H";
    I :: #char "I";
    J :: #char "J";
    K :: #char "K";
    L :: #char "L";
    M :: #char "M";
    N :: #char "N";
    O :: #char "O";
    P :: #char "P";
    Q :: #char "Q";
    R :: #char "R";
    S :: #char "S";
    T :: #char "T";
    U :: #char "U";
    V :: #char "V";
    W :: #char "W";
    X :: #char "X";
    Y :: #char "Y";
    Z :: #char "Z";

    // Physical punctuation keys (unshifted)
    MINUS          :: #char "-";   // 45
    EQUALS         :: #char "=";   // 61
    LEFT_BRACKET   :: #char "[";   // 91
    RIGHT_BRACKET  :: #char "]";   // 93
    BACKSLASH      :: #char "\\";  // 92
    SEMICOLON      :: #char ";";   // 59
    SINGLE_QUOTE   :: #char "'";   // 39
    COMMA          :: #char ",";   // 44
    PERIOD         :: #char ".";   // 46
    SLASH          :: #char "/";   // 47
    BACKTICK       :: #char "`";   // 96

    // Non-ASCII keys
    LEFT :: 128;
    RIGHT;
    UP;
    DOWN;

    INSERT;
    DELETE;
    HOME;
    END;
    PAGE_UP;
    PAGE_DOWN;

    F1; F2; F3; F4; F5; F6;
    F7; F8; F9; F10; F11; F12;

    LEFT_SHIFT;
    RIGHT_SHIFT;
    LEFT_CONTROL;
    RIGHT_CONTROL;
    LEFT_ALT;
    RIGHT_ALT;
    LEFT_SUPER;     // Cmd
    RIGHT_SUPER;

    // Mouse buttons
    MOUSE_LEFT;      // button 0
    MOUSE_RIGHT;     // button 1
    MOUSE_MIDDLE;    // button 2
    MOUSE_BUTTON_4;  // button 3
    MOUSE_BUTTON_5;  // button 4
}

// Pointer shape over a window, set_cursor_shape(window, shape).
// Stored per window; backends apply it while the pointer is
// over that window (macOS cursor rects, Wayland on pointer
// enter and on set while entered). HIDDEN hides the pointer.
// RESIZE_DIAGONAL_1 is nwse, _2 is nesw. WAIT has no macOS
// cursor (the spinning wait cursor is system-only) and falls
// back to DEFAULT there; diagonal resize uses a private
// NSCursor selector guarded by respondsToSelector, DEFAULT
// if absent. Wayland needs wp_cursor_shape_manager_v1
// (sway/wlroots supports it); without it set is a no-op.
Cursor_Shape :: enum u32 {
    DEFAULT;
    TEXT;
    POINTER;
    RESIZE_HORIZONTAL;
    RESIZE_VERTICAL;
    RESIZE_DIAGONAL_1; // nwse
    RESIZE_DIAGONAL_2; // nesw
    MOVE;
    NOT_ALLOWED;
    WAIT;
    CROSSHAIR;
    HIDDEN;
}

Modifier_Flags :: enum_flags u8 {
    NONE    :: 0;
    SHIFT   :: 1 << 0;
    CONTROL :: 1 << 1;
    ALT     :: 1 << 2;
    CMD     :: 1 << 3;

    META :: CMD;
}

// A window is an index into the fixed array of fat backend
// window structs below, not a pointer:
// identity is integer equality, state lookup is array
// indexing, no counts or registries to keep in sync.
// INVALID_WINDOW is -1: app-level QUIT (Cmd-Q / terminate)
// carries it. A window close is not QUIT: it is a WINDOW
// event with window_event_type CLOSE and a real index, so
// closing one of several windows leaves the app running.
Window :: s64;
INVALID_WINDOW :: -1;

Event :: struct {
    kind:              Event_Kind;

    key_code:          Key_Code;
    key_pressed:       bool;
    // KEYBOARD press only: true when this press is a key
    // repeat of a held key (macOS isARepeat; Wayland
    // repeats are synthesized by the backend), false for
    // the first press, releases, and every other kind.
    is_repeat:         bool;
    modifier_flags:    Modifier_Flags;
    // TEXT_PREEDIT split into several events (text longer
    // than the buffer): true on every chunk after the
    // first, meaning append to the composition instead of
    // replacing it. Always false for other kinds.
    text_continuation: bool;

    window_event_type: Window_Event_Type;
    window:            Window = INVALID_WINDOW;

    // Scroll amount, MOUSE_SCROLL only. Follows the system
    // natural scrolling setting on both backends -- neither
    // backend negates: AppKit folds the preference into
    // scrollingDelta, sway/libinput inverts the axis when
    // natural_scroll is on. Under natural scrolling,
    // positive y is scroll down (wheel up, trackpad fingers
    // up, content follows), positive x is scroll right.
    scroll:            Vector2;

    // Pointer position in logical points, top-left origin,
    // relative to window. Valid for MOUSE and MOUSE_SCROLL.
    mouse_position:    Vector2;

    // Committed (TEXT) or composing (TEXT_PREEDIT) UTF-8,
    // inline: no allocation per keystroke or composition
    // update. Read it with event_text(). Text longer than
    // the buffer arrives as several events split at UTF-8
    // boundaries: TEXT chunks insert in order, TEXT_PREEDIT
    // chunks after the first carry text_continuation.
    // Empty TEXT_PREEDIT means composition ended/cancelled.
    // Insert from TEXT, use KEYBOARD for chords/commands.
    // macOS suppresses the KEYBOARD press (and its release)
    // for a key the input method consumed -- plain typing,
    // committing or shrinking a composition, dead keys --
    // so those keys arrive as TEXT/TEXT_PREEDIT only; keys
    // the input method turns into a command (arrows, plain
    // Backspace/Enter/Escape) still arrive as KEYBOARD.
    // Wayland still queues KEYBOARD beside TEXT; ignore
    // KEYBOARD while a preedit is active there.
    text_buffer:       [EVENT_TEXT_BUFFER_SIZE] u8;
    text_count:        s32;

    // TEXT_PREEDIT only: cursor/selection byte range,
    // chunk-local byte offsets, reported only on the chunk
    // that contains the whole range; -1/-1 on every other
    // chunk and when the IME gives no range (or an inverted
    // one, end before begin).
    preedit_cursor_begin: s32 = -1;
    preedit_cursor_end:   s32 = -1;

    // TEXT only: bytes to delete around the caret before
    // inserting text (Wayland delete_surrounding_text;
    // always 0 on macOS).
    text_delete_before: s32;
    text_delete_after:  s32;
}

EVENT_TEXT_BUFFER_SIZE :: 64;

// The event's UTF-8 text as a view into its inline buffer.
// Valid while the event lives (until the next update/wait
// call clears events_this_frame); copy it to keep it longer.
event_text :: (event: *Event) -> string {
    return .{count = xx event.text_count, data = event.text_buffer.data};
}

// Copied from Jai "Input" module
Window_Event_Type :: enum u8 {
    UNINITIALIZED;

    GAINED_FOCUS; // We trigger these events in addition to setting input_application_has_focus
    LOST_FOCUS;

    MOVED_TO_BACKGROUND; // minimized on Windows, background on consoles
    MOVED_TO_FOREGROUND;

    CLOSE; // close button / Cmd-W / toplevel close; app decides
}

events_this_frame: [..] Event;

// Text input (IME), defined per backend like create_window:
//   set_text_input_enabled(window, enabled: bool)
//       On by default. Off: no TEXT/TEXT_PREEDIT events,
//       keys arrive as KEYBOARD only (macOS stops routing
//       keyDown through the input method; Wayland disables
//       the text-input object). Disabling while a
//       composition is active discards it and delivers one
//       empty TEXT_PREEDIT at the start of the next
//       update/wait call (it is not queued into the current
//       events_this_frame, which the next pump clears
//       unseen). Disabling with no composition delivers
//       nothing.
//   set_text_input_rect(window, x, y, width, height: float)
//       Caret rect in logical points, top-left origin, so
//       the IME candidate window opens at the caret. Call
//       when the caret moves.

// Clipboard, defined per backend like create_window:
//   set_clipboard_text(text: string)
//       Replace the clipboard with UTF-8 text. macOS:
//       text that is not valid UTF-8 leaves the pasteboard
//       untouched. Wayland: we
//       become the selection owner and serve the text to
//       whoever pastes until another app takes ownership;
//       needs a recent input serial, so call it from a key
//       or mouse handler, not at startup.
//   get_clipboard_text() -> (ok: bool, text: string)
//       Current clipboard as UTF-8. ok is false when the
//       clipboard holds no text (or, Wayland, no selection
//       offer has been seen yet); an empty clipboard text
//       is ok with text "". text is allocated under
//       push_context (the default allocator), whatever the
//       caller's context allocator is, and the caller frees
//       it the same way: push_context { free(text); }
//       A plain free(text) under a different context
//       allocator would free through the wrong allocator.
//       Wayland reads through a pipe and blocks while the
//       owner writes, giving up after about a second with
//       no data; our own selection is returned from the
//       stored copy without the pipe round trip.
// Primary selection (middle-click paste) is not exposed;
// add it beside these when the Editor wants it.

// Per-window pointer position state, logical points, top-left
// origin, relative to the window. Motion updates this state
// and queues no event; a drag polls get_mouse_position while
// the main loop switches from wait to poll. Button and scroll
// events also carry the position in Event.mouse_position.
get_mouse_position :: (window: Window) -> Vector2 {
    if window < 0 || window >= MAX_WINDOW_COUNT return .{};
    return windows[window].mouse_position;
}

get_mouse_delta :: (window: Window) -> Vector2 {
    if window < 0 || window >= MAX_WINDOW_COUNT return .{};
    return windows[window].mouse_delta;
}

window_is_open :: (window: Window) -> bool {
    if window < 0 || window >= MAX_WINDOW_COUNT return false;
    #if OS == .MACOS {
        return windows[window].nswindow != null;
    } else {
        return windows[window].surface != null;
    }
}

// Keyboard focus, tracked from the GAINED_FOCUS /
// LOST_FOCUS window events (macOS key window, Wayland
// keyboard enter/leave), so it is current between pumps
// without the app tracking the events itself. False for
// an invalid or closed window.
window_has_focus :: (window: Window) -> bool {
    if !window_is_open(window) return false;
    return windows[window].has_focus;
}

// set_window_title(window, title: string) is defined per
// backend like create_window: replace the title create_window
// set, e.g. with the current buffer's file name. The title
// is copied by the backend; the caller's string need not
// outlive the call and need not be NUL-terminated.

// Logical extent in points, always current: backends update
// windows[window].size on create and on every resize. All app-facing
// coordinates are logical points (mouse, extent, layout, font
// size); pixel extent is extent * get_window_scale(window),
// computed only where a framebuffer is sized.
get_window_extent :: (window: Window) -> u32x2 {
    if window < 0 || window >= MAX_WINDOW_COUNT return .{};
    return windows[window].size.extent;
}

// Backing scale: framebuffer pixels per logical point.
// macOS backingScaleFactor (2 on Retina), Wayland wl_output
// scale. 1 for an invalid window, so extent * scale is safe.
get_window_scale :: (window: Window) -> float {
    if !window_is_open(window) return 1;
    return windows[window].size.scale;
}

// Framebuffer pixel extent: logical extent * scale, rounded.
// For swapchain/draw-texture sizing only; layout stays logical.
get_window_pixel_extent :: (window: Window) -> u32x2 {
    extent := get_window_extent(window);
    scale  := get_window_scale(window);
    return .{
        xx floor(cast(float) extent.x * scale + 0.5),
        xx floor(cast(float) extent.y * scale + 0.5),
    };
}

// True once per resize since the last call (coalesced: a
// burst of resizes is one true, extent is the latest).
// Calling clears the flag.
window_was_resized :: (window: Window) -> bool {
    if window < 0 || window >= MAX_WINDOW_COUNT return false;
    resized := windows[window].size.resized;
    windows[window].size.resized = false;
    return resized;
}

get_window_position :: (window: Window) -> s32x2 {
    if window < 0 || window >= MAX_WINDOW_COUNT return .{};
    return windows[window].placement.position;
}

window_was_moved :: (window: Window) -> bool {
    if window < 0 || window >= MAX_WINDOW_COUNT return false;
    moved := windows[window].placement.moved;
    windows[window].placement.moved = false;
    return moved;
}

#if OS == .LINUX {
    #load "wayland.jai";
} else #if OS == .MACOS {
    #load "macos.jai";
}

#import "Math";

#scope_module
#if OS == .LINUX {
    #import "Wayland";
}
#import "Common";
#import "Basic";

// Fat backend window struct, one fixed array indexed by
// Window. #scope_module: visible to module.jai and the
// #load-ed backend file, not exported to importers -- they
// go through the getters. No in_use flag: a null handle
// (nswindow / surface) is a free slot. The handle is set
// by create_window right after allocate_window claims the
// slot; callbacks during creation write through the index
// regardless.
Window_Size :: struct {
    extent:  u32x2; // logical points
    scale:   float;
    resized: bool;
}

Window_Placement :: struct {
    position: s32x2;
    moved:    bool;
}

Text_Input_Rect :: struct {
    x, y, width, height: float;
}

#if OS == .MACOS {
    Macos_Window :: struct {
        nswindow: *void; // *NSWindow, null = free slot
        size:           Window_Size;
        placement:      Window_Placement;
        mouse_position: Vector2;
        mouse_delta:    Vector2;
        cursor_shape:   Cursor_Shape;
        has_focus:      bool;
        empty_preedit_owed: bool;
    }
    windows: [MAX_WINDOW_COUNT] Macos_Window;
} else {
    Wayland_Window :: struct {
        surface:        *wl_surface; // null = free slot
        xdg_surf:       *xdg_surface;
        toplevel:       *xdg_toplevel;
        logical_extent: s32x2;
        configured:     bool;
        size:           Window_Size;
        placement:      Window_Placement;
        mouse_position: Vector2;
        mouse_delta:    Vector2;
        text_input_enabled: bool;
        text_input_rect:    Text_Input_Rect;
        cursor_shape:       Cursor_Shape;
        has_focus:          bool;
        empty_preedit_owed: bool;
    }
    windows: [MAX_WINDOW_COUNT] Wayland_Window;
}

// Backend-internal: claim a free index (null handle),
// state zeroed. The caller sets the handle immediately.
allocate_window :: () -> Window {
    for i: 0..MAX_WINDOW_COUNT-1 {
        if !window_is_open(i) {
            windows[i] = .{};
            windows[i].size.scale = 1;
            #if OS == .LINUX {
                windows[i].text_input_enabled = true; // on by default
            }
            return i;
        }
    }
    assert(false, "create_window: MAX_WINDOW_COUNT windows already open");
    return INVALID_WINDOW;
}

// Zeroing the slot nulls the handle, which is what makes
// it free; also cancels any owed empty preedit.
free_window :: (window: Window) {
    windows[window] = .{};
}

// Backend-internal: motion/button/scroll handlers record the
// latest position for their window. Motion also passes its
// delta, accumulated; button, scroll, and pointer-enter pass
// zero so a position jump is no delta.
// Scalar arguments and #c_call: macOS ObjC holds this
// directly in its context struct, no Jai wrapper.
set_mouse_position :: (window: Window, x: float, y: float,
                       delta_x: float, delta_y: float) #c_call #no_context {
    windows[window].mouse_position = .{x, y};
    windows[window].mouse_delta.x += delta_x;
    windows[window].mouse_delta.y += delta_y;
}

// Backend-internal: called at the start of every pump.
reset_mouse_deltas :: () {
    for * windows it.mouse_delta = .{};
}

set_window_extent :: (window: Window, width: s32, height: s32) #c_call #no_context {
    windows[window].size.extent  = .{xx width, xx height};
    windows[window].size.resized = true;
}

// A scale change is a resize for framebuffer purposes even
// when the logical extent is unchanged (window moved to a
// display with a different backing scale), so it sets the
// same flag window_was_resized reads.
set_window_scale :: (window: Window, scale: float) #c_call #no_context {
    if windows[window].size.scale != scale {
        windows[window].size.scale   = scale;
        windows[window].size.resized = true;
    }
}

set_window_position :: (window: Window, x: s32, y: s32) #c_call #no_context {
    windows[window].placement.position = .{x, y};
    windows[window].placement.moved    = true;
}

// Backend-internal: start of every pump. Empties the
// queue, keeping its capacity. Event text is inline, so
// nothing to free.
clear_events :: () {
    array_reset_keeping_memory(*events_this_frame);
}

// Empty TEXT_PREEDIT owed by set_text_input_enabled
// disabling a window mid-composition, per window. That
// call happens between pumps, so queueing immediately
// would put the event in the events_this_frame the next
// pump clears unseen; backends deliver it at the start of
// the next pump, right after clear_events. Destroying the
// window first cancels the delivery (destroy is the app's
// own doing, it knows the composition is gone).
deliver_owed_empty_preedit :: () -> bool {
    delivered := false;
    for window: 0..MAX_WINDOW_COUNT-1 {
        if windows[window].empty_preedit_owed {
            windows[window].empty_preedit_owed = false;
            queue_text_events(.TEXT_PREEDIT, window, .NONE, "", -1, -1, 0, 0);
            delivered = true;
        }
    }
    return delivered;
}

// Backend-internal: queue TEXT/TEXT_PREEDIT, splitting
// text longer than the inline buffer into several events
// at UTF-8 boundaries. Empty text queues one empty event
// (composition ended, or delete with no commit). Delete
// counts ride on the first TEXT chunk only; preedit chunks
// after the first are marked text_continuation. The cursor
// range is reported, chunk-local, only on the chunk that
// contains it whole; other chunks get -1/-1, as does an
// inverted range (end before begin).
queue_text_events :: (kind: Event_Kind, window: Window,
                      modifier_flags: Modifier_Flags, text: string,
                      cursor_begin: s32, cursor_end: s32,
                      delete_before: s32, delete_after: s32) {
    offset: s64 = 0;
    first := true;
    while true {
        chunk := min(text.count - offset, cast(s64) EVENT_TEXT_BUFFER_SIZE);
        // Do not split a UTF-8 sequence: back up while the
        // byte after the chunk is a continuation byte.
        while chunk > 0 && offset + chunk < text.count &&
              (text.data[offset + chunk] & 0xC0) == 0x80 {
            chunk -= 1;
        }
        if chunk == 0 && offset < text.count {
            // Invalid UTF-8 (all continuation bytes): take a
            // full buffer rather than stall.
            chunk = min(text.count - offset, cast(s64) EVENT_TEXT_BUFFER_SIZE);
        }

        event: Event;
        event.kind = kind;
        event.modifier_flags = modifier_flags;
        event.window = window;
        event.text_continuation = !first && kind == .TEXT_PREEDIT;
        for i: 0..chunk-1 {
            event.text_buffer[i] = text.data[offset + i];
        }
        event.text_count = xx chunk;
        // A cursor exactly on a chunk boundary belongs to
        // the next chunk, except at the end of the text.
        if cursor_begin >= 0 && cursor_end >= cursor_begin &&
           cast(s64) cursor_begin >= offset &&
           cast(s64) cursor_end <= offset + chunk &&
           !(cast(s64) cursor_begin == offset + chunk && offset + chunk < text.count) {
            event.preedit_cursor_begin = xx (cast(s64) cursor_begin - offset);
            event.preedit_cursor_end   = xx (cast(s64) cursor_end - offset);
        }
        if first {
            event.text_delete_before = delete_before;
            event.text_delete_after  = delete_after;
        }
        array_add(*events_this_frame, event);

        offset += chunk;
        first = false;
        if offset >= text.count break;
    }
}

any_window_resized_or_moved :: () -> bool {
    for i: 0..MAX_WINDOW_COUNT-1 {
        if window_is_open(i) && (windows[i].size.resized || windows[i].placement.moved) return true;
    }
    return false;
}

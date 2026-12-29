// Window is an index (module.jai) into the windows array
// of Macos_Window fat structs.
create_window :: (extent: s32x2, title: string) -> Window {
    if !is_initialized {
        macos_window_framework_context.func_add_event = add_event;
        macos_window_framework_context.func_set_window_extent = set_window_extent;
        macos_window_framework_context.func_set_window_scale = set_window_scale;
        macos_window_framework_context.func_set_window_position = set_window_position;
        macos_window_framework_context.func_set_mouse_position = set_mouse_position;
        init_macos_window_framework();
        is_initialized = true;
    }

    window := allocate_window();
    windows[window].nswindow = create_nswindow(extent.x, extent.y, title, window);
    // ObjC create_window records logical extent and scale
    // through the context setters before returning.
    return window;
}

// Window title, see module.jai.
set_window_title :: (window: Window, title: string) {
    if window < 0 || window >= MAX_WINDOW_COUNT return;
    if windows[window].nswindow == null return;
    set_window_title_foreign(windows[window].nswindow, title);
}

destroy_window :: (window: Window) {
    destroy_nswindow(windows[window].nswindow);
    free_window(window); // zeroes slot, handle null = free
}

// For the Metal swapchain, which needs the CAMetalLayer
// behind the NSWindow.
get_nswindow :: (window: Window) -> *void {
    if window < 0 || window >= MAX_WINDOW_COUNT return null;
    return windows[window].nswindow;
}

get_metal_device :: () -> *void {
    return macos_window_framework_context.mtl_device;
}

update_window_events :: () {
    clear_events();
    deliver_owed_empty_preedit();
    reset_mouse_deltas();

    pump_events();
}

// Block until at least one event arrives or timeout_ms passes
// (-1 waits forever), then fill events_this_frame and the
// resize/move flags exactly like update_window_events.
wait_window_events :: (timeout_ms: s64) {
    clear_events();
    // An owed empty TEXT_PREEDIT is already an event: drain
    // what is queued without blocking for more.
    owed_delivered := deliver_owed_empty_preedit();
    reset_mouse_deltas();

    if owed_delivered {
        pump_events();
    } else {
        wait_events(timeout_ms);
    }
}

// Text input (IME) is on by default; see module.jai.
// Disabling discards any composition in progress; if one
// was active, an empty TEXT_PREEDIT is owed and delivered
// at the start of the next pump (module.jai).
set_text_input_enabled :: (window: Window, enabled: bool) {
    if window < 0 || window >= MAX_WINDOW_COUNT return;
    if windows[window].nswindow == null return;
    composition_discarded := set_text_input_enabled_foreign(windows[window].nswindow, enabled);
    if composition_discarded windows[window].empty_preedit_owed = true;
}

// Caret rect in logical points, top-left origin, so the
// IME candidate window opens at the caret.
set_text_input_rect :: (window: Window, x: float, y: float, width: float, height: float) {
    if window < 0 || window >= MAX_WINDOW_COUNT return;
    if windows[window].nswindow == null return;
    set_text_input_rect_foreign(windows[window].nswindow, x, y, width, height);
}

// Cursor shape, see module.jai. Stored per window and in
// the Content_View; AppKit cursor rects apply it while the
// pointer is over the view.
set_cursor_shape :: (window: Window, shape: Cursor_Shape) {
    if window < 0 || window >= MAX_WINDOW_COUNT return;
    windows[window].cursor_shape = shape;
    if windows[window].nswindow == null return;
    set_cursor_shape_foreign(windows[window].nswindow, xx shape);
}

// Clipboard, see module.jai. NSPasteboard general
// pasteboard; no window or serial needed.
set_clipboard_text :: (text: string) {
    set_clipboard_text_foreign(text);
}

get_clipboard_text :: () -> (ok: bool, text: string) {
    ok: bool;
    text: string;
    // ObjC returns a view into its own buffer, valid until
    // the next get; copy it so the caller owns the result.
    // push_context: allocated under the default allocator
    // whatever the caller's context allocator is; the
    // caller frees it under push_context too (module.jai).
    raw := get_clipboard_text_foreign();
    if raw.data {
        ok = true;
        push_context { text = copy_string(raw); }
    }
    return ok, text;
}

#scope_file
is_initialized: bool = false;

add_event :: (event: Event) #c_call {
    // Focus state for window_has_focus, updated here so it
    // is already current when the app reads the event.
    if event.kind == .WINDOW && event.window >= 0 &&
       event.window < MAX_WINDOW_COUNT {
        if event.window_event_type == .GAINED_FOCUS {
            windows[event.window].has_focus = true;
        } else if event.window_event_type == .LOST_FOCUS {
            windows[event.window].has_focus = false;
        }
    }
    push_context {
        // Event text is inline in the fixed buffer, already
        // chunked by ObjC; nothing to copy or free.
        array_add(*events_this_frame, event);
    }
}

// The setters in module.jai are #c_call #no_context with
// scalar arguments, so ObjC holds them directly; no
// wrappers, no push_context (fixed array, no allocation).
// add_event above keeps push_context: array_add allocates
// through the context allocator when growing.
Macos_Context :: struct {
    nsapp:           *void;
    mtl_device:      *void;
    func_add_event: #type (event: Event) -> void #c_call;
    func_set_window_extent: #type (window: Window, width: s32, height: s32) -> void #c_call;
    func_set_window_scale: #type (window: Window, scale: float) -> void #c_call;
    func_set_window_position: #type (window: Window, x: s32, y: s32) -> void #c_call;
    func_set_mouse_position: #type (window: Window, x: float, y: float,
                                    delta_x: float, delta_y: float) -> void #c_call;
}
macos_window_framework_context: Macos_Context #elsewhere macos_impl;

init_macos_window_framework :: () -> void #c_call #foreign macos_impl;
create_nswindow :: (width: s32, height: s32, title: string, window: Window) -> *void #c_call #foreign macos_impl "create_window";
destroy_nswindow :: (nswindow: *void) -> void #c_call #foreign macos_impl "destroy_window";
pump_events :: () -> void #c_call #foreign macos_impl;
wait_events :: (timeout_ms: s64) -> void #c_call #foreign macos_impl;
set_text_input_enabled_foreign :: (nswindow: *void, enabled: bool) -> bool #c_call #foreign macos_impl "set_text_input_enabled";
set_text_input_rect_foreign :: (nswindow: *void, x: float, y: float, width: float, height: float) -> void #c_call #foreign macos_impl "set_text_input_rect";
set_cursor_shape_foreign :: (nswindow: *void, shape: u32) -> void #c_call #foreign macos_impl "set_cursor_shape";
set_window_title_foreign :: (nswindow: *void, title: string) -> void #c_call #foreign macos_impl "set_window_title";
set_clipboard_text_foreign :: (text: string) -> void #c_call #foreign macos_impl "set_clipboard_text";
get_clipboard_text_foreign :: () -> string #c_call #foreign macos_impl "get_clipboard_text";

macos_impl :: #library,no_dll "macos_impl";

Metal      :: #library,system,link_always "Metal";
libobjc    :: #library,system,link_always "libobjc";
AppKit     :: #library,system,link_always "AppKit";
QuartzCore :: #library,system,link_always "QuartzCore";

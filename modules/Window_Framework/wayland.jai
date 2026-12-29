// Wayland backend for Window_Framework, mirroring macos.jai.
// Pure Jai over the generated Wayland binding plus xkbcommon
// for keyboard layout.

// Window is an index (module.jai) into the windows array
// of Wayland_Window fat structs. The index is also the
// wl_surface user data and listener data, so callbacks
// recover it without a registry.
create_window :: (extent: s32x2, title: string) -> Window {
    if !display init_wayland();

    window := allocate_window(); // zeroes slot, text input on
    windows[window].logical_extent = extent;
    // Logical extent and scale live in the fat struct in
    // module.jai; pixel extent is extent * scale, computed
    // only where a framebuffer is sized.
    set_window_scale(window, xx output_scale);
    windows[window].size.extent = .{xx extent.x, xx extent.y};

    windows[window].surface = wl_compositor_create_surface(compositor);
    wl_proxy_set_user_data(xx windows[window].surface, cast(*void) window);
    windows[window].xdg_surf = xdg_wm_base_get_xdg_surface(wm_base, windows[window].surface);
    xdg_surface_add_listener(windows[window].xdg_surf, *surface_listener, cast(*void) window);

    windows[window].toplevel = xdg_surface_get_toplevel(windows[window].xdg_surf);
    xdg_toplevel_add_listener(windows[window].toplevel, *toplevel_listener, cast(*void) window);
    // temp_c_string: title is a Jai string, not necessarily
    // NUL-terminated; set_title takes a C string.
    xdg_toplevel_set_title(windows[window].toplevel, temp_c_string(title));
    xdg_toplevel_set_app_id(windows[window].toplevel, "shapeless".data);

    if output_scale != 1 wl_surface_set_buffer_scale(windows[window].surface, output_scale);
    wl_surface_commit(windows[window].surface);

    // The window is not mapped until the first configure is acked.
    while !windows[window].configured {
        if wl_display_dispatch(display) == -1 break;
    }

    return window;
}

// Window title, see module.jai. Flushed immediately so
// the compositor shows it without waiting for the next
// frame commit.
set_window_title :: (window: Window, title: string) {
    if window < 0 || window >= MAX_WINDOW_COUNT return;
    if !windows[window].toplevel return;
    xdg_toplevel_set_title(windows[window].toplevel, temp_c_string(title));
    wl_display_flush(display);
}

destroy_window :: (window: Window) {
    if pointer_window == window  pointer_window = INVALID_WINDOW;
    if keyboard_window == window keyboard_window = INVALID_WINDOW;
    if text_input_window == window {
        // No empty TEXT_PREEDIT queued: destroy is the app's
        // own doing, and an event queued between pumps would
        // be cleared by the next pump before it is seen.
        disable_text_input();
        clear_pending_text_input();
        preedit_active = false;
        text_input_window = INVALID_WINDOW;
    }
    xdg_toplevel_destroy(windows[window].toplevel);
    xdg_surface_destroy(windows[window].xdg_surf);
    wl_surface_destroy(windows[window].surface);
    wl_display_flush(display);
    free_window(window); // zeroes slot, surface null = free
}

// Text input (IME), see module.jai. Enabled by default per
// window; the flag is all that changes for a window the
// text-input object has not entered (or when the compositor
// offers no text-input manager at all, in which case plain
// typing still arrives as TEXT from the xkb fallback in
// keyboard_key). Disabling the entered window disables the
// object and drops any pending composition; if one was
// active, an empty TEXT_PREEDIT is owed and delivered at
// the start of the next pump (module.jai), since queueing
// it here would be cleared unseen by that pump.
set_text_input_enabled :: (window: Window, enabled: bool) {
    if window < 0 || window >= MAX_WINDOW_COUNT return;
    windows[window].text_input_enabled = enabled;
    if window != text_input_window || !text_input return;
    if enabled {
        if !text_input_active enable_text_input(window);
    } else {
        disable_text_input();
        clear_pending_text_input();
        if preedit_active windows[window].empty_preedit_owed = true;
        preedit_active = false;
    }
}

// Caret rect in logical points, top-left origin. Stored per
// window and sent on enter/enable; sent immediately (with
// commit) when this window is the entered, enabled one, so
// the candidate window follows the caret.
set_text_input_rect :: (window: Window, x: float, y: float, width: float, height: float) {
    if window < 0 || window >= MAX_WINDOW_COUNT return;
    windows[window].text_input_rect = .{x, y, width, height};
    if window == text_input_window && text_input && text_input_active {
        send_text_input_rect(window);
        zwp_text_input_v3_commit(text_input);
    }
}

// Cursor shape, see module.jai. wp_cursor_shape_manager_v1
// lets the compositor pick the themed cursor; sway/wlroots
// supports it. No manager: no-op, compositor default stays.
// Shape is stored per window and applied on pointer enter
// (set_shape needs the enter serial) and immediately when
// set on the entered window. HIDDEN is wl_pointer_set_cursor
// with a null surface, same enter serial.
set_cursor_shape :: (window: Window, shape: Cursor_Shape) {
    if window < 0 || window >= MAX_WINDOW_COUNT return;
    windows[window].cursor_shape = shape;
    if window == pointer_window apply_cursor_shape(window);
}

apply_cursor_shape :: (window: Window) {
    shape := windows[window].cursor_shape;
    if shape == .HIDDEN {
        if pointer wl_pointer_set_cursor(pointer, pointer_enter_serial, null, 0, 0);
        return;
    }
    if !cursor_shape_device return;
    wp_cursor_shape_device_v1_set_shape(cursor_shape_device,
        pointer_enter_serial, xx to_wp_cursor_shape(shape));
}

to_wp_cursor_shape :: (shape: Cursor_Shape) -> Wp_Cursor_Shape_Device_V1_Shape {
    if shape == {
    case .TEXT;              return .TEXT;
    case .POINTER;           return .POINTER;
    case .RESIZE_HORIZONTAL; return .EW_RESIZE;
    case .RESIZE_VERTICAL;   return .NS_RESIZE;
    case .RESIZE_DIAGONAL_1; return .NWSE_RESIZE;
    case .RESIZE_DIAGONAL_2; return .NESW_RESIZE;
    case .MOVE;              return .MOVE;
    case .NOT_ALLOWED;       return .NOT_ALLOWED;
    case .WAIT;              return .WAIT;
    case .CROSSHAIR;         return .CROSSHAIR;
    }
    return .DEFAULT;
}

maybe_create_cursor_shape_device :: () {
    if cursor_shape_manager && pointer && !cursor_shape_device {
        cursor_shape_device = wp_cursor_shape_manager_v1_get_pointer(cursor_shape_manager, pointer);
    }
}

// Clipboard, see module.jai. We own the selection through
// a wl_data_source serving clipboard_text; other apps'
// selection arrives as a wl_data_offer tracked from the
// data_device selection event. Primary selection is not
// exposed.
set_clipboard_text :: (text: string) {
    // Stored copy first: get_clipboard_text returns it
    // directly while we own the selection, and the send
    // handler serves it to whoever pastes. push_context:
    // the copy is clipboard-owned and freed by a later set
    // or by cancelled, both under push_context, so allocate
    // it there too, whatever the caller's context allocator
    // is.
    new_text: string;
    push_context { new_text = copy_string(text); }
    if !data_device_manager || !data_device {
        // No way to own the selection; keep the copy so
        // get still returns it locally.
        push_context { free(clipboard_text); }
        clipboard_text = new_text;
        clipboard_text_set = true;
        return;
    }

    source := wl_data_device_manager_create_data_source(data_device_manager);
    wl_data_source_add_listener(source, *data_source_listener, null);
    wl_data_source_offer(source, "text/plain;charset=utf-8".data);
    wl_data_source_offer(source, "UTF8_STRING".data);
    wl_data_source_offer(source, "text/plain".data);
    // Serial of the last input event: compositors reject
    // set_selection with a stale or zero serial, which
    // arrives as cancelled on the new source. Call this
    // from a key/mouse handler.
    wl_data_device_set_selection(data_device, source, last_serial);
    wl_display_flush(display);

    // Replace the old source only after the new selection
    // is queued; destroying it ourselves means its
    // cancelled event is never delivered.
    if clipboard_source wl_data_source_destroy(clipboard_source);
    push_context { free(clipboard_text); }
    clipboard_source = source;
    clipboard_text = new_text;
    clipboard_text_set = true;
}

get_clipboard_text :: () -> (ok: bool, text: string) {
    ok: bool;
    text: string;

    // Our own selection: return the stored copy. Going
    // through the offer pipe would deadlock -- the send
    // event asking us to write is only dispatched by the
    // pump this call is blocking. clipboard_text_set
    // distinguishes set("") from never set, matching
    // macOS: empty text is ok, no text is not. The copy is
    // made under push_context (default allocator) whatever
    // the caller's context allocator is; the caller frees
    // it under push_context too (module.jai contract).
    if clipboard_source || !data_device {
        if clipboard_source || clipboard_text_set {
            push_context { text = copy_string(clipboard_text); }
            return true, text;
        }
        return false, "";
    }
    if !clipboard_offer || !clipboard_offer_mime.count return false, "";

    fds: [2] s32;
    if pipe(*fds) != 0 return false, "";
    wl_data_offer_receive(clipboard_offer, clipboard_offer_mime.data, fds[1]);
    close(fds[1]);
    wl_display_flush(display);

    // The owner writes to the pipe from its own process;
    // poll with an idle deadline, reset by every chunk, so
    // a wedged owner cannot hang the editor but a large
    // paste from a slow owner still completes. No display
    // dispatch while waiting: events queued here would be
    // cleared unseen by the next pump. Reserve under
    // push_context so the array remembers the default
    // allocator and every growth, and the caller's free of
    // the returned string, use it.
    bytes: [..] u8;
    push_context { array_reserve(*bytes, 8192); }
    deadline := seconds_since_init() + 1.0;
    while true {
        remaining_ms := cast(s64) ((deadline - seconds_since_init()) * 1000);
        if remaining_ms <= 0 {
            close(fds[0]);
            array_free(bytes);
            return false, "";
        }
        poll_fd: pollfd;
        poll_fd.fd = fds[0];
        poll_fd.events = POLLIN;
        poll_result := poll(*poll_fd, 1, xx remaining_ms);
        if poll_result < 0 {
            if errno() == EINTR continue;
            close(fds[0]);
            array_free(bytes);
            return false, "";
        }
        if poll_result == 0 continue; // timeout: deadline check above expires
        buffer: [8192] u8;
        count := read(fds[0], buffer.data, xx buffer.count);
        if count < 0 {
            if errno() == EINTR continue;
            close(fds[0]);
            array_free(bytes);
            return false, "";
        }
        if count == 0 break; // owner closed: done
        deadline = seconds_since_init() + 1.0;
        chunk: [] u8 = .{count = count, data = buffer.data};
        array_add(*bytes, ..chunk);
    }
    close(fds[0]);

    // Hand the accumulated bytes over as the owned string;
    // the array's allocation is the string's.
    ok = true;
    text = string.{count = bytes.count, data = bytes.data};
    return ok, text;
}

// For VK_KHR_wayland_surface.
get_wayland_display :: () -> *wl_display { return display; }
get_wayland_surface :: (window: Window) -> *wl_surface {
    if window < 0 || window >= MAX_WINDOW_COUNT return null;
    return windows[window].surface;
}

update_window_events :: () {
    pump_wayland_events(0);
}

// Block until at least one event arrives or timeout_ms passes
// (-1 waits forever), then fill events_this_frame and the
// resize/move flags exactly like update_window_events.
wait_window_events :: (timeout_ms: s64) {
    pump_wayland_events(timeout_ms);
}

#scope_file

// Windows the pointer and keyboard are currently in, for
// attributing events that carry no surface of their own
// (button, axis, key). INVALID_WINDOW when outside.
pointer_window:  Window = INVALID_WINDOW;
keyboard_window: Window = INVALID_WINDOW;

pump_wayland_events :: (timeout_ms: s64) {
    clear_events(); // event text is inline, nothing to free
    deliver_owed_empty_preedit();
    reset_mouse_deltas();

    wl_display_dispatch_pending(display);
    emit_due_key_repeat();

    // Events already queued: do not block waiting for more.
    if timeout_ms != 0 && (events_this_frame.count || any_window_resized_or_moved()) return;

    // Prepare, poll, read if the compositor sent anything, then
    // dispatch. prepare_read fails while events are still queued;
    // dispatching them is what unblocks it, so never poll first.
    while wl_display_prepare_read(display) != 0 {
        wl_display_dispatch_pending(display);
        emit_due_key_repeat();
        if timeout_ms != 0 && (events_this_frame.count || any_window_resized_or_moved()) return;
    }
    wl_display_flush(display);

    // Wake at the next key repeat deadline even if the caller
    // would wait longer (or forever).
    poll_timeout: s32 = -1;
    if timeout_ms >= 0 {
        poll_timeout = xx min(timeout_ms, 0x7FFF_FFFF);
    }
    if repeat_held_keycode != 0 && repeat_rate > 0 {
        until_repeat_ms := cast(s64) ((next_repeat_time - seconds_since_init()) * 1000) + 1;
        if until_repeat_ms < 0 until_repeat_ms = 0;
        if poll_timeout < 0 || until_repeat_ms < poll_timeout {
            poll_timeout = xx min(until_repeat_ms, 0x7FFF_FFFF);
        }
    }

    poll_fd: pollfd;
    poll_fd.fd = wl_display_get_fd(display);
    poll_fd.events = POLLIN;
    if poll(*poll_fd, 1, poll_timeout) > 0 && (poll_fd.revents & POLLIN) {
        wl_display_read_events(display);
    } else {
        wl_display_cancel_read(display);
    }

    wl_display_dispatch_pending(display);
    emit_due_key_repeat();
}

// The compositor does not send repeats; repeat_info gives the
// rate and delay and the client synthesizes them. One repeat
// per pump at most: if the caller was away for several
// intervals, skip the missed ones instead of bursting.
emit_due_key_repeat :: () {
    if repeat_held_keycode == 0 || repeat_rate <= 0 || !xkb_state return;
    now := seconds_since_init();
    if now < next_repeat_time return;

    event: Event;
    event.kind = .KEYBOARD;
    event.key_code = keycode_to_key_code(repeat_held_keycode);
    event.key_pressed = true;
    event.is_repeat = true;
    event.modifier_flags = modifier_flags;
    event.window = keyboard_window;
    array_add(*events_this_frame, event);
    queue_fallback_text(repeat_held_keycode);

    interval := 1.0 / cast(float64) repeat_rate;
    next_repeat_time += interval;
    if next_repeat_time <= now next_repeat_time = now + interval;
}


display:    *wl_display;
registry:   *wl_registry;
compositor: *wl_compositor;
wm_base:    *xdg_wm_base;
seat:       *wl_seat;
pointer:    *wl_pointer;
keyboard:   *wl_keyboard;
output:     *wl_output;
text_input_manager: *zwp_text_input_manager_v3; // null when not offered
text_input:         *zwp_text_input_v3;
data_device_manager: *wl_data_device_manager; // null when not offered
data_device:         *wl_data_device;
cursor_shape_manager: *wp_cursor_shape_manager_v1; // null when not offered
cursor_shape_device:  *wp_cursor_shape_device_v1;
// Serial of the last pointer enter: set_shape and
// wl_pointer_set_cursor reject any other serial.
pointer_enter_serial: u32;
output_scale: s32 = 1;

// Serial of the last input event (pointer/keyboard enter,
// button, key), for wl_data_device_set_selection, which
// compositors reject with a stale serial.
last_serial: u32;

// Clipboard state. clipboard_source/clipboard_text: our
// selection ownership, text is an owned copy served by the
// send handler; clipboard_text_set distinguishes set("")
// from never set. clipboard_offer/clipboard_offer_mime:
// the current selection offer from another app (or echoing
// our own); mime is an owned copy of the offered name as
// the owner spelled it (receive must ask for that exact
// string), chosen by preference as offer events arrive on
// pending_offer before the selection event names it. All
// of these strings are allocated and freed under
// push_context.
clipboard_source:   *wl_data_source;
clipboard_text:     string;
clipboard_text_set: bool;
clipboard_offer:       *wl_data_offer;
clipboard_offer_mime:  string;
pending_offer:         *wl_data_offer;
pending_offer_mime:    string;
pending_offer_rank:    s32;

modifier_flags: Modifier_Flags;

init_wayland :: () {
    // Clipboard send writes to a pipe whose reader may have
    // gone away; SIGPIPE's default action would kill the
    // editor. Ignore it once, here: writes then fail with
    // EPIPE and the send handler treats that as done.
    signal(SIGPIPE, SIG_IGN);

    display = wl_display_connect(null);
    assert(display != null, "wl_display_connect failed: no Wayland compositor?");

    registry = wl_display_get_registry(display);
    wl_registry_add_listener(registry, *registry_listener, null);
    wl_display_roundtrip(display);

    assert(compositor != null, "compositor does not offer wl_compositor");
    assert(wm_base != null, "compositor does not offer xdg_wm_base");

    // Seat capabilities arrive after binding; roundtrip again so
    // pointer/keyboard exist before the first window.
    wl_display_roundtrip(display);
}

registry_listener := wl_registry_listener.{
    global = registry_global,
    global_remove = registry_global_remove,
};

registry_global :: (data: *void, self: *wl_registry, name: u32, iface: *u8, version: u32) #c_call {
    // push_context: to_string and the generated bind/listener
    // wrappers are native Jai procs; this creates objects.
    push_context {
        interface_name := to_string(iface);
        if interface_name == {
        case "wl_compositor";
            compositor = xx wl_registry_bind(self, name, *wl_compositor_interface, min(version, 4));
        case "xdg_wm_base";
            wm_base = xx wl_registry_bind(self, name, *xdg_wm_base_interface, min(version, 2));
            xdg_wm_base_add_listener(wm_base, *wm_base_listener, null);
        case "wl_seat";
            seat = xx wl_registry_bind(self, name, *wl_seat_interface, min(version, 7));
            wl_seat_add_listener(seat, *seat_listener, null);
            maybe_create_text_input(); // manager may already be bound
            maybe_create_data_device();
        case "zwp_text_input_manager_v3";
            text_input_manager = xx wl_registry_bind(self, name, *zwp_text_input_manager_v3_interface, min(version, 1));
            maybe_create_text_input(); // seat may already be bound
        case "wp_cursor_shape_manager_v1";
            cursor_shape_manager = xx wl_registry_bind(self, name, *wp_cursor_shape_manager_v1_interface, min(version, 1));
            maybe_create_cursor_shape_device(); // pointer may already exist
        case "wl_data_device_manager";
            data_device_manager = xx wl_registry_bind(self, name, *wl_data_device_manager_interface, min(version, 3));
            maybe_create_data_device(); // seat may already be bound
        case "wl_output";
            output = xx wl_registry_bind(self, name, *wl_output_interface, min(version, 2));
            wl_output_add_listener(output, *output_listener, null);
        }
    }
}

registry_global_remove :: (data: *void, self: *wl_registry, name: u32) #c_call {
}

wm_base_listener := xdg_wm_base_listener.{
    ping = wm_base_ping,
};

wm_base_ping :: (data: *void, self: *xdg_wm_base, serial: u32) #c_call {
    // push_context: the generated pong wrapper is a native
    // Jai proc, not a foreign.
    push_context { xdg_wm_base_pong(self, serial); }
}

seat_listener := wl_seat_listener.{
    capabilities = seat_capabilities,
    name = seat_name,
};

seat_capabilities :: (data: *void, self: *wl_seat, capabilities: u32) #c_call {
    // push_context: creates pointer/keyboard objects through
    // generated native Jai wrappers.
    push_context {
        caps: Wl_Seat_Capability = xx capabilities;
        if (caps & .POINTER) && !pointer {
            pointer = wl_seat_get_pointer(self);
            wl_pointer_add_listener(pointer, *pointer_listener, null);
            maybe_create_cursor_shape_device(); // manager may already be bound
        }
        if (caps & .KEYBOARD) && !keyboard {
            keyboard = wl_seat_get_keyboard(self);
            wl_keyboard_add_listener(keyboard, *keyboard_listener, null);
        }
        maybe_create_text_input();
    }
}

seat_name :: (data: *void, self: *wl_seat, name: *u8) #c_call {
}

output_listener := wl_output_listener.{
    geometry = output_geometry,
    mode = output_mode,
    done = output_done,
    scale = output_scale_event,
    name = output_name,
    description = output_description,
};

output_geometry :: (data: *void, self: *wl_output, x: s32, y: s32, physical_width: s32, physical_height: s32, subpixel: s32, make: *u8, model: *u8, transform: s32) #c_call {
}
output_mode :: (data: *void, self: *wl_output, flags: u32, width: s32, height: s32, refresh: s32) #c_call {
}
output_done :: (data: *void, self: *wl_output) #c_call {
}
output_name :: (data: *void, self: *wl_output, name: *u8) #c_call {
}
output_description :: (data: *void, self: *wl_output, description: *u8) #c_call {
}

output_scale_event :: (data: *void, self: *wl_output, factor: s32) #c_call {
    // push_context: wl_surface_set_buffer_scale is a generated
    // native wrapper, not a foreign.
    push_context {
        output_scale = factor;
        // Single-output assumption (output_scale is global):
        // every open window takes the new scale. set_window_scale
        // sets the resized flag, so framebuffers are recreated
        // at the new pixel extent; buffer scale must follow or
        // the compositor scales the old buffer.
        for window: 0..MAX_WINDOW_COUNT-1 {
            if windows[window].surface {
                set_window_scale(window, xx factor);
                wl_surface_set_buffer_scale(windows[window].surface, factor);
            }
        }
    }
}

surface_listener := xdg_surface_listener.{
    configure = xdg_surface_configure,
};

xdg_surface_configure :: (data: *void, self: *xdg_surface, serial: u32) #c_call {
    // push_context: the generated ack wrapper is a native
    // Jai proc, not a foreign.
    push_context {
        xdg_surface_ack_configure(self, serial);
        window := cast(Window) data;
        windows[window].configured = true;
    }
}

toplevel_listener := xdg_toplevel_listener.{
    configure = xdg_toplevel_configure,
    close = xdg_toplevel_close,
    configure_bounds = xdg_toplevel_configure_bounds,
    wm_capabilities = xdg_toplevel_wm_capabilities,
};

xdg_toplevel_configure :: (data: *void, self: *xdg_toplevel, width: s32, height: s32, states: *wl_array) #c_call #no_context {
    window := cast(Window) data;
    // Zero means the compositor has no preference; keep ours.
    logical := windows[window].logical_extent;
    if width > 0 && height > 0 && (width != logical.x || height != logical.y) {
        windows[window].logical_extent = .{width, height};
        set_window_extent(window, width, height); // logical
    }
}

xdg_toplevel_close :: (data: *void, self: *xdg_toplevel) #c_call {
    // push_context: array_add allocates through the context
    // allocator when events_this_frame grows.
    push_context {
        event: Event;
        event.kind = .WINDOW;
        event.window_event_type = .CLOSE;
        event.window = cast(Window) data;
        array_add(*events_this_frame, event);
    }
}

xdg_toplevel_configure_bounds :: (data: *void, self: *xdg_toplevel, width: s32, height: s32) #c_call {
}
xdg_toplevel_wm_capabilities :: (data: *void, self: *xdg_toplevel, capabilities: *wl_array) #c_call {
}

//
// Pointer
//

pointer_listener := wl_pointer_listener.{
    enter = pointer_enter,
    leave = pointer_leave,
    motion = pointer_motion,
    button = pointer_button,
    axis = pointer_axis,
    frame = pointer_frame,
    axis_source = pointer_axis_source,
    axis_stop = pointer_axis_stop,
    axis_discrete = pointer_axis_discrete,
    axis_value120 = pointer_axis_value120,
    axis_relative_direction = pointer_axis_relative_direction,
};

pointer_enter :: (data: *void, self: *wl_pointer, serial: u32, surface: *wl_surface, surface_x: wl_fixed, surface_y: wl_fixed) #c_call {
    // push_context: apply_cursor_shape calls generated
    // native Jai wrappers.
    push_context {
    last_serial = serial;
    pointer_enter_serial = serial;
    pointer_window = cast(Window) wl_proxy_get_user_data(xx surface);
    apply_cursor_shape(pointer_window);
    set_mouse_position(pointer_window,
        cast(float) wl_fixed_to_double(surface_x),
        cast(float) wl_fixed_to_double(surface_y), 0, 0);
    }
}
pointer_leave :: (data: *void, self: *wl_pointer, serial: u32, surface: *wl_surface) #c_call #no_context {
    if pointer_window >= 0 && windows[pointer_window].surface == surface {
        pointer_window = INVALID_WINDOW;
    }
}
pointer_frame :: (data: *void, self: *wl_pointer) #c_call {
}
pointer_axis_source :: (data: *void, self: *wl_pointer, axis_source: u32) #c_call {
}
pointer_axis_stop :: (data: *void, self: *wl_pointer, time: u32, axis: u32) #c_call {
}
pointer_axis_discrete :: (data: *void, self: *wl_pointer, axis: u32, discrete: s32) #c_call {
}
pointer_axis_value120 :: (data: *void, self: *wl_pointer, axis: u32, value120: s32) #c_call {
}
pointer_axis_relative_direction :: (data: *void, self: *wl_pointer, axis: u32, direction: u32) #c_call {
}

pointer_motion :: (data: *void, self: *wl_pointer, time: u32, surface_x: wl_fixed, surface_y: wl_fixed) #c_call #no_context {
    // Motion queues no event: it only updates the
    // per-window position state. A drag polls that state
    // while the main loop switches from wait to poll.
    if pointer_window < 0 return;
    position: Vector2 = .{cast(float) wl_fixed_to_double(surface_x),
                          cast(float) wl_fixed_to_double(surface_y)};
    old := windows[pointer_window].mouse_position;
    set_mouse_position(pointer_window, position.x, position.y,
                       position.x - old.x, position.y - old.y);
}

pointer_button :: (data: *void, self: *wl_pointer, serial: u32, time: u32, button: u32, state: u32) #c_call {
    // push_context: array_add allocates through the context
    // allocator when events_this_frame grows.
    push_context {
        last_serial = serial;
        event: Event;
        event.kind = .MOUSE;
        event.key_pressed = state == xx Wl_Pointer_Button_State.PRESSED;
        event.modifier_flags = modifier_flags;
        event.window = pointer_window;
        if pointer_window >= 0 {
            event.mouse_position = get_mouse_position(pointer_window);
        }
        // Linux evdev button codes.
        if button == {
        case 0x110; event.key_code = .MOUSE_LEFT;
        case 0x111; event.key_code = .MOUSE_RIGHT;
        case 0x112; event.key_code = .MOUSE_MIDDLE;
        case 0x113; event.key_code = .MOUSE_BUTTON_4;
        case 0x114; event.key_code = .MOUSE_BUTTON_5;
        case;       event.key_code = .UNKNOWN;
        }
        array_add(*events_this_frame, event);
    }
}

pointer_axis :: (data: *void, self: *wl_pointer, time: u32, axis: u32, value: wl_fixed) #c_call {
    // push_context: array_add allocates through the context
    // allocator when events_this_frame grows.
    push_context {
        event: Event;
        event.kind = .MOUSE_SCROLL;
        event.modifier_flags = modifier_flags;
        event.window = pointer_window;
        if pointer_window >= 0 {
            event.mouse_position = get_mouse_position(pointer_window);
        }
        // No negation: sway/libinput natural_scroll already
        // inverts the axis, same as AppKit folds the macOS
        // preference into scrollingDelta. See Event.scroll
        // in module.jai.
        amount := cast(float) wl_fixed_to_double(value);
        if axis == xx Wl_Pointer_Axis.VERTICAL_SCROLL {
            event.scroll.y = amount;
        } else {
            event.scroll.x = amount;
        }
        array_add(*events_this_frame, event);
    }
}

//
// Keyboard, via xkbcommon
//

xkb_context: *void;
xkb_keymap:  *void;
xkb_state:   *void;

keyboard_listener := wl_keyboard_listener.{
    keymap = keyboard_keymap,
    enter = keyboard_enter,
    leave = keyboard_leave,
    key = keyboard_key,
    modifiers = keyboard_modifiers,
    repeat_info = keyboard_repeat_info,
};

keyboard_keymap :: (data: *void, self: *wl_keyboard, format: u32, fd: s32, size: u32) #c_call {
    // push_context: creates xkb context/keymap/state objects.
    push_context {
        if format != xx Wl_Keyboard_Keymap_Format.XKB_V1 {
            close(fd);
            return;
        }

        mapped := mmap(null, xx size, PROT_READ, MAP_PRIVATE, fd, 0);
        close(fd);
        if mapped == MAP_FAILED return;

        if !xkb_context xkb_context = xkb_context_new(0);
        if xkb_state  xkb_state_unref(xkb_state);
        if xkb_keymap xkb_keymap_unref(xkb_keymap);

        xkb_keymap = xkb_keymap_new_from_string(xkb_context, xx mapped, XKB_KEYMAP_FORMAT_TEXT_V1, 0);
        munmap(mapped, xx size);
        if xkb_keymap xkb_state = xkb_state_new(xkb_keymap);
    }
}

keyboard_enter :: (data: *void, self: *wl_keyboard, serial: u32, surface: *wl_surface, keys: *wl_array) #c_call {
    // push_context: array_add allocates through the context
    // allocator when events_this_frame grows.
    push_context {
        last_serial = serial;
        entered := cast(Window) wl_proxy_get_user_data(xx surface);
        if keyboard_window >= 0 && keyboard_window != entered {
            windows[keyboard_window].has_focus = false;
        }
        keyboard_window = entered;
        windows[keyboard_window].has_focus = true;
        event: Event;
        event.kind = .WINDOW;
        event.window_event_type = .GAINED_FOCUS;
        event.window = keyboard_window;
        array_add(*events_this_frame, event);
    }
}

keyboard_leave :: (data: *void, self: *wl_keyboard, serial: u32, surface: *wl_surface) #c_call {
    // push_context: array_add allocates through the context
    // allocator when events_this_frame grows.
    push_context {
        repeat_held_keycode = 0;
        event: Event;
        event.kind = .WINDOW;
        event.window_event_type = .LOST_FOCUS;
        event.window = cast(Window) wl_proxy_get_user_data(xx surface);
        if event.window >= 0 && event.window < MAX_WINDOW_COUNT {
            windows[event.window].has_focus = false;
        }
        if keyboard_window >= 0 && windows[keyboard_window].surface == surface {
            keyboard_window = INVALID_WINDOW;
        }
        array_add(*events_this_frame, event);
    }
}

keyboard_key :: (data: *void, self: *wl_keyboard, serial: u32, time: u32, key: u32, state: u32) #c_call {
    // push_context: array_add allocates through the context
    // allocator; keysym_to_key_code is a native Jai proc.
    push_context {
        last_serial = serial;
        if !xkb_state return;

        // Wayland sends evdev codes; xkb keycodes are evdev + 8.
        keycode := key + 8;
        pressed := state == xx Wl_Keyboard_Key_State.PRESSED;
        xkb_state_update_key(xkb_state, keycode, xx pressed);
        // The modifiers event arrives after the key event, so
        // without this a modifier's own press lacks its flag
        // and its release still carries it. macOS flagsChanged
        // reports the new state; match it.
        update_modifier_flags();

        event: Event;
        event.kind = .KEYBOARD;
        event.key_code = keycode_to_key_code(keycode);
        event.key_pressed = pressed;
        event.is_repeat = false; // repeats are synthesized above
        event.modifier_flags = modifier_flags;
        event.window = keyboard_window;
        array_add(*events_this_frame, event);
        if pressed queue_fallback_text(keycode);

        // Track the held key for synthesized repeats. A new
        // press replaces the held key; modifiers and keys the
        // keymap marks non-repeating never repeat.
        if pressed {
            if repeat_rate > 0 && xkb_keymap &&
               xkb_keymap_key_repeats(xkb_keymap, keycode) {
                repeat_held_keycode = keycode;
                next_repeat_time = seconds_since_init()
                    + cast(float64) repeat_delay_ms / 1000.0;
            } else {
                repeat_held_keycode = 0;
            }
        } else if keycode == repeat_held_keycode {
            repeat_held_keycode = 0;
        }
    }
}

keyboard_modifiers :: (data: *void, self: *wl_keyboard, serial: u32, mods_depressed: u32, mods_latched: u32, mods_locked: u32, group: u32) #c_call #no_context {
    if xkb_state {
        xkb_state_update_mask(xkb_state, mods_depressed, mods_latched, mods_locked, 0, 0, group);
    }
    update_modifier_flags();
}

update_modifier_flags :: () #no_context {
    modifier_flags = 0;
    if xkb_state {
        if xkb_state_mod_name_is_active(xkb_state, "Shift".data, XKB_STATE_MODS_EFFECTIVE) == 1   modifier_flags |= .SHIFT;
        if xkb_state_mod_name_is_active(xkb_state, "Control".data, XKB_STATE_MODS_EFFECTIVE) == 1 modifier_flags |= .CONTROL;
        if xkb_state_mod_name_is_active(xkb_state, "Mod1".data, XKB_STATE_MODS_EFFECTIVE) == 1    modifier_flags |= .ALT;
        if xkb_state_mod_name_is_active(xkb_state, "Mod4".data, XKB_STATE_MODS_EFFECTIVE) == 1    modifier_flags |= .CMD;
    }
}

// rate is keys per second, delay is milliseconds before the
// first repeat. Rate 0 disables repeat.
repeat_rate:         s32;
repeat_delay_ms:     s32;
repeat_held_keycode: u32; // xkb keycode, 0 = none held
next_repeat_time:    float64; // seconds_since_init() clock

keyboard_repeat_info :: (data: *void, self: *wl_keyboard, rate: s32, delay: s32) #c_call #no_context {
    repeat_rate = rate;
    repeat_delay_ms = delay;
    if rate <= 0 repeat_held_keycode = 0;
}

// Key_Code is the unshifted key, like the macOS keycode map:
// Shift+1 is _1 with SHIFT, not '!'. The state's keysym is
// the shifted one, so take the level-0 keysym for the key's
// layout instead.
keycode_to_key_code :: (keycode: u32) -> Key_Code {
    if xkb_keymap {
        syms: *u32;
        layout := xkb_state_key_get_layout(xkb_state, keycode);
        if xkb_keymap_key_get_syms_by_level(xkb_keymap, keycode, layout, 0, *syms) > 0 {
            return keysym_to_key_code(syms[0]);
        }
    }
    return keysym_to_key_code(xkb_state_key_get_one_sym(xkb_state, keycode));
}

// Key_Code values are ASCII for printable keys, so a keysym with
// a printable UTF-32 form maps directly, uppercased for letters.
keysym_to_key_code :: (keysym: u32) -> Key_Code {
    if keysym == {
    case 0xff08; return .BACKSPACE;
    case 0xff09; return .TAB;
    case 0xff0d; return .ENTER;
    case 0xff1b; return .ESCAPE;
    case 0xff51; return .LEFT;
    case 0xff53; return .RIGHT;
    case 0xff52; return .UP;
    case 0xff54; return .DOWN;
    case 0xff63; return .INSERT;
    case 0xffff; return .DELETE;
    case 0xff50; return .HOME;
    case 0xff57; return .END;
    case 0xff55; return .PAGE_UP;
    case 0xff56; return .PAGE_DOWN;
    case 0xffe1; return .LEFT_SHIFT;
    case 0xffe2; return .RIGHT_SHIFT;
    case 0xffe3; return .LEFT_CONTROL;
    case 0xffe4; return .RIGHT_CONTROL;
    case 0xffe9; return .LEFT_ALT;
    case 0xffea; return .RIGHT_ALT;
    case 0xffeb; return .LEFT_SUPER;
    case 0xffec; return .RIGHT_SUPER;
    }
    if keysym >= 0xffbe && keysym <= 0xffc9 { // F1..F12
        return xx (xx Key_Code.F1 + (keysym - 0xffbe));
    }

    codepoint := xkb_keysym_to_utf32(keysym);
    if codepoint >= #char "a" && codepoint <= #char "z" codepoint -= 32;
    if codepoint >= 32 && codepoint < 127 return xx codepoint;
    return .UNKNOWN;
}

//
// Text input (IME), zwp_text_input_v3
//

// Window the text-input object has entered, INVALID_WINDOW
// when it has not (no manager, no input method, or focus is
// elsewhere). text_input_active: enable has been committed
// and not yet disabled, so enable/disable are not resent.
text_input_window: Window = INVALID_WINDOW;
text_input_active: bool;

// preedit_string/commit_string/delete_surrounding_text are
// double-buffered: they only replace this pending state,
// done applies it as TEXT/TEXT_PREEDIT events. Pending text
// lives in fixed buffers, no allocation per composition
// update; text longer than the buffer is truncated at a
// UTF-8 boundary (4096 bytes is far beyond a composition
// or a commit; on done it splits into 64-byte events).
// preedit_active: a non-empty TEXT_PREEDIT has been queued
// and not yet ended, so leave knows to queue the empty one.
PENDING_TEXT_BUFFER_SIZE :: 4096;
pending_preedit_buffer:       [PENDING_TEXT_BUFFER_SIZE] u8;
pending_preedit_count:        s64;
pending_preedit_cursor_begin: s32 = -1;
pending_preedit_cursor_end:   s32 = -1;
pending_preedit_set:          bool;
pending_commit_buffer:        [PENDING_TEXT_BUFFER_SIZE] u8;
pending_commit_count:         s64;
pending_commit_set:           bool;
pending_delete_before:        s32;
pending_delete_after:         s32;
pending_delete_set:           bool;
preedit_active:               bool;

// The object needs both the manager global and the seat,
// which the registry may announce in either order; called
// from both binds and from seat_capabilities, creates once.
maybe_create_text_input :: () {
    if text_input || !text_input_manager || !seat return;
    text_input = zwp_text_input_manager_v3_get_text_input(text_input_manager, seat);
    zwp_text_input_v3_add_listener(text_input, *text_input_listener, null);
}

send_text_input_rect :: (window: Window) {
    rect := windows[window].text_input_rect;
    zwp_text_input_v3_set_cursor_rectangle(text_input,
        cast(s32) rect.x, cast(s32) rect.y,
        cast(s32) rect.width, cast(s32) rect.height);
}

// Enable resets compositor-side state, so the caret rect
// must follow before commit. Surrounding text and content
// type are not sent: defaults (none/normal) stand.
enable_text_input :: (window: Window) {
    zwp_text_input_v3_enable(text_input);
    send_text_input_rect(window);
    zwp_text_input_v3_commit(text_input);
    text_input_active = true;
}

disable_text_input :: () {
    if !text_input || !text_input_active return;
    zwp_text_input_v3_disable(text_input);
    zwp_text_input_v3_commit(text_input);
    text_input_active = false;
}

clear_pending_text_input :: () {
    pending_preedit_count = 0;
    pending_preedit_cursor_begin = -1;
    pending_preedit_cursor_end   = -1;
    pending_preedit_set = false;
    pending_commit_count = 0;
    pending_commit_set  = false;
    pending_delete_before = 0;
    pending_delete_after  = 0;
    pending_delete_set = false;
}

// Copy a callback string (null = empty) into a fixed
// pending buffer, truncating at a UTF-8 boundary.
store_pending_text :: (buffer: *[PENDING_TEXT_BUFFER_SIZE] u8, count: *s64, text: *u8) #no_context {
    count.* = 0;
    if !text return;
    length := c_style_strlen(text);
    n := length;
    if n > PENDING_TEXT_BUFFER_SIZE n = PENDING_TEXT_BUFFER_SIZE;
    // Do not truncate inside a UTF-8 sequence.
    while n > 0 && n < length && (text[n] & 0xC0) == 0x80 {
        n -= 1;
    }
    if n == 0 && length > 0 {
        n = length;
        if n > PENDING_TEXT_BUFFER_SIZE n = PENDING_TEXT_BUFFER_SIZE;
    }
    for i: 0..n-1 {
        buffer.*[i] = text[i];
    }
    count.* = n;
}

queue_empty_preedit :: (window: Window) {
    // Empty text: composition ended.
    queue_text_events(.TEXT_PREEDIT, window, modifier_flags, "", -1, -1, 0, 0);
    preedit_active = false;
}

text_input_listener := zwp_text_input_v3_listener.{
    enter = text_input_enter,
    leave = text_input_leave,
    preedit_string = text_input_preedit_string,
    commit_string = text_input_commit_string,
    delete_surrounding_text = text_input_delete_surrounding_text,
    done = text_input_done,
};

text_input_enter :: (data: *void, self: *zwp_text_input_v3, surface: *wl_surface) #c_call {
    // push_context: array_add allocates through the context
    // allocator; the generated wrappers are native Jai procs.
    push_context {
        window := cast(Window) wl_proxy_get_user_data(xx surface);
        if window < 0 || window >= MAX_WINDOW_COUNT || windows[window].surface != surface {
            // Enter for a surface that is not ours: no window
            // is entered now, so disable whatever was active
            // and end its composition.
            disable_text_input();
            clear_pending_text_input();
            if preedit_active && text_input_window != INVALID_WINDOW {
                queue_empty_preedit(text_input_window);
            }
            preedit_active = false;
            text_input_window = INVALID_WINDOW;
            return;
        }
        // Leave normally precedes enter on another window;
        // if it did not, disable the old window first (the
        // object is enabled per entered window) and end its
        // composition before enabling the new one.
        if text_input_window != INVALID_WINDOW && text_input_window != window {
            disable_text_input();
            if preedit_active queue_empty_preedit(text_input_window);
        }
        clear_pending_text_input();
        text_input_window = window;
        if windows[window].text_input_enabled && !text_input_active {
            enable_text_input(window);
        }
    }
}

text_input_leave :: (data: *void, self: *zwp_text_input_v3, surface: *wl_surface) #c_call {
    // push_context: array_add allocates through the context
    // allocator; the generated wrappers are native Jai procs.
    push_context {
        window := cast(Window) wl_proxy_get_user_data(xx surface);
        if window != text_input_window return;
        disable_text_input(); // no-op if it was not enabled
        clear_pending_text_input();
        if preedit_active queue_empty_preedit(window);
        text_input_window = INVALID_WINDOW;
    }
}

text_input_preedit_string :: (data: *void, self: *zwp_text_input_v3, text: *u8, cursor_begin: s32, cursor_end: s32) #c_call #no_context {
    // Fixed pending buffer, no allocation, no context.
    store_pending_text(*pending_preedit_buffer, *pending_preedit_count, text);
    pending_preedit_cursor_begin = cursor_begin;
    pending_preedit_cursor_end   = cursor_end;
    pending_preedit_set = true;
}

text_input_commit_string :: (data: *void, self: *zwp_text_input_v3, text: *u8) #c_call #no_context {
    // Fixed pending buffer, no allocation, no context.
    store_pending_text(*pending_commit_buffer, *pending_commit_count, text);
    pending_commit_set = true;
}

text_input_delete_surrounding_text :: (data: *void, self: *zwp_text_input_v3, before_length: u32, after_length: u32) #c_call #no_context {
    pending_delete_before = xx before_length;
    pending_delete_after  = xx after_length;
    pending_delete_set = true;
}

text_input_done :: (data: *void, self: *zwp_text_input_v3, serial: u32) #c_call {
    // push_context: array_add allocates through the context
    // allocator when events_this_frame grows.
    push_context {
        window := text_input_window;
        if window == INVALID_WINDOW || !windows[window].text_input_enabled {
            // Left or disabled before done: drop the pending
            // state, the app asked for no TEXT events.
            clear_pending_text_input();
            return;
        }

        // Delete counts apply around the caret before the
        // committed text is inserted, so they ride on the
        // same TEXT event; a delete with no commit is a
        // TEXT with empty text. An empty commit with no
        // delete is a no-op and queues nothing.
        if pending_commit_count || pending_delete_before || pending_delete_after {
            queue_text_events(.TEXT, window, modifier_flags,
                string.{count = pending_commit_count, data = pending_commit_buffer.data},
                -1, -1, pending_delete_before, pending_delete_after);
        }

        // Empty preedit ends the composition; queue it only
        // if one was active, compositors also send it as
        // part of a plain commit. Cursor range is -1 when
        // the text is empty, whatever the IME sent.
        if pending_preedit_set && (pending_preedit_count || preedit_active) {
            // Cursor range is -1 when the text is empty,
            // whatever the IME sent.
            cursor_begin := pending_preedit_cursor_begin;
            cursor_end   := pending_preedit_cursor_end;
            if !pending_preedit_count {
                cursor_begin = -1;
                cursor_end   = -1;
            }
            queue_text_events(.TEXT_PREEDIT, window, modifier_flags,
                string.{count = pending_preedit_count, data = pending_preedit_buffer.data},
                cursor_begin, cursor_end, 0, 0);
            preedit_active = pending_preedit_count > 0;
        }

        clear_pending_text_input();
    }
}

// Plain-typing fallback for when the text-input object has
// not entered the keyboard window: no manager global, or a
// compositor/input method that never enters (sway without
// an IM). Then commit_string will never arrive, so the
// key's own UTF-8 is the text. When entered, this returns
// and commit_string is the only TEXT source, no doubling.
// Chords are not text: CONTROL/CMD/ALT suppress it, SHIFT
// does not. Also suppressed when the window disabled text
// input, per the module.jai contract.
queue_fallback_text :: (keycode: u32) {
    if !xkb_state || keyboard_window == INVALID_WINDOW return;
    if text_input_window == keyboard_window return;
    if !windows[keyboard_window].text_input_enabled return;
    if modifier_flags & (.CONTROL | .CMD | .ALT) != 0 return;

    buffer: [32] u8;
    length := xkb_state_key_get_utf8(xkb_state, keycode, buffer.data, xx buffer.count);
    if length <= 0 return;
    if length > buffer.count - 1 length = xx (buffer.count - 1);
    // First codepoint >= 0x20 and != 0x7f: control and DEL
    // are single bytes in UTF-8 and every multi-byte lead
    // byte belongs to a codepoint >= 0x80, so the first
    // byte decides. Tab/enter/backspace/escape are below
    // 0x20 and stay KEYBOARD-only.
    if buffer[0] < 0x20 || buffer[0] == 0x7f return;

    queue_text_events(.TEXT, keyboard_window, modifier_flags,
        string.{count = xx length, data = buffer.data}, -1, -1, 0, 0);
}

//
// Clipboard, wl_data_device
//

// The data device needs both the manager global and the
// seat, in either registry order, like the text-input
// object. Creating it also turns on drag-and-drop enter
// offers, which we do not support and destroy on sight.
maybe_create_data_device :: () {
    if data_device || !data_device_manager || !seat return;
    data_device = wl_data_device_manager_get_data_device(data_device_manager, seat);
    wl_data_device_add_listener(data_device, *data_device_listener, null);
}

data_device_listener := wl_data_device_listener.{
    data_offer = data_device_data_offer,
    enter = data_device_enter,
    leave = data_device_leave,
    motion = data_device_motion,
    drop = data_device_drop,
    selection = data_device_selection,
};

data_device_data_offer :: (data: *void, self: *wl_data_device, id: *wl_data_offer) #c_call {
    // push_context: the generated add_listener wrapper is
    // a native Jai proc.
    push_context {
        // A fresh offer supersedes a pending one that the
        // selection event never named.
        if pending_offer && pending_offer != clipboard_offer {
            wl_data_offer_destroy(pending_offer);
        }
        pending_offer = id;
        free(pending_offer_mime);
        pending_offer_mime = "";
        pending_offer_rank = 0;
        wl_data_offer_add_listener(id, *data_offer_listener, null);
    }
}

data_device_enter :: (data: *void, self: *wl_data_device, serial: u32, surface: *wl_surface, x: wl_fixed, y: wl_fixed, id: *wl_data_offer) #c_call {
    // Drag-and-drop is not supported: destroy the offer
    // so the drag shows as not accepted. The selection
    // offer is a different object and is untouched.
    push_context {
        if id && id != clipboard_offer {
            // The DnD offer was announced through data_offer
            // first, so it may be the pending one; it is not
            // a selection offer, clear that tracking too.
            if id == pending_offer {
                pending_offer = null;
                free(pending_offer_mime);
                pending_offer_mime = "";
                pending_offer_rank = 0;
            }
            wl_data_offer_destroy(id);
        }
    }
}
data_device_leave :: (data: *void, self: *wl_data_device) #c_call {
}
data_device_motion :: (data: *void, self: *wl_data_device, time: u32, x: wl_fixed, y: wl_fixed) #c_call {
}
data_device_drop :: (data: *void, self: *wl_data_device) #c_call {
}

data_device_selection :: (data: *void, self: *wl_data_device, id: *wl_data_offer) #c_call {
    // push_context: the generated destroy wrapper is a
    // native Jai proc.
    push_context {
        if clipboard_offer && clipboard_offer != id {
            wl_data_offer_destroy(clipboard_offer);
        }
        clipboard_offer = id;
        free(clipboard_offer_mime);
        clipboard_offer_mime = "";
        if id && id == pending_offer {
            clipboard_offer_mime = pending_offer_mime;
            pending_offer = null;
            pending_offer_mime = "";
            pending_offer_rank = 0;
        }
        // id null: selection cleared or focus lost.
    }
}

data_offer_listener := wl_data_offer_listener.{
    offer = data_offer_offer,
    source_actions = data_offer_source_actions,
    action = data_offer_action,
};

// Mime types arrive one per offer event before selection
// names the offer. Keep the best text type by preference.
// Matching is case-insensitive (owners spell the charset
// UTF-8, utf8, ...), but the stored name is a copy of the
// offered spelling: wl_data_offer_receive must ask for
// the string the owner offered.
data_offer_offer :: (data: *void, self: *wl_data_offer, mime_type: *u8) #c_call {
    if self != pending_offer || !mime_type return;
    rank: s32;
    if mime_type_equals(mime_type, "text/plain;charset=utf-8") ||
       mime_type_equals(mime_type, "text/plain;charset=utf8") {
        rank = 3;
    } else if mime_type_equals(mime_type, "UTF8_STRING") {
        rank = 2;
    } else if mime_type_equals(mime_type, "text/plain") {
        rank = 1;
    }
    if rank > pending_offer_rank {
        // push_context: alloc/free under the default
        // allocator, like the other clipboard strings.
        // count + 1 with a NUL: receive takes a C string,
        // and copy_string does not terminate.
        push_context {
            free(pending_offer_mime);
            mime := to_string(mime_type);
            pending_offer_mime = .{count = mime.count, data = alloc(mime.count + 1)};
            memcpy(pending_offer_mime.data, mime.data, mime.count);
            pending_offer_mime.data[mime.count] = 0;
        }
        pending_offer_rank = rank;
    }
}

mime_type_equals :: (mime_type: *u8, expected: string) -> bool #no_context {
    if c_style_strlen(mime_type) != expected.count return false;
    for i: 0..expected.count-1 {
        a := mime_type[i];
        b := expected.data[i];
        if a >= #char "A" && a <= #char "Z" a += 32;
        if b >= #char "A" && b <= #char "Z" b += 32;
        if a != b return false;
    }
    return true;
}

data_offer_source_actions :: (data: *void, self: *wl_data_offer, source_actions: u32) #c_call {
}
data_offer_action :: (data: *void, self: *wl_data_offer, dnd_action: u32) #c_call {
}

data_source_listener := wl_data_source_listener.{
    target = data_source_target,
    send = data_source_send,
    cancelled = data_source_cancelled,
    dnd_drop_performed = data_source_dnd_drop_performed,
    dnd_finished = data_source_dnd_finished,
    action = data_source_action,
};

data_source_target :: (data: *void, self: *wl_data_source, mime_type: *u8) #c_call {
}

// Another app is pasting: write the stored text to the
// pipe fd and close it. Our own get never comes through
// here (it returns the stored copy), so this cannot
// deadlock against ourselves. The fd is made nonblocking
// and each write waits in poll with an idle deadline,
// reset by progress: a reader that stops reading cannot
// freeze the pump, and a reader that went away fails the
// write with EPIPE (SIGPIPE is ignored in init_wayland),
// which is simply done.
data_source_send :: (data: *void, self: *wl_data_source, mime_type: *u8, fd: s32) #c_call {
    // push_context: seconds_since_init needs a context.
    push_context {
        if self == clipboard_source {
            flags := fcntl(fd, F_GETFL, 0);
            if flags >= 0 fcntl(fd, F_SETFL, flags | O_NONBLOCK);
            offset: s64 = 0;
            deadline := seconds_since_init() + 1.0;
            while offset < clipboard_text.count {
                written := write(fd, clipboard_text.data + offset,
                                 xx (clipboard_text.count - offset));
                if written > 0 {
                    offset += written;
                    deadline = seconds_since_init() + 1.0;
                    continue;
                }
                if written < 0 && errno() == EINTR continue;
                if written == 0 || errno() != EAGAIN break; // EPIPE: reader gone, done
                remaining_ms := cast(s64) ((deadline - seconds_since_init()) * 1000);
                if remaining_ms <= 0 break; // reader stalled: give up, close below
                poll_fd: pollfd;
                poll_fd.fd = fd;
                poll_fd.events = POLLOUT;
                if poll(*poll_fd, 1, xx remaining_ms) < 0 && errno() != EINTR break;
                // Timeout or writable: loop; the deadline
                // check above expires a stalled reader.
            }
        }
        close(fd);
    }
}

// Ownership taken by another app (or our set_selection was
// rejected): drop the source and the stored copy. Note
// the rejected case loses the text we just set -- get
// then falls back to the current offer, if any.
data_source_cancelled :: (data: *void, self: *wl_data_source) #c_call {
    // push_context: free and the generated destroy wrapper
    // are native Jai procs.
    push_context {
        if self == clipboard_source {
            clipboard_source = null;
            free(clipboard_text);
            clipboard_text = "";
            clipboard_text_set = false;
        }
        wl_data_source_destroy(self);
    }
}

data_source_dnd_drop_performed :: (data: *void, self: *wl_data_source) #c_call {
}
data_source_dnd_finished :: (data: *void, self: *wl_data_source) #c_call {
}
data_source_action :: (data: *void, self: *wl_data_source, dnd_action: u32) #c_call {
}

//
// xkbcommon FFI (mmap/poll/close come from the POSIX module)
//

XKB_KEYMAP_FORMAT_TEXT_V1 :: 1;
XKB_STATE_MODS_EFFECTIVE  :: 1 << 3;

xkb_context_new :: (flags: s32) -> *void #c_call #foreign xkbcommon;
xkb_keymap_new_from_string :: (ctx: *void, str: *u8, format: s32, flags: s32) -> *void #c_call #foreign xkbcommon;
xkb_keymap_unref :: (keymap: *void) #c_call #foreign xkbcommon;
xkb_state_new :: (keymap: *void) -> *void #c_call #foreign xkbcommon;
xkb_state_unref :: (state: *void) #c_call #foreign xkbcommon;
xkb_state_update_key :: (state: *void, key: u32, direction: s32) -> s32 #c_call #foreign xkbcommon;
xkb_state_update_mask :: (state: *void, depressed: u32, latched: u32, locked: u32, depressed_layout: u32, latched_layout: u32, locked_layout: u32) -> s32 #c_call #foreign xkbcommon;
xkb_keymap_key_repeats :: (keymap: *void, key: u32) -> s32 #c_call #foreign xkbcommon;
xkb_state_key_get_one_sym :: (state: *void, key: u32) -> u32 #c_call #foreign xkbcommon;
xkb_state_mod_name_is_active :: (state: *void, name: *u8, type: s32) -> s32 #c_call #foreign xkbcommon;
xkb_keysym_to_utf32 :: (keysym: u32) -> u32 #c_call #foreign xkbcommon;
xkb_state_key_get_utf8 :: (state: *void, key: u32, buffer: *u8, size: u64) -> s32 #c_call #foreign xkbcommon;
xkb_state_key_get_layout :: (state: *void, key: u32) -> u32 #c_call #foreign xkbcommon;
xkb_keymap_key_get_syms_by_level :: (keymap: *void, key: u32, layout: u32, level: u32, syms_out: **u32) -> s32 #c_call #foreign xkbcommon;

xkbcommon :: #library,system "libxkbcommon";

#import "Wayland";
#import "POSIX";

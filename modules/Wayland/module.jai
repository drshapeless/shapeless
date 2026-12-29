// Wayland client binding. The protocol interfaces are generated
// from the protocol XML by generate.jai; this file is the
// hand-written core that is not in any XML: the descriptor
// types, libwayland-client entry points, and fixed-point math.

wl_interface :: struct {
    name:         *u8;
    version:      s32;
    method_count: s32;
    methods:      *wl_message;
    event_count:  s32;
    events:       *wl_message;
}

wl_message :: struct {
    name:      *u8;
    signature: *u8;
    types:     **wl_interface;
}

wl_array :: struct {
    size:  u64;
    alloc: u64;
    data:  *void;
}

wl_fixed :: s32;

wl_fixed_from_int :: (i: s32) -> wl_fixed #no_context { return i << 8; }
wl_fixed_to_int   :: (f: wl_fixed) -> s32 #no_context { return f >> 8; }
wl_fixed_from_double :: (d: float64) -> wl_fixed #no_context { return cast(s32) (d * 256.0); }
wl_fixed_to_double   :: (f: wl_fixed) -> float64 #no_context { return cast(float64) f / 256.0; }

// One marshalled argument; the field used depends on the
// signature character: i u f s o n a h.
wl_argument :: struct {
    i: s32;
    #overlay (i) u: u32;
    #overlay (i) f: wl_fixed;
    #overlay (i) s: *u8;
    #overlay (i) o: *void;
    #overlay (i) n: u32;
    #overlay (i) a: *wl_array;
    #overlay (i) h: s32;
    _padding: u32;
}

WL_MARSHAL_FLAG_DESTROY :: 1;

wl_display_connect :: (name: *u8) -> *wl_display {
    if !interfaces_initialized {
        init_wayland_interfaces();
        init_xdg_shell_interfaces();
        init_text_input_unstable_v3_interfaces();
        init_cursor_shape_v1_interfaces();
        interfaces_initialized = true;
    }
    return wl_display_connect_foreign(name);
}
interfaces_initialized: bool;
wl_display_connect_foreign :: (name: *u8) -> *wl_display #c_call #foreign wayland_client "wl_display_connect";
wl_display_disconnect :: (display: *wl_display) #c_call #foreign wayland_client;
wl_display_get_fd     :: (display: *wl_display) -> s32 #c_call #foreign wayland_client;
wl_display_dispatch   :: (display: *wl_display) -> s32 #c_call #foreign wayland_client;
wl_display_dispatch_pending :: (display: *wl_display) -> s32 #c_call #foreign wayland_client;
wl_display_roundtrip  :: (display: *wl_display) -> s32 #c_call #foreign wayland_client;
wl_display_flush      :: (display: *wl_display) -> s32 #c_call #foreign wayland_client;
wl_display_prepare_read :: (display: *wl_display) -> s32 #c_call #foreign wayland_client;
wl_display_read_events  :: (display: *wl_display) -> s32 #c_call #foreign wayland_client;
wl_display_cancel_read  :: (display: *wl_display) #c_call #foreign wayland_client;
wl_display_get_error    :: (display: *wl_display) -> s32 #c_call #foreign wayland_client;

wl_proxy_marshal_array_flags :: (proxy: *void, opcode: u32, iface: *wl_interface, version: u32, flags: u32, args: *wl_argument) -> *void #c_call #foreign wayland_client;
wl_proxy_add_listener :: (proxy: *void, implementation: *void, data: *void) -> s32 #c_call #foreign wayland_client;
wl_proxy_destroy      :: (proxy: *void) #c_call #foreign wayland_client;
wl_proxy_get_version  :: (proxy: *void) -> u32 #c_call #foreign wayland_client;
wl_proxy_set_user_data :: (proxy: *void, user_data: *void) #c_call #foreign wayland_client;
wl_proxy_get_user_data :: (proxy: *void) -> *void #c_call #foreign wayland_client;

wayland_client :: #library,system "libwayland-client";

#load "wayland.jai";
#load "xdg_shell.jai";
#load "text_input.jai";
#load "cursor_shape.jai";

// cursor-shape-v1 references zwp_tablet_tool_v2 in
// get_tablet_tool_v2, which we never call; the generated
// types array still names its interface, so declare the
// opaque type and an empty interface descriptor for it.
zwp_tablet_tool_v2 :: struct {};
zwp_tablet_tool_v2_interface: wl_interface;

// Generated from /usr/share/wayland-protocols/stable/xdg-shell/xdg-shell.xml by generate.jai. Do not edit.

xdg_wm_base :: struct {};

Xdg_Wm_Base_Error :: enum u32 {
    ROLE :: 0;
    DEFUNCT_SURFACES :: 1;
    NOT_THE_TOPMOST_POPUP :: 2;
    INVALID_POPUP_PARENT :: 3;
    INVALID_SURFACE_STATE :: 4;
    INVALID_POSITIONER :: 5;
    UNRESPONSIVE :: 6;
}

XDG_WM_BASE_DESTROY :: 0;
XDG_WM_BASE_CREATE_POSITIONER :: 1;
XDG_WM_BASE_GET_XDG_SURFACE :: 2;
XDG_WM_BASE_PONG :: 3;

xdg_wm_base_methods_destroy_types := (*wl_interface).[
];
xdg_wm_base_methods_create_positioner_types := (*wl_interface).[
    *xdg_positioner_interface,
];
xdg_wm_base_methods_get_xdg_surface_types := (*wl_interface).[
    *xdg_surface_interface,
    *wl_surface_interface,
];
xdg_wm_base_methods_pong_types := (*wl_interface).[
    null,
];
xdg_wm_base_methods := wl_message.[
    .{name = "destroy".data, signature = "".data, types = xdg_wm_base_methods_destroy_types.data},
    .{name = "create_positioner".data, signature = "n".data, types = xdg_wm_base_methods_create_positioner_types.data},
    .{name = "get_xdg_surface".data, signature = "no".data, types = xdg_wm_base_methods_get_xdg_surface_types.data},
    .{name = "pong".data, signature = "u".data, types = xdg_wm_base_methods_pong_types.data},
];

xdg_wm_base_events_ping_types := (*wl_interface).[
    null,
];
xdg_wm_base_events := wl_message.[
    .{name = "ping".data, signature = "u".data, types = xdg_wm_base_events_ping_types.data},
];

xdg_wm_base_interface: wl_interface;

xdg_wm_base_destroy :: (self: *xdg_wm_base) {
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

xdg_wm_base_create_positioner :: (self: *xdg_wm_base) -> *xdg_positioner {
    args := wl_argument.[
        .{n = 0},
    ];
    return xx wl_proxy_marshal_array_flags(xx self, 1, *xdg_positioner_interface, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_wm_base_get_xdg_surface :: (self: *xdg_wm_base, surface: *wl_surface) -> *xdg_surface {
    args := wl_argument.[
        .{n = 0},
        .{o = xx surface},
    ];
    return xx wl_proxy_marshal_array_flags(xx self, 2, *xdg_surface_interface, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_wm_base_pong :: (self: *xdg_wm_base, serial: u32) {
    args := wl_argument.[
        .{u = serial},
    ];
    wl_proxy_marshal_array_flags(xx self, 3, null, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_wm_base_listener :: struct {
    ping: #type (data: *void, self: *xdg_wm_base, serial: u32) #c_call;
}

xdg_wm_base_add_listener :: (self: *xdg_wm_base, listener: *xdg_wm_base_listener, data: *void) -> s32 {
    return wl_proxy_add_listener(xx self, xx listener, data);
}

xdg_positioner :: struct {};

Xdg_Positioner_Error :: enum u32 {
    INVALID_INPUT :: 0;
}

Xdg_Positioner_Anchor :: enum u32 {
    NONE :: 0;
    TOP :: 1;
    BOTTOM :: 2;
    LEFT :: 3;
    RIGHT :: 4;
    TOP_LEFT :: 5;
    BOTTOM_LEFT :: 6;
    TOP_RIGHT :: 7;
    BOTTOM_RIGHT :: 8;
}

Xdg_Positioner_Gravity :: enum u32 {
    NONE :: 0;
    TOP :: 1;
    BOTTOM :: 2;
    LEFT :: 3;
    RIGHT :: 4;
    TOP_LEFT :: 5;
    BOTTOM_LEFT :: 6;
    TOP_RIGHT :: 7;
    BOTTOM_RIGHT :: 8;
}

Xdg_Positioner_Constraint_Adjustment :: enum_flags u32 {
    NONE :: 0;
    SLIDE_X :: 1;
    SLIDE_Y :: 2;
    FLIP_X :: 4;
    FLIP_Y :: 8;
    RESIZE_X :: 16;
    RESIZE_Y :: 32;
}

XDG_POSITIONER_DESTROY :: 0;
XDG_POSITIONER_SET_SIZE :: 1;
XDG_POSITIONER_SET_ANCHOR_RECT :: 2;
XDG_POSITIONER_SET_ANCHOR :: 3;
XDG_POSITIONER_SET_GRAVITY :: 4;
XDG_POSITIONER_SET_CONSTRAINT_ADJUSTMENT :: 5;
XDG_POSITIONER_SET_OFFSET :: 6;
XDG_POSITIONER_SET_REACTIVE :: 7;
XDG_POSITIONER_SET_PARENT_SIZE :: 8;
XDG_POSITIONER_SET_PARENT_CONFIGURE :: 9;

xdg_positioner_methods_destroy_types := (*wl_interface).[
];
xdg_positioner_methods_set_size_types := (*wl_interface).[
    null,
    null,
];
xdg_positioner_methods_set_anchor_rect_types := (*wl_interface).[
    null,
    null,
    null,
    null,
];
xdg_positioner_methods_set_anchor_types := (*wl_interface).[
    null,
];
xdg_positioner_methods_set_gravity_types := (*wl_interface).[
    null,
];
xdg_positioner_methods_set_constraint_adjustment_types := (*wl_interface).[
    null,
];
xdg_positioner_methods_set_offset_types := (*wl_interface).[
    null,
    null,
];
xdg_positioner_methods_set_reactive_types := (*wl_interface).[
];
xdg_positioner_methods_set_parent_size_types := (*wl_interface).[
    null,
    null,
];
xdg_positioner_methods_set_parent_configure_types := (*wl_interface).[
    null,
];
xdg_positioner_methods := wl_message.[
    .{name = "destroy".data, signature = "".data, types = xdg_positioner_methods_destroy_types.data},
    .{name = "set_size".data, signature = "ii".data, types = xdg_positioner_methods_set_size_types.data},
    .{name = "set_anchor_rect".data, signature = "iiii".data, types = xdg_positioner_methods_set_anchor_rect_types.data},
    .{name = "set_anchor".data, signature = "u".data, types = xdg_positioner_methods_set_anchor_types.data},
    .{name = "set_gravity".data, signature = "u".data, types = xdg_positioner_methods_set_gravity_types.data},
    .{name = "set_constraint_adjustment".data, signature = "u".data, types = xdg_positioner_methods_set_constraint_adjustment_types.data},
    .{name = "set_offset".data, signature = "ii".data, types = xdg_positioner_methods_set_offset_types.data},
    .{name = "set_reactive".data, signature = "3".data, types = xdg_positioner_methods_set_reactive_types.data},
    .{name = "set_parent_size".data, signature = "3ii".data, types = xdg_positioner_methods_set_parent_size_types.data},
    .{name = "set_parent_configure".data, signature = "3u".data, types = xdg_positioner_methods_set_parent_configure_types.data},
];

xdg_positioner_interface: wl_interface;

xdg_positioner_destroy :: (self: *xdg_positioner) {
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

xdg_positioner_set_size :: (self: *xdg_positioner, width: s32, height: s32) {
    args := wl_argument.[
        .{i = width},
        .{i = height},
    ];
    wl_proxy_marshal_array_flags(xx self, 1, null, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_positioner_set_anchor_rect :: (self: *xdg_positioner, x: s32, y: s32, width: s32, height: s32) {
    args := wl_argument.[
        .{i = x},
        .{i = y},
        .{i = width},
        .{i = height},
    ];
    wl_proxy_marshal_array_flags(xx self, 2, null, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_positioner_set_anchor :: (self: *xdg_positioner, anchor: u32) {
    args := wl_argument.[
        .{u = anchor},
    ];
    wl_proxy_marshal_array_flags(xx self, 3, null, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_positioner_set_gravity :: (self: *xdg_positioner, gravity: u32) {
    args := wl_argument.[
        .{u = gravity},
    ];
    wl_proxy_marshal_array_flags(xx self, 4, null, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_positioner_set_constraint_adjustment :: (self: *xdg_positioner, constraint_adjustment: u32) {
    args := wl_argument.[
        .{u = constraint_adjustment},
    ];
    wl_proxy_marshal_array_flags(xx self, 5, null, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_positioner_set_offset :: (self: *xdg_positioner, x: s32, y: s32) {
    args := wl_argument.[
        .{i = x},
        .{i = y},
    ];
    wl_proxy_marshal_array_flags(xx self, 6, null, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_positioner_set_reactive :: (self: *xdg_positioner) {
    wl_proxy_marshal_array_flags(xx self, 7, null, wl_proxy_get_version(xx self), 0, null);
}

xdg_positioner_set_parent_size :: (self: *xdg_positioner, parent_width: s32, parent_height: s32) {
    args := wl_argument.[
        .{i = parent_width},
        .{i = parent_height},
    ];
    wl_proxy_marshal_array_flags(xx self, 8, null, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_positioner_set_parent_configure :: (self: *xdg_positioner, serial: u32) {
    args := wl_argument.[
        .{u = serial},
    ];
    wl_proxy_marshal_array_flags(xx self, 9, null, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_surface :: struct {};

Xdg_Surface_Error :: enum u32 {
    NOT_CONSTRUCTED :: 1;
    ALREADY_CONSTRUCTED :: 2;
    UNCONFIGURED_BUFFER :: 3;
    INVALID_SERIAL :: 4;
    INVALID_SIZE :: 5;
    DEFUNCT_ROLE_OBJECT :: 6;
}

XDG_SURFACE_DESTROY :: 0;
XDG_SURFACE_GET_TOPLEVEL :: 1;
XDG_SURFACE_GET_POPUP :: 2;
XDG_SURFACE_SET_WINDOW_GEOMETRY :: 3;
XDG_SURFACE_ACK_CONFIGURE :: 4;

xdg_surface_methods_destroy_types := (*wl_interface).[
];
xdg_surface_methods_get_toplevel_types := (*wl_interface).[
    *xdg_toplevel_interface,
];
xdg_surface_methods_get_popup_types := (*wl_interface).[
    *xdg_popup_interface,
    *xdg_surface_interface,
    *xdg_positioner_interface,
];
xdg_surface_methods_set_window_geometry_types := (*wl_interface).[
    null,
    null,
    null,
    null,
];
xdg_surface_methods_ack_configure_types := (*wl_interface).[
    null,
];
xdg_surface_methods := wl_message.[
    .{name = "destroy".data, signature = "".data, types = xdg_surface_methods_destroy_types.data},
    .{name = "get_toplevel".data, signature = "n".data, types = xdg_surface_methods_get_toplevel_types.data},
    .{name = "get_popup".data, signature = "n?oo".data, types = xdg_surface_methods_get_popup_types.data},
    .{name = "set_window_geometry".data, signature = "iiii".data, types = xdg_surface_methods_set_window_geometry_types.data},
    .{name = "ack_configure".data, signature = "u".data, types = xdg_surface_methods_ack_configure_types.data},
];

xdg_surface_events_configure_types := (*wl_interface).[
    null,
];
xdg_surface_events := wl_message.[
    .{name = "configure".data, signature = "u".data, types = xdg_surface_events_configure_types.data},
];

xdg_surface_interface: wl_interface;

xdg_surface_destroy :: (self: *xdg_surface) {
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

xdg_surface_get_toplevel :: (self: *xdg_surface) -> *xdg_toplevel {
    args := wl_argument.[
        .{n = 0},
    ];
    return xx wl_proxy_marshal_array_flags(xx self, 1, *xdg_toplevel_interface, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_surface_get_popup :: (self: *xdg_surface, parent: *xdg_surface, positioner: *xdg_positioner) -> *xdg_popup {
    args := wl_argument.[
        .{n = 0},
        .{o = xx parent},
        .{o = xx positioner},
    ];
    return xx wl_proxy_marshal_array_flags(xx self, 2, *xdg_popup_interface, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_surface_set_window_geometry :: (self: *xdg_surface, x: s32, y: s32, width: s32, height: s32) {
    args := wl_argument.[
        .{i = x},
        .{i = y},
        .{i = width},
        .{i = height},
    ];
    wl_proxy_marshal_array_flags(xx self, 3, null, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_surface_ack_configure :: (self: *xdg_surface, serial: u32) {
    args := wl_argument.[
        .{u = serial},
    ];
    wl_proxy_marshal_array_flags(xx self, 4, null, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_surface_listener :: struct {
    configure: #type (data: *void, self: *xdg_surface, serial: u32) #c_call;
}

xdg_surface_add_listener :: (self: *xdg_surface, listener: *xdg_surface_listener, data: *void) -> s32 {
    return wl_proxy_add_listener(xx self, xx listener, data);
}

xdg_toplevel :: struct {};

Xdg_Toplevel_Error :: enum u32 {
    INVALID_RESIZE_EDGE :: 0;
    INVALID_PARENT :: 1;
    INVALID_SIZE :: 2;
}

Xdg_Toplevel_Resize_Edge :: enum u32 {
    NONE :: 0;
    TOP :: 1;
    BOTTOM :: 2;
    LEFT :: 4;
    TOP_LEFT :: 5;
    BOTTOM_LEFT :: 6;
    RIGHT :: 8;
    TOP_RIGHT :: 9;
    BOTTOM_RIGHT :: 10;
}

Xdg_Toplevel_State :: enum u32 {
    MAXIMIZED :: 1;
    FULLSCREEN :: 2;
    RESIZING :: 3;
    ACTIVATED :: 4;
    TILED_LEFT :: 5;
    TILED_RIGHT :: 6;
    TILED_TOP :: 7;
    TILED_BOTTOM :: 8;
    SUSPENDED :: 9;
    CONSTRAINED_LEFT :: 10;
    CONSTRAINED_RIGHT :: 11;
    CONSTRAINED_TOP :: 12;
    CONSTRAINED_BOTTOM :: 13;
}

Xdg_Toplevel_Wm_Capabilities :: enum u32 {
    WINDOW_MENU :: 1;
    MAXIMIZE :: 2;
    FULLSCREEN :: 3;
    MINIMIZE :: 4;
}

XDG_TOPLEVEL_DESTROY :: 0;
XDG_TOPLEVEL_SET_PARENT :: 1;
XDG_TOPLEVEL_SET_TITLE :: 2;
XDG_TOPLEVEL_SET_APP_ID :: 3;
XDG_TOPLEVEL_SHOW_WINDOW_MENU :: 4;
XDG_TOPLEVEL_MOVE :: 5;
XDG_TOPLEVEL_RESIZE :: 6;
XDG_TOPLEVEL_SET_MAX_SIZE :: 7;
XDG_TOPLEVEL_SET_MIN_SIZE :: 8;
XDG_TOPLEVEL_SET_MAXIMIZED :: 9;
XDG_TOPLEVEL_UNSET_MAXIMIZED :: 10;
XDG_TOPLEVEL_SET_FULLSCREEN :: 11;
XDG_TOPLEVEL_UNSET_FULLSCREEN :: 12;
XDG_TOPLEVEL_SET_MINIMIZED :: 13;

xdg_toplevel_methods_destroy_types := (*wl_interface).[
];
xdg_toplevel_methods_set_parent_types := (*wl_interface).[
    *xdg_toplevel_interface,
];
xdg_toplevel_methods_set_title_types := (*wl_interface).[
    null,
];
xdg_toplevel_methods_set_app_id_types := (*wl_interface).[
    null,
];
xdg_toplevel_methods_show_window_menu_types := (*wl_interface).[
    *wl_seat_interface,
    null,
    null,
    null,
];
xdg_toplevel_methods_move_types := (*wl_interface).[
    *wl_seat_interface,
    null,
];
xdg_toplevel_methods_resize_types := (*wl_interface).[
    *wl_seat_interface,
    null,
    null,
];
xdg_toplevel_methods_set_max_size_types := (*wl_interface).[
    null,
    null,
];
xdg_toplevel_methods_set_min_size_types := (*wl_interface).[
    null,
    null,
];
xdg_toplevel_methods_set_maximized_types := (*wl_interface).[
];
xdg_toplevel_methods_unset_maximized_types := (*wl_interface).[
];
xdg_toplevel_methods_set_fullscreen_types := (*wl_interface).[
    *wl_output_interface,
];
xdg_toplevel_methods_unset_fullscreen_types := (*wl_interface).[
];
xdg_toplevel_methods_set_minimized_types := (*wl_interface).[
];
xdg_toplevel_methods := wl_message.[
    .{name = "destroy".data, signature = "".data, types = xdg_toplevel_methods_destroy_types.data},
    .{name = "set_parent".data, signature = "?o".data, types = xdg_toplevel_methods_set_parent_types.data},
    .{name = "set_title".data, signature = "s".data, types = xdg_toplevel_methods_set_title_types.data},
    .{name = "set_app_id".data, signature = "s".data, types = xdg_toplevel_methods_set_app_id_types.data},
    .{name = "show_window_menu".data, signature = "ouii".data, types = xdg_toplevel_methods_show_window_menu_types.data},
    .{name = "move".data, signature = "ou".data, types = xdg_toplevel_methods_move_types.data},
    .{name = "resize".data, signature = "ouu".data, types = xdg_toplevel_methods_resize_types.data},
    .{name = "set_max_size".data, signature = "ii".data, types = xdg_toplevel_methods_set_max_size_types.data},
    .{name = "set_min_size".data, signature = "ii".data, types = xdg_toplevel_methods_set_min_size_types.data},
    .{name = "set_maximized".data, signature = "".data, types = xdg_toplevel_methods_set_maximized_types.data},
    .{name = "unset_maximized".data, signature = "".data, types = xdg_toplevel_methods_unset_maximized_types.data},
    .{name = "set_fullscreen".data, signature = "?o".data, types = xdg_toplevel_methods_set_fullscreen_types.data},
    .{name = "unset_fullscreen".data, signature = "".data, types = xdg_toplevel_methods_unset_fullscreen_types.data},
    .{name = "set_minimized".data, signature = "".data, types = xdg_toplevel_methods_set_minimized_types.data},
];

xdg_toplevel_events_configure_types := (*wl_interface).[
    null,
    null,
    null,
];
xdg_toplevel_events_close_types := (*wl_interface).[
];
xdg_toplevel_events_configure_bounds_types := (*wl_interface).[
    null,
    null,
];
xdg_toplevel_events_wm_capabilities_types := (*wl_interface).[
    null,
];
xdg_toplevel_events := wl_message.[
    .{name = "configure".data, signature = "iia".data, types = xdg_toplevel_events_configure_types.data},
    .{name = "close".data, signature = "".data, types = xdg_toplevel_events_close_types.data},
    .{name = "configure_bounds".data, signature = "4ii".data, types = xdg_toplevel_events_configure_bounds_types.data},
    .{name = "wm_capabilities".data, signature = "5a".data, types = xdg_toplevel_events_wm_capabilities_types.data},
];

xdg_toplevel_interface: wl_interface;

xdg_toplevel_destroy :: (self: *xdg_toplevel) {
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

xdg_toplevel_set_parent :: (self: *xdg_toplevel, parent: *xdg_toplevel) {
    args := wl_argument.[
        .{o = xx parent},
    ];
    wl_proxy_marshal_array_flags(xx self, 1, null, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_toplevel_set_title :: (self: *xdg_toplevel, title: *u8) {
    args := wl_argument.[
        .{s = title},
    ];
    wl_proxy_marshal_array_flags(xx self, 2, null, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_toplevel_set_app_id :: (self: *xdg_toplevel, app_id: *u8) {
    args := wl_argument.[
        .{s = app_id},
    ];
    wl_proxy_marshal_array_flags(xx self, 3, null, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_toplevel_show_window_menu :: (self: *xdg_toplevel, seat: *wl_seat, serial: u32, x: s32, y: s32) {
    args := wl_argument.[
        .{o = xx seat},
        .{u = serial},
        .{i = x},
        .{i = y},
    ];
    wl_proxy_marshal_array_flags(xx self, 4, null, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_toplevel_move :: (self: *xdg_toplevel, seat: *wl_seat, serial: u32) {
    args := wl_argument.[
        .{o = xx seat},
        .{u = serial},
    ];
    wl_proxy_marshal_array_flags(xx self, 5, null, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_toplevel_resize :: (self: *xdg_toplevel, seat: *wl_seat, serial: u32, edges: u32) {
    args := wl_argument.[
        .{o = xx seat},
        .{u = serial},
        .{u = edges},
    ];
    wl_proxy_marshal_array_flags(xx self, 6, null, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_toplevel_set_max_size :: (self: *xdg_toplevel, width: s32, height: s32) {
    args := wl_argument.[
        .{i = width},
        .{i = height},
    ];
    wl_proxy_marshal_array_flags(xx self, 7, null, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_toplevel_set_min_size :: (self: *xdg_toplevel, width: s32, height: s32) {
    args := wl_argument.[
        .{i = width},
        .{i = height},
    ];
    wl_proxy_marshal_array_flags(xx self, 8, null, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_toplevel_set_maximized :: (self: *xdg_toplevel) {
    wl_proxy_marshal_array_flags(xx self, 9, null, wl_proxy_get_version(xx self), 0, null);
}

xdg_toplevel_unset_maximized :: (self: *xdg_toplevel) {
    wl_proxy_marshal_array_flags(xx self, 10, null, wl_proxy_get_version(xx self), 0, null);
}

xdg_toplevel_set_fullscreen :: (self: *xdg_toplevel, output: *wl_output) {
    args := wl_argument.[
        .{o = xx output},
    ];
    wl_proxy_marshal_array_flags(xx self, 11, null, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_toplevel_unset_fullscreen :: (self: *xdg_toplevel) {
    wl_proxy_marshal_array_flags(xx self, 12, null, wl_proxy_get_version(xx self), 0, null);
}

xdg_toplevel_set_minimized :: (self: *xdg_toplevel) {
    wl_proxy_marshal_array_flags(xx self, 13, null, wl_proxy_get_version(xx self), 0, null);
}

xdg_toplevel_listener :: struct {
    configure: #type (data: *void, self: *xdg_toplevel, width: s32, height: s32, states: *wl_array) #c_call;
    close: #type (data: *void, self: *xdg_toplevel) #c_call;
    configure_bounds: #type (data: *void, self: *xdg_toplevel, width: s32, height: s32) #c_call;
    wm_capabilities: #type (data: *void, self: *xdg_toplevel, capabilities: *wl_array) #c_call;
}

xdg_toplevel_add_listener :: (self: *xdg_toplevel, listener: *xdg_toplevel_listener, data: *void) -> s32 {
    return wl_proxy_add_listener(xx self, xx listener, data);
}

xdg_popup :: struct {};

Xdg_Popup_Error :: enum u32 {
    INVALID_GRAB :: 0;
}

XDG_POPUP_DESTROY :: 0;
XDG_POPUP_GRAB :: 1;
XDG_POPUP_REPOSITION :: 2;

xdg_popup_methods_destroy_types := (*wl_interface).[
];
xdg_popup_methods_grab_types := (*wl_interface).[
    *wl_seat_interface,
    null,
];
xdg_popup_methods_reposition_types := (*wl_interface).[
    *xdg_positioner_interface,
    null,
];
xdg_popup_methods := wl_message.[
    .{name = "destroy".data, signature = "".data, types = xdg_popup_methods_destroy_types.data},
    .{name = "grab".data, signature = "ou".data, types = xdg_popup_methods_grab_types.data},
    .{name = "reposition".data, signature = "3ou".data, types = xdg_popup_methods_reposition_types.data},
];

xdg_popup_events_configure_types := (*wl_interface).[
    null,
    null,
    null,
    null,
];
xdg_popup_events_popup_done_types := (*wl_interface).[
];
xdg_popup_events_repositioned_types := (*wl_interface).[
    null,
];
xdg_popup_events := wl_message.[
    .{name = "configure".data, signature = "iiii".data, types = xdg_popup_events_configure_types.data},
    .{name = "popup_done".data, signature = "".data, types = xdg_popup_events_popup_done_types.data},
    .{name = "repositioned".data, signature = "3u".data, types = xdg_popup_events_repositioned_types.data},
];

xdg_popup_interface: wl_interface;

xdg_popup_destroy :: (self: *xdg_popup) {
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

xdg_popup_grab :: (self: *xdg_popup, seat: *wl_seat, serial: u32) {
    args := wl_argument.[
        .{o = xx seat},
        .{u = serial},
    ];
    wl_proxy_marshal_array_flags(xx self, 1, null, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_popup_reposition :: (self: *xdg_popup, positioner: *xdg_positioner, token: u32) {
    args := wl_argument.[
        .{o = xx positioner},
        .{u = token},
    ];
    wl_proxy_marshal_array_flags(xx self, 2, null, wl_proxy_get_version(xx self), 0, args.data);
}

xdg_popup_listener :: struct {
    configure: #type (data: *void, self: *xdg_popup, x: s32, y: s32, width: s32, height: s32) #c_call;
    popup_done: #type (data: *void, self: *xdg_popup) #c_call;
    repositioned: #type (data: *void, self: *xdg_popup, token: u32) #c_call;
}

xdg_popup_add_listener :: (self: *xdg_popup, listener: *xdg_popup_listener, data: *void) -> s32 {
    return wl_proxy_add_listener(xx self, xx listener, data);
}

init_xdg_shell_interfaces :: () {
    xdg_wm_base_interface = .{
        name = "xdg_wm_base".data,
        version = 7,
        method_count = 4,
        methods = xdg_wm_base_methods.data,
        event_count = 1,
        events = xdg_wm_base_events.data,
    };
    xdg_positioner_interface = .{
        name = "xdg_positioner".data,
        version = 7,
        method_count = 10,
        methods = xdg_positioner_methods.data,
        event_count = 0,
    };
    xdg_surface_interface = .{
        name = "xdg_surface".data,
        version = 7,
        method_count = 5,
        methods = xdg_surface_methods.data,
        event_count = 1,
        events = xdg_surface_events.data,
    };
    xdg_toplevel_interface = .{
        name = "xdg_toplevel".data,
        version = 7,
        method_count = 14,
        methods = xdg_toplevel_methods.data,
        event_count = 4,
        events = xdg_toplevel_events.data,
    };
    xdg_popup_interface = .{
        name = "xdg_popup".data,
        version = 7,
        method_count = 3,
        methods = xdg_popup_methods.data,
        event_count = 3,
        events = xdg_popup_events.data,
    };
}

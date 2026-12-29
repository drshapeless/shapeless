// Generated from /usr/share/wayland-protocols/staging/cursor-shape/cursor-shape-v1.xml by generate.jai. Do not edit.

wp_cursor_shape_manager_v1 :: struct {};

WP_CURSOR_SHAPE_MANAGER_V1_DESTROY :: 0;
WP_CURSOR_SHAPE_MANAGER_V1_GET_POINTER :: 1;
WP_CURSOR_SHAPE_MANAGER_V1_GET_TABLET_TOOL_V2 :: 2;

wp_cursor_shape_manager_v1_methods_destroy_types := (*wl_interface).[
];
wp_cursor_shape_manager_v1_methods_get_pointer_types := (*wl_interface).[
    *wp_cursor_shape_device_v1_interface,
    *wl_pointer_interface,
];
wp_cursor_shape_manager_v1_methods_get_tablet_tool_v2_types := (*wl_interface).[
    *wp_cursor_shape_device_v1_interface,
    *zwp_tablet_tool_v2_interface,
];
wp_cursor_shape_manager_v1_methods := wl_message.[
    .{name = "destroy".data, signature = "".data, types = wp_cursor_shape_manager_v1_methods_destroy_types.data},
    .{name = "get_pointer".data, signature = "no".data, types = wp_cursor_shape_manager_v1_methods_get_pointer_types.data},
    .{name = "get_tablet_tool_v2".data, signature = "no".data, types = wp_cursor_shape_manager_v1_methods_get_tablet_tool_v2_types.data},
];

wp_cursor_shape_manager_v1_interface: wl_interface;

wp_cursor_shape_manager_v1_destroy :: (self: *wp_cursor_shape_manager_v1) {
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

wp_cursor_shape_manager_v1_get_pointer :: (self: *wp_cursor_shape_manager_v1, pointer: *wl_pointer) -> *wp_cursor_shape_device_v1 {
    args := wl_argument.[
        .{n = 0},
        .{o = xx pointer},
    ];
    return xx wl_proxy_marshal_array_flags(xx self, 1, *wp_cursor_shape_device_v1_interface, wl_proxy_get_version(xx self), 0, args.data);
}

wp_cursor_shape_manager_v1_get_tablet_tool_v2 :: (self: *wp_cursor_shape_manager_v1, tablet_tool: *zwp_tablet_tool_v2) -> *wp_cursor_shape_device_v1 {
    args := wl_argument.[
        .{n = 0},
        .{o = xx tablet_tool},
    ];
    return xx wl_proxy_marshal_array_flags(xx self, 2, *wp_cursor_shape_device_v1_interface, wl_proxy_get_version(xx self), 0, args.data);
}

wp_cursor_shape_device_v1 :: struct {};

Wp_Cursor_Shape_Device_V1_Shape :: enum u32 {
    DEFAULT :: 1;
    CONTEXT_MENU :: 2;
    HELP :: 3;
    POINTER :: 4;
    PROGRESS :: 5;
    WAIT :: 6;
    CELL :: 7;
    CROSSHAIR :: 8;
    TEXT :: 9;
    VERTICAL_TEXT :: 10;
    ALIAS :: 11;
    COPY :: 12;
    MOVE :: 13;
    NO_DROP :: 14;
    NOT_ALLOWED :: 15;
    GRAB :: 16;
    GRABBING :: 17;
    E_RESIZE :: 18;
    N_RESIZE :: 19;
    NE_RESIZE :: 20;
    NW_RESIZE :: 21;
    S_RESIZE :: 22;
    SE_RESIZE :: 23;
    SW_RESIZE :: 24;
    W_RESIZE :: 25;
    EW_RESIZE :: 26;
    NS_RESIZE :: 27;
    NESW_RESIZE :: 28;
    NWSE_RESIZE :: 29;
    COL_RESIZE :: 30;
    ROW_RESIZE :: 31;
    ALL_SCROLL :: 32;
    ZOOM_IN :: 33;
    ZOOM_OUT :: 34;
}

WP_CURSOR_SHAPE_DEVICE_V1_DESTROY :: 0;
WP_CURSOR_SHAPE_DEVICE_V1_SET_SHAPE :: 1;

wp_cursor_shape_device_v1_methods_destroy_types := (*wl_interface).[
];
wp_cursor_shape_device_v1_methods_set_shape_types := (*wl_interface).[
    null,
    null,
];
wp_cursor_shape_device_v1_methods := wl_message.[
    .{name = "destroy".data, signature = "".data, types = wp_cursor_shape_device_v1_methods_destroy_types.data},
    .{name = "set_shape".data, signature = "uu".data, types = wp_cursor_shape_device_v1_methods_set_shape_types.data},
];

wp_cursor_shape_device_v1_interface: wl_interface;

wp_cursor_shape_device_v1_destroy :: (self: *wp_cursor_shape_device_v1) {
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

wp_cursor_shape_device_v1_set_shape :: (self: *wp_cursor_shape_device_v1, serial: u32, shape: u32) {
    args := wl_argument.[
        .{u = serial},
        .{u = shape},
    ];
    wl_proxy_marshal_array_flags(xx self, 1, null, wl_proxy_get_version(xx self), 0, args.data);
}

init_cursor_shape_v1_interfaces :: () {
    wp_cursor_shape_manager_v1_interface = .{
        name = "wp_cursor_shape_manager_v1".data,
        version = 1,
        method_count = 3,
        methods = wp_cursor_shape_manager_v1_methods.data,
        event_count = 0,
    };
    wp_cursor_shape_device_v1_interface = .{
        name = "wp_cursor_shape_device_v1".data,
        version = 1,
        method_count = 2,
        methods = wp_cursor_shape_device_v1_methods.data,
        event_count = 0,
    };
}

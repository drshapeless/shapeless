// Generated from /usr/share/wayland-protocols/unstable/text-input/text-input-unstable-v3.xml by generate.jai. Do not edit.

zwp_text_input_v3 :: struct {};

Zwp_Text_Input_V3_Change_Cause :: enum u32 {
    INPUT_METHOD :: 0;
    OTHER :: 1;
}

Zwp_Text_Input_V3_Content_Hint :: enum_flags u32 {
    NONE :: 0x0;
    COMPLETION :: 0x1;
    SPELLCHECK :: 0x2;
    AUTO_CAPITALIZATION :: 0x4;
    LOWERCASE :: 0x8;
    UPPERCASE :: 0x10;
    TITLECASE :: 0x20;
    HIDDEN_TEXT :: 0x40;
    SENSITIVE_DATA :: 0x80;
    LATIN :: 0x100;
    MULTILINE :: 0x200;
}

Zwp_Text_Input_V3_Content_Purpose :: enum u32 {
    NORMAL :: 0;
    ALPHA :: 1;
    DIGITS :: 2;
    NUMBER :: 3;
    PHONE :: 4;
    URL :: 5;
    EMAIL :: 6;
    NAME :: 7;
    PASSWORD :: 8;
    PIN :: 9;
    DATE :: 10;
    TIME :: 11;
    DATETIME :: 12;
    TERMINAL :: 13;
}

ZWP_TEXT_INPUT_V3_DESTROY :: 0;
ZWP_TEXT_INPUT_V3_ENABLE :: 1;
ZWP_TEXT_INPUT_V3_DISABLE :: 2;
ZWP_TEXT_INPUT_V3_SET_SURROUNDING_TEXT :: 3;
ZWP_TEXT_INPUT_V3_SET_TEXT_CHANGE_CAUSE :: 4;
ZWP_TEXT_INPUT_V3_SET_CONTENT_TYPE :: 5;
ZWP_TEXT_INPUT_V3_SET_CURSOR_RECTANGLE :: 6;
ZWP_TEXT_INPUT_V3_COMMIT :: 7;

zwp_text_input_v3_methods_destroy_types := (*wl_interface).[
];
zwp_text_input_v3_methods_enable_types := (*wl_interface).[
];
zwp_text_input_v3_methods_disable_types := (*wl_interface).[
];
zwp_text_input_v3_methods_set_surrounding_text_types := (*wl_interface).[
    null,
    null,
    null,
];
zwp_text_input_v3_methods_set_text_change_cause_types := (*wl_interface).[
    null,
];
zwp_text_input_v3_methods_set_content_type_types := (*wl_interface).[
    null,
    null,
];
zwp_text_input_v3_methods_set_cursor_rectangle_types := (*wl_interface).[
    null,
    null,
    null,
    null,
];
zwp_text_input_v3_methods_commit_types := (*wl_interface).[
];
zwp_text_input_v3_methods := wl_message.[
    .{name = "destroy".data, signature = "".data, types = zwp_text_input_v3_methods_destroy_types.data},
    .{name = "enable".data, signature = "".data, types = zwp_text_input_v3_methods_enable_types.data},
    .{name = "disable".data, signature = "".data, types = zwp_text_input_v3_methods_disable_types.data},
    .{name = "set_surrounding_text".data, signature = "sii".data, types = zwp_text_input_v3_methods_set_surrounding_text_types.data},
    .{name = "set_text_change_cause".data, signature = "u".data, types = zwp_text_input_v3_methods_set_text_change_cause_types.data},
    .{name = "set_content_type".data, signature = "uu".data, types = zwp_text_input_v3_methods_set_content_type_types.data},
    .{name = "set_cursor_rectangle".data, signature = "iiii".data, types = zwp_text_input_v3_methods_set_cursor_rectangle_types.data},
    .{name = "commit".data, signature = "".data, types = zwp_text_input_v3_methods_commit_types.data},
];

zwp_text_input_v3_events_enter_types := (*wl_interface).[
    *wl_surface_interface,
];
zwp_text_input_v3_events_leave_types := (*wl_interface).[
    *wl_surface_interface,
];
zwp_text_input_v3_events_preedit_string_types := (*wl_interface).[
    null,
    null,
    null,
];
zwp_text_input_v3_events_commit_string_types := (*wl_interface).[
    null,
];
zwp_text_input_v3_events_delete_surrounding_text_types := (*wl_interface).[
    null,
    null,
];
zwp_text_input_v3_events_done_types := (*wl_interface).[
    null,
];
zwp_text_input_v3_events := wl_message.[
    .{name = "enter".data, signature = "o".data, types = zwp_text_input_v3_events_enter_types.data},
    .{name = "leave".data, signature = "o".data, types = zwp_text_input_v3_events_leave_types.data},
    .{name = "preedit_string".data, signature = "?sii".data, types = zwp_text_input_v3_events_preedit_string_types.data},
    .{name = "commit_string".data, signature = "?s".data, types = zwp_text_input_v3_events_commit_string_types.data},
    .{name = "delete_surrounding_text".data, signature = "uu".data, types = zwp_text_input_v3_events_delete_surrounding_text_types.data},
    .{name = "done".data, signature = "u".data, types = zwp_text_input_v3_events_done_types.data},
];

zwp_text_input_v3_interface: wl_interface;

zwp_text_input_v3_destroy :: (self: *zwp_text_input_v3) {
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

zwp_text_input_v3_enable :: (self: *zwp_text_input_v3) {
    wl_proxy_marshal_array_flags(xx self, 1, null, wl_proxy_get_version(xx self), 0, null);
}

zwp_text_input_v3_disable :: (self: *zwp_text_input_v3) {
    wl_proxy_marshal_array_flags(xx self, 2, null, wl_proxy_get_version(xx self), 0, null);
}

zwp_text_input_v3_set_surrounding_text :: (self: *zwp_text_input_v3, text: *u8, cursor: s32, anchor: s32) {
    args := wl_argument.[
        .{s = text},
        .{i = cursor},
        .{i = anchor},
    ];
    wl_proxy_marshal_array_flags(xx self, 3, null, wl_proxy_get_version(xx self), 0, args.data);
}

zwp_text_input_v3_set_text_change_cause :: (self: *zwp_text_input_v3, cause: u32) {
    args := wl_argument.[
        .{u = cause},
    ];
    wl_proxy_marshal_array_flags(xx self, 4, null, wl_proxy_get_version(xx self), 0, args.data);
}

zwp_text_input_v3_set_content_type :: (self: *zwp_text_input_v3, hint: u32, purpose: u32) {
    args := wl_argument.[
        .{u = hint},
        .{u = purpose},
    ];
    wl_proxy_marshal_array_flags(xx self, 5, null, wl_proxy_get_version(xx self), 0, args.data);
}

zwp_text_input_v3_set_cursor_rectangle :: (self: *zwp_text_input_v3, x: s32, y: s32, width: s32, height: s32) {
    args := wl_argument.[
        .{i = x},
        .{i = y},
        .{i = width},
        .{i = height},
    ];
    wl_proxy_marshal_array_flags(xx self, 6, null, wl_proxy_get_version(xx self), 0, args.data);
}

zwp_text_input_v3_commit :: (self: *zwp_text_input_v3) {
    wl_proxy_marshal_array_flags(xx self, 7, null, wl_proxy_get_version(xx self), 0, null);
}

zwp_text_input_v3_listener :: struct {
    enter: #type (data: *void, self: *zwp_text_input_v3, surface: *wl_surface) #c_call;
    leave: #type (data: *void, self: *zwp_text_input_v3, surface: *wl_surface) #c_call;
    preedit_string: #type (data: *void, self: *zwp_text_input_v3, text: *u8, cursor_begin: s32, cursor_end: s32) #c_call;
    commit_string: #type (data: *void, self: *zwp_text_input_v3, text: *u8) #c_call;
    delete_surrounding_text: #type (data: *void, self: *zwp_text_input_v3, before_length: u32, after_length: u32) #c_call;
    done: #type (data: *void, self: *zwp_text_input_v3, serial: u32) #c_call;
}

zwp_text_input_v3_add_listener :: (self: *zwp_text_input_v3, listener: *zwp_text_input_v3_listener, data: *void) -> s32 {
    return wl_proxy_add_listener(xx self, xx listener, data);
}

zwp_text_input_manager_v3 :: struct {};

ZWP_TEXT_INPUT_MANAGER_V3_DESTROY :: 0;
ZWP_TEXT_INPUT_MANAGER_V3_GET_TEXT_INPUT :: 1;

zwp_text_input_manager_v3_methods_destroy_types := (*wl_interface).[
];
zwp_text_input_manager_v3_methods_get_text_input_types := (*wl_interface).[
    *zwp_text_input_v3_interface,
    *wl_seat_interface,
];
zwp_text_input_manager_v3_methods := wl_message.[
    .{name = "destroy".data, signature = "".data, types = zwp_text_input_manager_v3_methods_destroy_types.data},
    .{name = "get_text_input".data, signature = "no".data, types = zwp_text_input_manager_v3_methods_get_text_input_types.data},
];

zwp_text_input_manager_v3_interface: wl_interface;

zwp_text_input_manager_v3_destroy :: (self: *zwp_text_input_manager_v3) {
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

zwp_text_input_manager_v3_get_text_input :: (self: *zwp_text_input_manager_v3, seat: *wl_seat) -> *zwp_text_input_v3 {
    args := wl_argument.[
        .{n = 0},
        .{o = xx seat},
    ];
    return xx wl_proxy_marshal_array_flags(xx self, 1, *zwp_text_input_v3_interface, wl_proxy_get_version(xx self), 0, args.data);
}

init_text_input_unstable_v3_interfaces :: () {
    zwp_text_input_v3_interface = .{
        name = "zwp_text_input_v3".data,
        version = 1,
        method_count = 8,
        methods = zwp_text_input_v3_methods.data,
        event_count = 6,
        events = zwp_text_input_v3_events.data,
    };
    zwp_text_input_manager_v3_interface = .{
        name = "zwp_text_input_manager_v3".data,
        version = 1,
        method_count = 2,
        methods = zwp_text_input_manager_v3_methods.data,
        event_count = 0,
    };
}

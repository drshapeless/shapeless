// Generated from /usr/share/wayland/wayland.xml by generate.jai. Do not edit.

wl_display :: struct {};

Wl_Display_Error :: enum u32 {
    INVALID_OBJECT :: 0;
    INVALID_METHOD :: 1;
    NO_MEMORY :: 2;
    IMPLEMENTATION :: 3;
}

WL_DISPLAY_SYNC :: 0;
WL_DISPLAY_GET_REGISTRY :: 1;

wl_display_methods_sync_types := (*wl_interface).[
    *wl_callback_interface,
];
wl_display_methods_get_registry_types := (*wl_interface).[
    *wl_registry_interface,
];
wl_display_methods := wl_message.[
    .{name = "sync".data, signature = "n".data, types = wl_display_methods_sync_types.data},
    .{name = "get_registry".data, signature = "n".data, types = wl_display_methods_get_registry_types.data},
];

wl_display_events_error_types := (*wl_interface).[
    null,
    null,
    null,
];
wl_display_events_delete_id_types := (*wl_interface).[
    null,
];
wl_display_events := wl_message.[
    .{name = "error".data, signature = "ous".data, types = wl_display_events_error_types.data},
    .{name = "delete_id".data, signature = "u".data, types = wl_display_events_delete_id_types.data},
];

wl_display_interface: wl_interface;

wl_display_sync :: (self: *wl_display) -> *wl_callback {
    args := wl_argument.[
        .{n = 0},
    ];
    return xx wl_proxy_marshal_array_flags(xx self, 0, *wl_callback_interface, wl_proxy_get_version(xx self), 0, args.data);
}

wl_display_get_registry :: (self: *wl_display) -> *wl_registry {
    args := wl_argument.[
        .{n = 0},
    ];
    return xx wl_proxy_marshal_array_flags(xx self, 1, *wl_registry_interface, wl_proxy_get_version(xx self), 0, args.data);
}

wl_display_listener :: struct {
    error: #type (data: *void, self: *wl_display, object_id: *void, code: u32, message: *u8) #c_call;
    delete_id: #type (data: *void, self: *wl_display, id: u32) #c_call;
}

wl_display_add_listener :: (self: *wl_display, listener: *wl_display_listener, data: *void) -> s32 {
    return wl_proxy_add_listener(xx self, xx listener, data);
}

wl_registry :: struct {};

WL_REGISTRY_BIND :: 0;

wl_registry_methods_bind_types := (*wl_interface).[
    null,
    null, null, null,
];
wl_registry_methods := wl_message.[
    .{name = "bind".data, signature = "usun".data, types = wl_registry_methods_bind_types.data},
];

wl_registry_events_global_types := (*wl_interface).[
    null,
    null,
    null,
];
wl_registry_events_global_remove_types := (*wl_interface).[
    null,
];
wl_registry_events := wl_message.[
    .{name = "global".data, signature = "usu".data, types = wl_registry_events_global_types.data},
    .{name = "global_remove".data, signature = "u".data, types = wl_registry_events_global_remove_types.data},
];

wl_registry_interface: wl_interface;

wl_registry_bind :: (self: *wl_registry, name: u32, iface: *wl_interface, version: u32) -> *void {
    args := wl_argument.[
        .{u = name},
        .{s = iface.name},
        .{u = version},
        .{n = 0},
    ];
    return wl_proxy_marshal_array_flags(xx self, 0, iface, version, 0, args.data);
}

wl_registry_listener :: struct {
    global: #type (data: *void, self: *wl_registry, name: u32, iface: *u8, version: u32) #c_call;
    global_remove: #type (data: *void, self: *wl_registry, name: u32) #c_call;
}

wl_registry_add_listener :: (self: *wl_registry, listener: *wl_registry_listener, data: *void) -> s32 {
    return wl_proxy_add_listener(xx self, xx listener, data);
}

wl_callback :: struct {};

wl_callback_events_done_types := (*wl_interface).[
    null,
];
wl_callback_events := wl_message.[
    .{name = "done".data, signature = "u".data, types = wl_callback_events_done_types.data},
];

wl_callback_interface: wl_interface;

wl_callback_listener :: struct {
    done: #type (data: *void, self: *wl_callback, callback_data: u32) #c_call;
}

wl_callback_add_listener :: (self: *wl_callback, listener: *wl_callback_listener, data: *void) -> s32 {
    return wl_proxy_add_listener(xx self, xx listener, data);
}

wl_compositor :: struct {};

WL_COMPOSITOR_CREATE_SURFACE :: 0;
WL_COMPOSITOR_CREATE_REGION :: 1;
WL_COMPOSITOR_RELEASE :: 2;

wl_compositor_methods_create_surface_types := (*wl_interface).[
    *wl_surface_interface,
];
wl_compositor_methods_create_region_types := (*wl_interface).[
    *wl_region_interface,
];
wl_compositor_methods_release_types := (*wl_interface).[
];
wl_compositor_methods := wl_message.[
    .{name = "create_surface".data, signature = "n".data, types = wl_compositor_methods_create_surface_types.data},
    .{name = "create_region".data, signature = "n".data, types = wl_compositor_methods_create_region_types.data},
    .{name = "release".data, signature = "7".data, types = wl_compositor_methods_release_types.data},
];

wl_compositor_interface: wl_interface;

wl_compositor_create_surface :: (self: *wl_compositor) -> *wl_surface {
    args := wl_argument.[
        .{n = 0},
    ];
    return xx wl_proxy_marshal_array_flags(xx self, 0, *wl_surface_interface, wl_proxy_get_version(xx self), 0, args.data);
}

wl_compositor_create_region :: (self: *wl_compositor) -> *wl_region {
    args := wl_argument.[
        .{n = 0},
    ];
    return xx wl_proxy_marshal_array_flags(xx self, 1, *wl_region_interface, wl_proxy_get_version(xx self), 0, args.data);
}

wl_compositor_release :: (self: *wl_compositor) {
    wl_proxy_marshal_array_flags(xx self, 2, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

wl_shm_pool :: struct {};

Wl_Shm_Pool_Error :: enum u32 {
    INVALID_FORMAT :: 0;
    INVALID_STRIDE :: 1;
}

WL_SHM_POOL_CREATE_BUFFER :: 0;
WL_SHM_POOL_DESTROY :: 1;
WL_SHM_POOL_RESIZE :: 2;

wl_shm_pool_methods_create_buffer_types := (*wl_interface).[
    *wl_buffer_interface,
    null,
    null,
    null,
    null,
    null,
];
wl_shm_pool_methods_destroy_types := (*wl_interface).[
];
wl_shm_pool_methods_resize_types := (*wl_interface).[
    null,
];
wl_shm_pool_methods := wl_message.[
    .{name = "create_buffer".data, signature = "niiiiu".data, types = wl_shm_pool_methods_create_buffer_types.data},
    .{name = "destroy".data, signature = "".data, types = wl_shm_pool_methods_destroy_types.data},
    .{name = "resize".data, signature = "i".data, types = wl_shm_pool_methods_resize_types.data},
];

wl_shm_pool_interface: wl_interface;

wl_shm_pool_create_buffer :: (self: *wl_shm_pool, offset: s32, width: s32, height: s32, stride: s32, format: u32) -> *wl_buffer {
    args := wl_argument.[
        .{n = 0},
        .{i = offset},
        .{i = width},
        .{i = height},
        .{i = stride},
        .{u = format},
    ];
    return xx wl_proxy_marshal_array_flags(xx self, 0, *wl_buffer_interface, wl_proxy_get_version(xx self), 0, args.data);
}

wl_shm_pool_destroy :: (self: *wl_shm_pool) {
    wl_proxy_marshal_array_flags(xx self, 1, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

wl_shm_pool_resize :: (self: *wl_shm_pool, size: s32) {
    args := wl_argument.[
        .{i = size},
    ];
    wl_proxy_marshal_array_flags(xx self, 2, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_shm :: struct {};

Wl_Shm_Error :: enum u32 {
    INVALID_FORMAT :: 0;
    INVALID_STRIDE :: 1;
    INVALID_FD :: 2;
}

Wl_Shm_Format :: enum u32 {
    ARGB8888 :: 0;
    XRGB8888 :: 1;
    C8 :: 0x20203843;
    RGB332 :: 0x38424752;
    BGR233 :: 0x38524742;
    XRGB4444 :: 0x32315258;
    XBGR4444 :: 0x32314258;
    RGBX4444 :: 0x32315852;
    BGRX4444 :: 0x32315842;
    ARGB4444 :: 0x32315241;
    ABGR4444 :: 0x32314241;
    RGBA4444 :: 0x32314152;
    BGRA4444 :: 0x32314142;
    XRGB1555 :: 0x35315258;
    XBGR1555 :: 0x35314258;
    RGBX5551 :: 0x35315852;
    BGRX5551 :: 0x35315842;
    ARGB1555 :: 0x35315241;
    ABGR1555 :: 0x35314241;
    RGBA5551 :: 0x35314152;
    BGRA5551 :: 0x35314142;
    RGB565 :: 0x36314752;
    BGR565 :: 0x36314742;
    RGB888 :: 0x34324752;
    BGR888 :: 0x34324742;
    XBGR8888 :: 0x34324258;
    RGBX8888 :: 0x34325852;
    BGRX8888 :: 0x34325842;
    ABGR8888 :: 0x34324241;
    RGBA8888 :: 0x34324152;
    BGRA8888 :: 0x34324142;
    XRGB2101010 :: 0x30335258;
    XBGR2101010 :: 0x30334258;
    RGBX1010102 :: 0x30335852;
    BGRX1010102 :: 0x30335842;
    ARGB2101010 :: 0x30335241;
    ABGR2101010 :: 0x30334241;
    RGBA1010102 :: 0x30334152;
    BGRA1010102 :: 0x30334142;
    YUYV :: 0x56595559;
    YVYU :: 0x55595659;
    UYVY :: 0x59565955;
    VYUY :: 0x59555956;
    AYUV :: 0x56555941;
    NV12 :: 0x3231564e;
    NV21 :: 0x3132564e;
    NV16 :: 0x3631564e;
    NV61 :: 0x3136564e;
    YUV410 :: 0x39565559;
    YVU410 :: 0x39555659;
    YUV411 :: 0x31315559;
    YVU411 :: 0x31315659;
    YUV420 :: 0x32315559;
    YVU420 :: 0x32315659;
    YUV422 :: 0x36315559;
    YVU422 :: 0x36315659;
    YUV444 :: 0x34325559;
    YVU444 :: 0x34325659;
    R8 :: 0x20203852;
    R16 :: 0x20363152;
    RG88 :: 0x38384752;
    GR88 :: 0x38385247;
    RG1616 :: 0x32334752;
    GR1616 :: 0x32335247;
    XRGB16161616F :: 0x48345258;
    XBGR16161616F :: 0x48344258;
    ARGB16161616F :: 0x48345241;
    ABGR16161616F :: 0x48344241;
    XYUV8888 :: 0x56555958;
    VUY888 :: 0x34325556;
    VUY101010 :: 0x30335556;
    Y210 :: 0x30313259;
    Y212 :: 0x32313259;
    Y216 :: 0x36313259;
    Y410 :: 0x30313459;
    Y412 :: 0x32313459;
    Y416 :: 0x36313459;
    XVYU2101010 :: 0x30335658;
    XVYU12_16161616 :: 0x36335658;
    XVYU16161616 :: 0x38345658;
    Y0L0 :: 0x304c3059;
    X0L0 :: 0x304c3058;
    Y0L2 :: 0x324c3059;
    X0L2 :: 0x324c3058;
    YUV420_8BIT :: 0x38305559;
    YUV420_10BIT :: 0x30315559;
    XRGB8888_A8 :: 0x38415258;
    XBGR8888_A8 :: 0x38414258;
    RGBX8888_A8 :: 0x38415852;
    BGRX8888_A8 :: 0x38415842;
    RGB888_A8 :: 0x38413852;
    BGR888_A8 :: 0x38413842;
    RGB565_A8 :: 0x38413552;
    BGR565_A8 :: 0x38413542;
    NV24 :: 0x3432564e;
    NV42 :: 0x3234564e;
    P210 :: 0x30313250;
    P010 :: 0x30313050;
    P012 :: 0x32313050;
    P016 :: 0x36313050;
    AXBXGXRX106106106106 :: 0x30314241;
    NV15 :: 0x3531564e;
    Q410 :: 0x30313451;
    Q401 :: 0x31303451;
    XRGB16161616 :: 0x38345258;
    XBGR16161616 :: 0x38344258;
    ARGB16161616 :: 0x38345241;
    ABGR16161616 :: 0x38344241;
    C1 :: 0x20203143;
    C2 :: 0x20203243;
    C4 :: 0x20203443;
    D1 :: 0x20203144;
    D2 :: 0x20203244;
    D4 :: 0x20203444;
    D8 :: 0x20203844;
    R1 :: 0x20203152;
    R2 :: 0x20203252;
    R4 :: 0x20203452;
    R10 :: 0x20303152;
    R12 :: 0x20323152;
    AVUY8888 :: 0x59555641;
    XVUY8888 :: 0x59555658;
    P030 :: 0x30333050;
    RGB161616 :: 0x38344752;
    BGR161616 :: 0x38344742;
    R16F :: 0x48202052;
    GR1616F :: 0x48205247;
    BGR161616F :: 0x48524742;
    R32F :: 0x46202052;
    GR3232F :: 0x46205247;
    BGR323232F :: 0x46524742;
    ABGR32323232F :: 0x46384241;
    NV20 :: 0x3032564e;
    NV30 :: 0x3033564e;
    S010 :: 0x30313053;
    S210 :: 0x30313253;
    S410 :: 0x30313453;
    S012 :: 0x32313053;
    S212 :: 0x32313253;
    S412 :: 0x32313453;
    S016 :: 0x36313053;
    S216 :: 0x36313253;
    S416 :: 0x36313453;
    XVUY2101010 :: 0x30335958;
    P230 :: 0x30333250;
    T430 :: 0x30333454;
    Y8 :: 0x59455247;
    XYYY2101010 :: 0x34415059;
}

WL_SHM_CREATE_POOL :: 0;
WL_SHM_RELEASE :: 1;

wl_shm_methods_create_pool_types := (*wl_interface).[
    *wl_shm_pool_interface,
    null,
    null,
];
wl_shm_methods_release_types := (*wl_interface).[
];
wl_shm_methods := wl_message.[
    .{name = "create_pool".data, signature = "nhi".data, types = wl_shm_methods_create_pool_types.data},
    .{name = "release".data, signature = "2".data, types = wl_shm_methods_release_types.data},
];

wl_shm_events_format_types := (*wl_interface).[
    null,
];
wl_shm_events := wl_message.[
    .{name = "format".data, signature = "u".data, types = wl_shm_events_format_types.data},
];

wl_shm_interface: wl_interface;

wl_shm_create_pool :: (self: *wl_shm, fd: s32, size: s32) -> *wl_shm_pool {
    args := wl_argument.[
        .{n = 0},
        .{h = fd},
        .{i = size},
    ];
    return xx wl_proxy_marshal_array_flags(xx self, 0, *wl_shm_pool_interface, wl_proxy_get_version(xx self), 0, args.data);
}

wl_shm_release :: (self: *wl_shm) {
    wl_proxy_marshal_array_flags(xx self, 1, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

wl_shm_listener :: struct {
    format: #type (data: *void, self: *wl_shm, format: u32) #c_call;
}

wl_shm_add_listener :: (self: *wl_shm, listener: *wl_shm_listener, data: *void) -> s32 {
    return wl_proxy_add_listener(xx self, xx listener, data);
}

wl_buffer :: struct {};

WL_BUFFER_DESTROY :: 0;

wl_buffer_methods_destroy_types := (*wl_interface).[
];
wl_buffer_methods := wl_message.[
    .{name = "destroy".data, signature = "".data, types = wl_buffer_methods_destroy_types.data},
];

wl_buffer_events_release_types := (*wl_interface).[
];
wl_buffer_events := wl_message.[
    .{name = "release".data, signature = "".data, types = wl_buffer_events_release_types.data},
];

wl_buffer_interface: wl_interface;

wl_buffer_destroy :: (self: *wl_buffer) {
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

wl_buffer_listener :: struct {
    release: #type (data: *void, self: *wl_buffer) #c_call;
}

wl_buffer_add_listener :: (self: *wl_buffer, listener: *wl_buffer_listener, data: *void) -> s32 {
    return wl_proxy_add_listener(xx self, xx listener, data);
}

wl_data_offer :: struct {};

Wl_Data_Offer_Error :: enum u32 {
    INVALID_FINISH :: 0;
    INVALID_ACTION_MASK :: 1;
    INVALID_ACTION :: 2;
    INVALID_OFFER :: 3;
}

WL_DATA_OFFER_ACCEPT :: 0;
WL_DATA_OFFER_RECEIVE :: 1;
WL_DATA_OFFER_DESTROY :: 2;
WL_DATA_OFFER_FINISH :: 3;
WL_DATA_OFFER_SET_ACTIONS :: 4;

wl_data_offer_methods_accept_types := (*wl_interface).[
    null,
    null,
];
wl_data_offer_methods_receive_types := (*wl_interface).[
    null,
    null,
];
wl_data_offer_methods_destroy_types := (*wl_interface).[
];
wl_data_offer_methods_finish_types := (*wl_interface).[
];
wl_data_offer_methods_set_actions_types := (*wl_interface).[
    null,
    null,
];
wl_data_offer_methods := wl_message.[
    .{name = "accept".data, signature = "u?s".data, types = wl_data_offer_methods_accept_types.data},
    .{name = "receive".data, signature = "sh".data, types = wl_data_offer_methods_receive_types.data},
    .{name = "destroy".data, signature = "".data, types = wl_data_offer_methods_destroy_types.data},
    .{name = "finish".data, signature = "3".data, types = wl_data_offer_methods_finish_types.data},
    .{name = "set_actions".data, signature = "3uu".data, types = wl_data_offer_methods_set_actions_types.data},
];

wl_data_offer_events_offer_types := (*wl_interface).[
    null,
];
wl_data_offer_events_source_actions_types := (*wl_interface).[
    null,
];
wl_data_offer_events_action_types := (*wl_interface).[
    null,
];
wl_data_offer_events := wl_message.[
    .{name = "offer".data, signature = "s".data, types = wl_data_offer_events_offer_types.data},
    .{name = "source_actions".data, signature = "3u".data, types = wl_data_offer_events_source_actions_types.data},
    .{name = "action".data, signature = "3u".data, types = wl_data_offer_events_action_types.data},
];

wl_data_offer_interface: wl_interface;

wl_data_offer_accept :: (self: *wl_data_offer, serial: u32, mime_type: *u8) {
    args := wl_argument.[
        .{u = serial},
        .{s = mime_type},
    ];
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_data_offer_receive :: (self: *wl_data_offer, mime_type: *u8, fd: s32) {
    args := wl_argument.[
        .{s = mime_type},
        .{h = fd},
    ];
    wl_proxy_marshal_array_flags(xx self, 1, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_data_offer_destroy :: (self: *wl_data_offer) {
    wl_proxy_marshal_array_flags(xx self, 2, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

wl_data_offer_finish :: (self: *wl_data_offer) {
    wl_proxy_marshal_array_flags(xx self, 3, null, wl_proxy_get_version(xx self), 0, null);
}

wl_data_offer_set_actions :: (self: *wl_data_offer, dnd_actions: u32, preferred_action: u32) {
    args := wl_argument.[
        .{u = dnd_actions},
        .{u = preferred_action},
    ];
    wl_proxy_marshal_array_flags(xx self, 4, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_data_offer_listener :: struct {
    offer: #type (data: *void, self: *wl_data_offer, mime_type: *u8) #c_call;
    source_actions: #type (data: *void, self: *wl_data_offer, source_actions: u32) #c_call;
    action: #type (data: *void, self: *wl_data_offer, dnd_action: u32) #c_call;
}

wl_data_offer_add_listener :: (self: *wl_data_offer, listener: *wl_data_offer_listener, data: *void) -> s32 {
    return wl_proxy_add_listener(xx self, xx listener, data);
}

wl_data_source :: struct {};

Wl_Data_Source_Error :: enum u32 {
    INVALID_ACTION_MASK :: 0;
    INVALID_SOURCE :: 1;
}

WL_DATA_SOURCE_OFFER :: 0;
WL_DATA_SOURCE_DESTROY :: 1;
WL_DATA_SOURCE_SET_ACTIONS :: 2;

wl_data_source_methods_offer_types := (*wl_interface).[
    null,
];
wl_data_source_methods_destroy_types := (*wl_interface).[
];
wl_data_source_methods_set_actions_types := (*wl_interface).[
    null,
];
wl_data_source_methods := wl_message.[
    .{name = "offer".data, signature = "s".data, types = wl_data_source_methods_offer_types.data},
    .{name = "destroy".data, signature = "".data, types = wl_data_source_methods_destroy_types.data},
    .{name = "set_actions".data, signature = "3u".data, types = wl_data_source_methods_set_actions_types.data},
];

wl_data_source_events_target_types := (*wl_interface).[
    null,
];
wl_data_source_events_send_types := (*wl_interface).[
    null,
    null,
];
wl_data_source_events_cancelled_types := (*wl_interface).[
];
wl_data_source_events_dnd_drop_performed_types := (*wl_interface).[
];
wl_data_source_events_dnd_finished_types := (*wl_interface).[
];
wl_data_source_events_action_types := (*wl_interface).[
    null,
];
wl_data_source_events := wl_message.[
    .{name = "target".data, signature = "?s".data, types = wl_data_source_events_target_types.data},
    .{name = "send".data, signature = "sh".data, types = wl_data_source_events_send_types.data},
    .{name = "cancelled".data, signature = "".data, types = wl_data_source_events_cancelled_types.data},
    .{name = "dnd_drop_performed".data, signature = "3".data, types = wl_data_source_events_dnd_drop_performed_types.data},
    .{name = "dnd_finished".data, signature = "3".data, types = wl_data_source_events_dnd_finished_types.data},
    .{name = "action".data, signature = "3u".data, types = wl_data_source_events_action_types.data},
];

wl_data_source_interface: wl_interface;

wl_data_source_offer :: (self: *wl_data_source, mime_type: *u8) {
    args := wl_argument.[
        .{s = mime_type},
    ];
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_data_source_destroy :: (self: *wl_data_source) {
    wl_proxy_marshal_array_flags(xx self, 1, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

wl_data_source_set_actions :: (self: *wl_data_source, dnd_actions: u32) {
    args := wl_argument.[
        .{u = dnd_actions},
    ];
    wl_proxy_marshal_array_flags(xx self, 2, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_data_source_listener :: struct {
    target: #type (data: *void, self: *wl_data_source, mime_type: *u8) #c_call;
    send: #type (data: *void, self: *wl_data_source, mime_type: *u8, fd: s32) #c_call;
    cancelled: #type (data: *void, self: *wl_data_source) #c_call;
    dnd_drop_performed: #type (data: *void, self: *wl_data_source) #c_call;
    dnd_finished: #type (data: *void, self: *wl_data_source) #c_call;
    action: #type (data: *void, self: *wl_data_source, dnd_action: u32) #c_call;
}

wl_data_source_add_listener :: (self: *wl_data_source, listener: *wl_data_source_listener, data: *void) -> s32 {
    return wl_proxy_add_listener(xx self, xx listener, data);
}

wl_data_device :: struct {};

Wl_Data_Device_Error :: enum u32 {
    ROLE :: 0;
    USED_SOURCE :: 1;
}

WL_DATA_DEVICE_START_DRAG :: 0;
WL_DATA_DEVICE_SET_SELECTION :: 1;
WL_DATA_DEVICE_RELEASE :: 2;

wl_data_device_methods_start_drag_types := (*wl_interface).[
    *wl_data_source_interface,
    *wl_surface_interface,
    *wl_surface_interface,
    null,
];
wl_data_device_methods_set_selection_types := (*wl_interface).[
    *wl_data_source_interface,
    null,
];
wl_data_device_methods_release_types := (*wl_interface).[
];
wl_data_device_methods := wl_message.[
    .{name = "start_drag".data, signature = "?oo?ou".data, types = wl_data_device_methods_start_drag_types.data},
    .{name = "set_selection".data, signature = "?ou".data, types = wl_data_device_methods_set_selection_types.data},
    .{name = "release".data, signature = "2".data, types = wl_data_device_methods_release_types.data},
];

wl_data_device_events_data_offer_types := (*wl_interface).[
    *wl_data_offer_interface,
];
wl_data_device_events_enter_types := (*wl_interface).[
    null,
    *wl_surface_interface,
    null,
    null,
    *wl_data_offer_interface,
];
wl_data_device_events_leave_types := (*wl_interface).[
];
wl_data_device_events_motion_types := (*wl_interface).[
    null,
    null,
    null,
];
wl_data_device_events_drop_types := (*wl_interface).[
];
wl_data_device_events_selection_types := (*wl_interface).[
    *wl_data_offer_interface,
];
wl_data_device_events := wl_message.[
    .{name = "data_offer".data, signature = "n".data, types = wl_data_device_events_data_offer_types.data},
    .{name = "enter".data, signature = "uoff?o".data, types = wl_data_device_events_enter_types.data},
    .{name = "leave".data, signature = "".data, types = wl_data_device_events_leave_types.data},
    .{name = "motion".data, signature = "uff".data, types = wl_data_device_events_motion_types.data},
    .{name = "drop".data, signature = "".data, types = wl_data_device_events_drop_types.data},
    .{name = "selection".data, signature = "?o".data, types = wl_data_device_events_selection_types.data},
];

wl_data_device_interface: wl_interface;

wl_data_device_start_drag :: (self: *wl_data_device, source: *wl_data_source, origin: *wl_surface, icon: *wl_surface, serial: u32) {
    args := wl_argument.[
        .{o = xx source},
        .{o = xx origin},
        .{o = xx icon},
        .{u = serial},
    ];
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_data_device_set_selection :: (self: *wl_data_device, source: *wl_data_source, serial: u32) {
    args := wl_argument.[
        .{o = xx source},
        .{u = serial},
    ];
    wl_proxy_marshal_array_flags(xx self, 1, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_data_device_release :: (self: *wl_data_device) {
    wl_proxy_marshal_array_flags(xx self, 2, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

wl_data_device_listener :: struct {
    data_offer: #type (data: *void, self: *wl_data_device, id: *wl_data_offer) #c_call;
    enter: #type (data: *void, self: *wl_data_device, serial: u32, surface: *wl_surface, x: wl_fixed, y: wl_fixed, id: *wl_data_offer) #c_call;
    leave: #type (data: *void, self: *wl_data_device) #c_call;
    motion: #type (data: *void, self: *wl_data_device, time: u32, x: wl_fixed, y: wl_fixed) #c_call;
    drop: #type (data: *void, self: *wl_data_device) #c_call;
    selection: #type (data: *void, self: *wl_data_device, id: *wl_data_offer) #c_call;
}

wl_data_device_add_listener :: (self: *wl_data_device, listener: *wl_data_device_listener, data: *void) -> s32 {
    return wl_proxy_add_listener(xx self, xx listener, data);
}

wl_data_device_manager :: struct {};

Wl_Data_Device_Manager_Dnd_Action :: enum_flags u32 {
    NONE :: 0;
    COPY :: 1;
    MOVE :: 2;
    ASK :: 4;
}

WL_DATA_DEVICE_MANAGER_CREATE_DATA_SOURCE :: 0;
WL_DATA_DEVICE_MANAGER_GET_DATA_DEVICE :: 1;
WL_DATA_DEVICE_MANAGER_RELEASE :: 2;

wl_data_device_manager_methods_create_data_source_types := (*wl_interface).[
    *wl_data_source_interface,
];
wl_data_device_manager_methods_get_data_device_types := (*wl_interface).[
    *wl_data_device_interface,
    *wl_seat_interface,
];
wl_data_device_manager_methods_release_types := (*wl_interface).[
];
wl_data_device_manager_methods := wl_message.[
    .{name = "create_data_source".data, signature = "n".data, types = wl_data_device_manager_methods_create_data_source_types.data},
    .{name = "get_data_device".data, signature = "no".data, types = wl_data_device_manager_methods_get_data_device_types.data},
    .{name = "release".data, signature = "4".data, types = wl_data_device_manager_methods_release_types.data},
];

wl_data_device_manager_interface: wl_interface;

wl_data_device_manager_create_data_source :: (self: *wl_data_device_manager) -> *wl_data_source {
    args := wl_argument.[
        .{n = 0},
    ];
    return xx wl_proxy_marshal_array_flags(xx self, 0, *wl_data_source_interface, wl_proxy_get_version(xx self), 0, args.data);
}

wl_data_device_manager_get_data_device :: (self: *wl_data_device_manager, seat: *wl_seat) -> *wl_data_device {
    args := wl_argument.[
        .{n = 0},
        .{o = xx seat},
    ];
    return xx wl_proxy_marshal_array_flags(xx self, 1, *wl_data_device_interface, wl_proxy_get_version(xx self), 0, args.data);
}

wl_data_device_manager_release :: (self: *wl_data_device_manager) {
    wl_proxy_marshal_array_flags(xx self, 2, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

wl_shell :: struct {};

Wl_Shell_Error :: enum u32 {
    ROLE :: 0;
}

WL_SHELL_GET_SHELL_SURFACE :: 0;

wl_shell_methods_get_shell_surface_types := (*wl_interface).[
    *wl_shell_surface_interface,
    *wl_surface_interface,
];
wl_shell_methods := wl_message.[
    .{name = "get_shell_surface".data, signature = "no".data, types = wl_shell_methods_get_shell_surface_types.data},
];

wl_shell_interface: wl_interface;

wl_shell_get_shell_surface :: (self: *wl_shell, surface: *wl_surface) -> *wl_shell_surface {
    args := wl_argument.[
        .{n = 0},
        .{o = xx surface},
    ];
    return xx wl_proxy_marshal_array_flags(xx self, 0, *wl_shell_surface_interface, wl_proxy_get_version(xx self), 0, args.data);
}

wl_shell_surface :: struct {};

Wl_Shell_Surface_Resize :: enum_flags u32 {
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

Wl_Shell_Surface_Transient :: enum_flags u32 {
    INACTIVE :: 0x1;
}

Wl_Shell_Surface_Fullscreen_Method :: enum u32 {
    DEFAULT :: 0;
    SCALE :: 1;
    DRIVER :: 2;
    FILL :: 3;
}

WL_SHELL_SURFACE_PONG :: 0;
WL_SHELL_SURFACE_MOVE :: 1;
WL_SHELL_SURFACE_RESIZE :: 2;
WL_SHELL_SURFACE_SET_TOPLEVEL :: 3;
WL_SHELL_SURFACE_SET_TRANSIENT :: 4;
WL_SHELL_SURFACE_SET_FULLSCREEN :: 5;
WL_SHELL_SURFACE_SET_POPUP :: 6;
WL_SHELL_SURFACE_SET_MAXIMIZED :: 7;
WL_SHELL_SURFACE_SET_TITLE :: 8;
WL_SHELL_SURFACE_SET_CLASS :: 9;

wl_shell_surface_methods_pong_types := (*wl_interface).[
    null,
];
wl_shell_surface_methods_move_types := (*wl_interface).[
    *wl_seat_interface,
    null,
];
wl_shell_surface_methods_resize_types := (*wl_interface).[
    *wl_seat_interface,
    null,
    null,
];
wl_shell_surface_methods_set_toplevel_types := (*wl_interface).[
];
wl_shell_surface_methods_set_transient_types := (*wl_interface).[
    *wl_surface_interface,
    null,
    null,
    null,
];
wl_shell_surface_methods_set_fullscreen_types := (*wl_interface).[
    null,
    null,
    *wl_output_interface,
];
wl_shell_surface_methods_set_popup_types := (*wl_interface).[
    *wl_seat_interface,
    null,
    *wl_surface_interface,
    null,
    null,
    null,
];
wl_shell_surface_methods_set_maximized_types := (*wl_interface).[
    *wl_output_interface,
];
wl_shell_surface_methods_set_title_types := (*wl_interface).[
    null,
];
wl_shell_surface_methods_set_class_types := (*wl_interface).[
    null,
];
wl_shell_surface_methods := wl_message.[
    .{name = "pong".data, signature = "u".data, types = wl_shell_surface_methods_pong_types.data},
    .{name = "move".data, signature = "ou".data, types = wl_shell_surface_methods_move_types.data},
    .{name = "resize".data, signature = "ouu".data, types = wl_shell_surface_methods_resize_types.data},
    .{name = "set_toplevel".data, signature = "".data, types = wl_shell_surface_methods_set_toplevel_types.data},
    .{name = "set_transient".data, signature = "oiiu".data, types = wl_shell_surface_methods_set_transient_types.data},
    .{name = "set_fullscreen".data, signature = "uu?o".data, types = wl_shell_surface_methods_set_fullscreen_types.data},
    .{name = "set_popup".data, signature = "ouoiiu".data, types = wl_shell_surface_methods_set_popup_types.data},
    .{name = "set_maximized".data, signature = "?o".data, types = wl_shell_surface_methods_set_maximized_types.data},
    .{name = "set_title".data, signature = "s".data, types = wl_shell_surface_methods_set_title_types.data},
    .{name = "set_class".data, signature = "s".data, types = wl_shell_surface_methods_set_class_types.data},
];

wl_shell_surface_events_ping_types := (*wl_interface).[
    null,
];
wl_shell_surface_events_configure_types := (*wl_interface).[
    null,
    null,
    null,
];
wl_shell_surface_events_popup_done_types := (*wl_interface).[
];
wl_shell_surface_events := wl_message.[
    .{name = "ping".data, signature = "u".data, types = wl_shell_surface_events_ping_types.data},
    .{name = "configure".data, signature = "uii".data, types = wl_shell_surface_events_configure_types.data},
    .{name = "popup_done".data, signature = "".data, types = wl_shell_surface_events_popup_done_types.data},
];

wl_shell_surface_interface: wl_interface;

wl_shell_surface_pong :: (self: *wl_shell_surface, serial: u32) {
    args := wl_argument.[
        .{u = serial},
    ];
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_shell_surface_move :: (self: *wl_shell_surface, seat: *wl_seat, serial: u32) {
    args := wl_argument.[
        .{o = xx seat},
        .{u = serial},
    ];
    wl_proxy_marshal_array_flags(xx self, 1, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_shell_surface_resize :: (self: *wl_shell_surface, seat: *wl_seat, serial: u32, edges: u32) {
    args := wl_argument.[
        .{o = xx seat},
        .{u = serial},
        .{u = edges},
    ];
    wl_proxy_marshal_array_flags(xx self, 2, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_shell_surface_set_toplevel :: (self: *wl_shell_surface) {
    wl_proxy_marshal_array_flags(xx self, 3, null, wl_proxy_get_version(xx self), 0, null);
}

wl_shell_surface_set_transient :: (self: *wl_shell_surface, parent: *wl_surface, x: s32, y: s32, flags: u32) {
    args := wl_argument.[
        .{o = xx parent},
        .{i = x},
        .{i = y},
        .{u = flags},
    ];
    wl_proxy_marshal_array_flags(xx self, 4, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_shell_surface_set_fullscreen :: (self: *wl_shell_surface, method: u32, framerate: u32, output: *wl_output) {
    args := wl_argument.[
        .{u = method},
        .{u = framerate},
        .{o = xx output},
    ];
    wl_proxy_marshal_array_flags(xx self, 5, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_shell_surface_set_popup :: (self: *wl_shell_surface, seat: *wl_seat, serial: u32, parent: *wl_surface, x: s32, y: s32, flags: u32) {
    args := wl_argument.[
        .{o = xx seat},
        .{u = serial},
        .{o = xx parent},
        .{i = x},
        .{i = y},
        .{u = flags},
    ];
    wl_proxy_marshal_array_flags(xx self, 6, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_shell_surface_set_maximized :: (self: *wl_shell_surface, output: *wl_output) {
    args := wl_argument.[
        .{o = xx output},
    ];
    wl_proxy_marshal_array_flags(xx self, 7, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_shell_surface_set_title :: (self: *wl_shell_surface, title: *u8) {
    args := wl_argument.[
        .{s = title},
    ];
    wl_proxy_marshal_array_flags(xx self, 8, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_shell_surface_set_class :: (self: *wl_shell_surface, class_: *u8) {
    args := wl_argument.[
        .{s = class_},
    ];
    wl_proxy_marshal_array_flags(xx self, 9, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_shell_surface_listener :: struct {
    ping: #type (data: *void, self: *wl_shell_surface, serial: u32) #c_call;
    configure: #type (data: *void, self: *wl_shell_surface, edges: u32, width: s32, height: s32) #c_call;
    popup_done: #type (data: *void, self: *wl_shell_surface) #c_call;
}

wl_shell_surface_add_listener :: (self: *wl_shell_surface, listener: *wl_shell_surface_listener, data: *void) -> s32 {
    return wl_proxy_add_listener(xx self, xx listener, data);
}

wl_surface :: struct {};

Wl_Surface_Error :: enum u32 {
    INVALID_SCALE :: 0;
    INVALID_TRANSFORM :: 1;
    INVALID_SIZE :: 2;
    INVALID_OFFSET :: 3;
    DEFUNCT_ROLE_OBJECT :: 4;
    NO_BUFFER :: 5;
}

WL_SURFACE_DESTROY :: 0;
WL_SURFACE_ATTACH :: 1;
WL_SURFACE_DAMAGE :: 2;
WL_SURFACE_FRAME :: 3;
WL_SURFACE_SET_OPAQUE_REGION :: 4;
WL_SURFACE_SET_INPUT_REGION :: 5;
WL_SURFACE_COMMIT :: 6;
WL_SURFACE_SET_BUFFER_TRANSFORM :: 7;
WL_SURFACE_SET_BUFFER_SCALE :: 8;
WL_SURFACE_DAMAGE_BUFFER :: 9;
WL_SURFACE_OFFSET :: 10;
WL_SURFACE_GET_RELEASE :: 11;

wl_surface_methods_destroy_types := (*wl_interface).[
];
wl_surface_methods_attach_types := (*wl_interface).[
    *wl_buffer_interface,
    null,
    null,
];
wl_surface_methods_damage_types := (*wl_interface).[
    null,
    null,
    null,
    null,
];
wl_surface_methods_frame_types := (*wl_interface).[
    *wl_callback_interface,
];
wl_surface_methods_set_opaque_region_types := (*wl_interface).[
    *wl_region_interface,
];
wl_surface_methods_set_input_region_types := (*wl_interface).[
    *wl_region_interface,
];
wl_surface_methods_commit_types := (*wl_interface).[
];
wl_surface_methods_set_buffer_transform_types := (*wl_interface).[
    null,
];
wl_surface_methods_set_buffer_scale_types := (*wl_interface).[
    null,
];
wl_surface_methods_damage_buffer_types := (*wl_interface).[
    null,
    null,
    null,
    null,
];
wl_surface_methods_offset_types := (*wl_interface).[
    null,
    null,
];
wl_surface_methods_get_release_types := (*wl_interface).[
    *wl_callback_interface,
];
wl_surface_methods := wl_message.[
    .{name = "destroy".data, signature = "".data, types = wl_surface_methods_destroy_types.data},
    .{name = "attach".data, signature = "?oii".data, types = wl_surface_methods_attach_types.data},
    .{name = "damage".data, signature = "iiii".data, types = wl_surface_methods_damage_types.data},
    .{name = "frame".data, signature = "n".data, types = wl_surface_methods_frame_types.data},
    .{name = "set_opaque_region".data, signature = "?o".data, types = wl_surface_methods_set_opaque_region_types.data},
    .{name = "set_input_region".data, signature = "?o".data, types = wl_surface_methods_set_input_region_types.data},
    .{name = "commit".data, signature = "".data, types = wl_surface_methods_commit_types.data},
    .{name = "set_buffer_transform".data, signature = "2i".data, types = wl_surface_methods_set_buffer_transform_types.data},
    .{name = "set_buffer_scale".data, signature = "3i".data, types = wl_surface_methods_set_buffer_scale_types.data},
    .{name = "damage_buffer".data, signature = "4iiii".data, types = wl_surface_methods_damage_buffer_types.data},
    .{name = "offset".data, signature = "5ii".data, types = wl_surface_methods_offset_types.data},
    .{name = "get_release".data, signature = "7n".data, types = wl_surface_methods_get_release_types.data},
];

wl_surface_events_enter_types := (*wl_interface).[
    *wl_output_interface,
];
wl_surface_events_leave_types := (*wl_interface).[
    *wl_output_interface,
];
wl_surface_events_preferred_buffer_scale_types := (*wl_interface).[
    null,
];
wl_surface_events_preferred_buffer_transform_types := (*wl_interface).[
    null,
];
wl_surface_events := wl_message.[
    .{name = "enter".data, signature = "o".data, types = wl_surface_events_enter_types.data},
    .{name = "leave".data, signature = "o".data, types = wl_surface_events_leave_types.data},
    .{name = "preferred_buffer_scale".data, signature = "6i".data, types = wl_surface_events_preferred_buffer_scale_types.data},
    .{name = "preferred_buffer_transform".data, signature = "6u".data, types = wl_surface_events_preferred_buffer_transform_types.data},
];

wl_surface_interface: wl_interface;

wl_surface_destroy :: (self: *wl_surface) {
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

wl_surface_attach :: (self: *wl_surface, buffer: *wl_buffer, x: s32, y: s32) {
    args := wl_argument.[
        .{o = xx buffer},
        .{i = x},
        .{i = y},
    ];
    wl_proxy_marshal_array_flags(xx self, 1, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_surface_damage :: (self: *wl_surface, x: s32, y: s32, width: s32, height: s32) {
    args := wl_argument.[
        .{i = x},
        .{i = y},
        .{i = width},
        .{i = height},
    ];
    wl_proxy_marshal_array_flags(xx self, 2, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_surface_frame :: (self: *wl_surface) -> *wl_callback {
    args := wl_argument.[
        .{n = 0},
    ];
    return xx wl_proxy_marshal_array_flags(xx self, 3, *wl_callback_interface, wl_proxy_get_version(xx self), 0, args.data);
}

wl_surface_set_opaque_region :: (self: *wl_surface, region: *wl_region) {
    args := wl_argument.[
        .{o = xx region},
    ];
    wl_proxy_marshal_array_flags(xx self, 4, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_surface_set_input_region :: (self: *wl_surface, region: *wl_region) {
    args := wl_argument.[
        .{o = xx region},
    ];
    wl_proxy_marshal_array_flags(xx self, 5, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_surface_commit :: (self: *wl_surface) {
    wl_proxy_marshal_array_flags(xx self, 6, null, wl_proxy_get_version(xx self), 0, null);
}

wl_surface_set_buffer_transform :: (self: *wl_surface, transform: s32) {
    args := wl_argument.[
        .{i = transform},
    ];
    wl_proxy_marshal_array_flags(xx self, 7, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_surface_set_buffer_scale :: (self: *wl_surface, scale: s32) {
    args := wl_argument.[
        .{i = scale},
    ];
    wl_proxy_marshal_array_flags(xx self, 8, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_surface_damage_buffer :: (self: *wl_surface, x: s32, y: s32, width: s32, height: s32) {
    args := wl_argument.[
        .{i = x},
        .{i = y},
        .{i = width},
        .{i = height},
    ];
    wl_proxy_marshal_array_flags(xx self, 9, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_surface_offset :: (self: *wl_surface, x: s32, y: s32) {
    args := wl_argument.[
        .{i = x},
        .{i = y},
    ];
    wl_proxy_marshal_array_flags(xx self, 10, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_surface_get_release :: (self: *wl_surface) -> *wl_callback {
    args := wl_argument.[
        .{n = 0},
    ];
    return xx wl_proxy_marshal_array_flags(xx self, 11, *wl_callback_interface, wl_proxy_get_version(xx self), 0, args.data);
}

wl_surface_listener :: struct {
    enter: #type (data: *void, self: *wl_surface, output: *wl_output) #c_call;
    leave: #type (data: *void, self: *wl_surface, output: *wl_output) #c_call;
    preferred_buffer_scale: #type (data: *void, self: *wl_surface, factor: s32) #c_call;
    preferred_buffer_transform: #type (data: *void, self: *wl_surface, transform: u32) #c_call;
}

wl_surface_add_listener :: (self: *wl_surface, listener: *wl_surface_listener, data: *void) -> s32 {
    return wl_proxy_add_listener(xx self, xx listener, data);
}

wl_seat :: struct {};

Wl_Seat_Capability :: enum_flags u32 {
    POINTER :: 1;
    KEYBOARD :: 2;
    TOUCH :: 4;
}

Wl_Seat_Error :: enum u32 {
    MISSING_CAPABILITY :: 0;
}

WL_SEAT_GET_POINTER :: 0;
WL_SEAT_GET_KEYBOARD :: 1;
WL_SEAT_GET_TOUCH :: 2;
WL_SEAT_RELEASE :: 3;

wl_seat_methods_get_pointer_types := (*wl_interface).[
    *wl_pointer_interface,
];
wl_seat_methods_get_keyboard_types := (*wl_interface).[
    *wl_keyboard_interface,
];
wl_seat_methods_get_touch_types := (*wl_interface).[
    *wl_touch_interface,
];
wl_seat_methods_release_types := (*wl_interface).[
];
wl_seat_methods := wl_message.[
    .{name = "get_pointer".data, signature = "n".data, types = wl_seat_methods_get_pointer_types.data},
    .{name = "get_keyboard".data, signature = "n".data, types = wl_seat_methods_get_keyboard_types.data},
    .{name = "get_touch".data, signature = "n".data, types = wl_seat_methods_get_touch_types.data},
    .{name = "release".data, signature = "5".data, types = wl_seat_methods_release_types.data},
];

wl_seat_events_capabilities_types := (*wl_interface).[
    null,
];
wl_seat_events_name_types := (*wl_interface).[
    null,
];
wl_seat_events := wl_message.[
    .{name = "capabilities".data, signature = "u".data, types = wl_seat_events_capabilities_types.data},
    .{name = "name".data, signature = "2s".data, types = wl_seat_events_name_types.data},
];

wl_seat_interface: wl_interface;

wl_seat_get_pointer :: (self: *wl_seat) -> *wl_pointer {
    args := wl_argument.[
        .{n = 0},
    ];
    return xx wl_proxy_marshal_array_flags(xx self, 0, *wl_pointer_interface, wl_proxy_get_version(xx self), 0, args.data);
}

wl_seat_get_keyboard :: (self: *wl_seat) -> *wl_keyboard {
    args := wl_argument.[
        .{n = 0},
    ];
    return xx wl_proxy_marshal_array_flags(xx self, 1, *wl_keyboard_interface, wl_proxy_get_version(xx self), 0, args.data);
}

wl_seat_get_touch :: (self: *wl_seat) -> *wl_touch {
    args := wl_argument.[
        .{n = 0},
    ];
    return xx wl_proxy_marshal_array_flags(xx self, 2, *wl_touch_interface, wl_proxy_get_version(xx self), 0, args.data);
}

wl_seat_release :: (self: *wl_seat) {
    wl_proxy_marshal_array_flags(xx self, 3, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

wl_seat_listener :: struct {
    capabilities: #type (data: *void, self: *wl_seat, capabilities: u32) #c_call;
    name: #type (data: *void, self: *wl_seat, name: *u8) #c_call;
}

wl_seat_add_listener :: (self: *wl_seat, listener: *wl_seat_listener, data: *void) -> s32 {
    return wl_proxy_add_listener(xx self, xx listener, data);
}

wl_pointer :: struct {};

Wl_Pointer_Error :: enum u32 {
    ROLE :: 0;
}

Wl_Pointer_Button_State :: enum u32 {
    RELEASED :: 0;
    PRESSED :: 1;
}

Wl_Pointer_Axis :: enum u32 {
    VERTICAL_SCROLL :: 0;
    HORIZONTAL_SCROLL :: 1;
}

Wl_Pointer_Axis_Source :: enum u32 {
    WHEEL :: 0;
    FINGER :: 1;
    CONTINUOUS :: 2;
    WHEEL_TILT :: 3;
}

Wl_Pointer_Axis_Relative_Direction :: enum u32 {
    IDENTICAL :: 0;
    INVERTED :: 1;
}

WL_POINTER_SET_CURSOR :: 0;
WL_POINTER_RELEASE :: 1;

wl_pointer_methods_set_cursor_types := (*wl_interface).[
    null,
    *wl_surface_interface,
    null,
    null,
];
wl_pointer_methods_release_types := (*wl_interface).[
];
wl_pointer_methods := wl_message.[
    .{name = "set_cursor".data, signature = "u?oii".data, types = wl_pointer_methods_set_cursor_types.data},
    .{name = "release".data, signature = "3".data, types = wl_pointer_methods_release_types.data},
];

wl_pointer_events_enter_types := (*wl_interface).[
    null,
    *wl_surface_interface,
    null,
    null,
];
wl_pointer_events_leave_types := (*wl_interface).[
    null,
    *wl_surface_interface,
];
wl_pointer_events_motion_types := (*wl_interface).[
    null,
    null,
    null,
];
wl_pointer_events_button_types := (*wl_interface).[
    null,
    null,
    null,
    null,
];
wl_pointer_events_axis_types := (*wl_interface).[
    null,
    null,
    null,
];
wl_pointer_events_frame_types := (*wl_interface).[
];
wl_pointer_events_axis_source_types := (*wl_interface).[
    null,
];
wl_pointer_events_axis_stop_types := (*wl_interface).[
    null,
    null,
];
wl_pointer_events_axis_discrete_types := (*wl_interface).[
    null,
    null,
];
wl_pointer_events_axis_value120_types := (*wl_interface).[
    null,
    null,
];
wl_pointer_events_axis_relative_direction_types := (*wl_interface).[
    null,
    null,
];
wl_pointer_events_warp_types := (*wl_interface).[
    null,
    null,
];
wl_pointer_events := wl_message.[
    .{name = "enter".data, signature = "uoff".data, types = wl_pointer_events_enter_types.data},
    .{name = "leave".data, signature = "uo".data, types = wl_pointer_events_leave_types.data},
    .{name = "motion".data, signature = "uff".data, types = wl_pointer_events_motion_types.data},
    .{name = "button".data, signature = "uuuu".data, types = wl_pointer_events_button_types.data},
    .{name = "axis".data, signature = "uuf".data, types = wl_pointer_events_axis_types.data},
    .{name = "frame".data, signature = "5".data, types = wl_pointer_events_frame_types.data},
    .{name = "axis_source".data, signature = "5u".data, types = wl_pointer_events_axis_source_types.data},
    .{name = "axis_stop".data, signature = "5uu".data, types = wl_pointer_events_axis_stop_types.data},
    .{name = "axis_discrete".data, signature = "5ui".data, types = wl_pointer_events_axis_discrete_types.data},
    .{name = "axis_value120".data, signature = "8ui".data, types = wl_pointer_events_axis_value120_types.data},
    .{name = "axis_relative_direction".data, signature = "9uu".data, types = wl_pointer_events_axis_relative_direction_types.data},
    .{name = "warp".data, signature = "11ff".data, types = wl_pointer_events_warp_types.data},
];

wl_pointer_interface: wl_interface;

wl_pointer_set_cursor :: (self: *wl_pointer, serial: u32, surface: *wl_surface, hotspot_x: s32, hotspot_y: s32) {
    args := wl_argument.[
        .{u = serial},
        .{o = xx surface},
        .{i = hotspot_x},
        .{i = hotspot_y},
    ];
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_pointer_release :: (self: *wl_pointer) {
    wl_proxy_marshal_array_flags(xx self, 1, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

wl_pointer_listener :: struct {
    enter: #type (data: *void, self: *wl_pointer, serial: u32, surface: *wl_surface, surface_x: wl_fixed, surface_y: wl_fixed) #c_call;
    leave: #type (data: *void, self: *wl_pointer, serial: u32, surface: *wl_surface) #c_call;
    motion: #type (data: *void, self: *wl_pointer, time: u32, surface_x: wl_fixed, surface_y: wl_fixed) #c_call;
    button: #type (data: *void, self: *wl_pointer, serial: u32, time: u32, button: u32, state: u32) #c_call;
    axis: #type (data: *void, self: *wl_pointer, time: u32, axis: u32, value: wl_fixed) #c_call;
    frame: #type (data: *void, self: *wl_pointer) #c_call;
    axis_source: #type (data: *void, self: *wl_pointer, axis_source: u32) #c_call;
    axis_stop: #type (data: *void, self: *wl_pointer, time: u32, axis: u32) #c_call;
    axis_discrete: #type (data: *void, self: *wl_pointer, axis: u32, discrete: s32) #c_call;
    axis_value120: #type (data: *void, self: *wl_pointer, axis: u32, value120: s32) #c_call;
    axis_relative_direction: #type (data: *void, self: *wl_pointer, axis: u32, direction: u32) #c_call;
    warp: #type (data: *void, self: *wl_pointer, surface_x: wl_fixed, surface_y: wl_fixed) #c_call;
}

wl_pointer_add_listener :: (self: *wl_pointer, listener: *wl_pointer_listener, data: *void) -> s32 {
    return wl_proxy_add_listener(xx self, xx listener, data);
}

wl_keyboard :: struct {};

Wl_Keyboard_Keymap_Format :: enum u32 {
    NO_KEYMAP :: 0;
    XKB_V1 :: 1;
}

Wl_Keyboard_Key_State :: enum u32 {
    RELEASED :: 0;
    PRESSED :: 1;
    REPEATED :: 2;
}

WL_KEYBOARD_RELEASE :: 0;

wl_keyboard_methods_release_types := (*wl_interface).[
];
wl_keyboard_methods := wl_message.[
    .{name = "release".data, signature = "3".data, types = wl_keyboard_methods_release_types.data},
];

wl_keyboard_events_keymap_types := (*wl_interface).[
    null,
    null,
    null,
];
wl_keyboard_events_enter_types := (*wl_interface).[
    null,
    *wl_surface_interface,
    null,
];
wl_keyboard_events_leave_types := (*wl_interface).[
    null,
    *wl_surface_interface,
];
wl_keyboard_events_key_types := (*wl_interface).[
    null,
    null,
    null,
    null,
];
wl_keyboard_events_modifiers_types := (*wl_interface).[
    null,
    null,
    null,
    null,
    null,
];
wl_keyboard_events_repeat_info_types := (*wl_interface).[
    null,
    null,
];
wl_keyboard_events := wl_message.[
    .{name = "keymap".data, signature = "uhu".data, types = wl_keyboard_events_keymap_types.data},
    .{name = "enter".data, signature = "uoa".data, types = wl_keyboard_events_enter_types.data},
    .{name = "leave".data, signature = "uo".data, types = wl_keyboard_events_leave_types.data},
    .{name = "key".data, signature = "uuuu".data, types = wl_keyboard_events_key_types.data},
    .{name = "modifiers".data, signature = "uuuuu".data, types = wl_keyboard_events_modifiers_types.data},
    .{name = "repeat_info".data, signature = "4ii".data, types = wl_keyboard_events_repeat_info_types.data},
];

wl_keyboard_interface: wl_interface;

wl_keyboard_release :: (self: *wl_keyboard) {
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

wl_keyboard_listener :: struct {
    keymap: #type (data: *void, self: *wl_keyboard, format: u32, fd: s32, size: u32) #c_call;
    enter: #type (data: *void, self: *wl_keyboard, serial: u32, surface: *wl_surface, keys: *wl_array) #c_call;
    leave: #type (data: *void, self: *wl_keyboard, serial: u32, surface: *wl_surface) #c_call;
    key: #type (data: *void, self: *wl_keyboard, serial: u32, time: u32, key: u32, state: u32) #c_call;
    modifiers: #type (data: *void, self: *wl_keyboard, serial: u32, mods_depressed: u32, mods_latched: u32, mods_locked: u32, group: u32) #c_call;
    repeat_info: #type (data: *void, self: *wl_keyboard, rate: s32, delay: s32) #c_call;
}

wl_keyboard_add_listener :: (self: *wl_keyboard, listener: *wl_keyboard_listener, data: *void) -> s32 {
    return wl_proxy_add_listener(xx self, xx listener, data);
}

wl_touch :: struct {};

WL_TOUCH_RELEASE :: 0;

wl_touch_methods_release_types := (*wl_interface).[
];
wl_touch_methods := wl_message.[
    .{name = "release".data, signature = "3".data, types = wl_touch_methods_release_types.data},
];

wl_touch_events_down_types := (*wl_interface).[
    null,
    null,
    *wl_surface_interface,
    null,
    null,
    null,
];
wl_touch_events_up_types := (*wl_interface).[
    null,
    null,
    null,
];
wl_touch_events_motion_types := (*wl_interface).[
    null,
    null,
    null,
    null,
];
wl_touch_events_frame_types := (*wl_interface).[
];
wl_touch_events_cancel_types := (*wl_interface).[
];
wl_touch_events_shape_types := (*wl_interface).[
    null,
    null,
    null,
];
wl_touch_events_orientation_types := (*wl_interface).[
    null,
    null,
];
wl_touch_events := wl_message.[
    .{name = "down".data, signature = "uuoiff".data, types = wl_touch_events_down_types.data},
    .{name = "up".data, signature = "uui".data, types = wl_touch_events_up_types.data},
    .{name = "motion".data, signature = "uiff".data, types = wl_touch_events_motion_types.data},
    .{name = "frame".data, signature = "".data, types = wl_touch_events_frame_types.data},
    .{name = "cancel".data, signature = "".data, types = wl_touch_events_cancel_types.data},
    .{name = "shape".data, signature = "6iff".data, types = wl_touch_events_shape_types.data},
    .{name = "orientation".data, signature = "6if".data, types = wl_touch_events_orientation_types.data},
];

wl_touch_interface: wl_interface;

wl_touch_release :: (self: *wl_touch) {
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

wl_touch_listener :: struct {
    down: #type (data: *void, self: *wl_touch, serial: u32, time: u32, surface: *wl_surface, id: s32, x: wl_fixed, y: wl_fixed) #c_call;
    up: #type (data: *void, self: *wl_touch, serial: u32, time: u32, id: s32) #c_call;
    motion: #type (data: *void, self: *wl_touch, time: u32, id: s32, x: wl_fixed, y: wl_fixed) #c_call;
    frame: #type (data: *void, self: *wl_touch) #c_call;
    cancel: #type (data: *void, self: *wl_touch) #c_call;
    shape: #type (data: *void, self: *wl_touch, id: s32, major: wl_fixed, minor: wl_fixed) #c_call;
    orientation: #type (data: *void, self: *wl_touch, id: s32, orientation: wl_fixed) #c_call;
}

wl_touch_add_listener :: (self: *wl_touch, listener: *wl_touch_listener, data: *void) -> s32 {
    return wl_proxy_add_listener(xx self, xx listener, data);
}

wl_output :: struct {};

Wl_Output_Subpixel :: enum u32 {
    UNKNOWN :: 0;
    NONE :: 1;
    HORIZONTAL_RGB :: 2;
    HORIZONTAL_BGR :: 3;
    VERTICAL_RGB :: 4;
    VERTICAL_BGR :: 5;
}

Wl_Output_Transform :: enum u32 {
    NORMAL :: 0;
    _90 :: 1;
    _180 :: 2;
    _270 :: 3;
    FLIPPED :: 4;
    FLIPPED_90 :: 5;
    FLIPPED_180 :: 6;
    FLIPPED_270 :: 7;
}

Wl_Output_Mode :: enum_flags u32 {
    CURRENT :: 0x1;
    PREFERRED :: 0x2;
}

WL_OUTPUT_RELEASE :: 0;

wl_output_methods_release_types := (*wl_interface).[
];
wl_output_methods := wl_message.[
    .{name = "release".data, signature = "3".data, types = wl_output_methods_release_types.data},
];

wl_output_events_geometry_types := (*wl_interface).[
    null,
    null,
    null,
    null,
    null,
    null,
    null,
    null,
];
wl_output_events_mode_types := (*wl_interface).[
    null,
    null,
    null,
    null,
];
wl_output_events_done_types := (*wl_interface).[
];
wl_output_events_scale_types := (*wl_interface).[
    null,
];
wl_output_events_name_types := (*wl_interface).[
    null,
];
wl_output_events_description_types := (*wl_interface).[
    null,
];
wl_output_events := wl_message.[
    .{name = "geometry".data, signature = "iiiiissi".data, types = wl_output_events_geometry_types.data},
    .{name = "mode".data, signature = "uiii".data, types = wl_output_events_mode_types.data},
    .{name = "done".data, signature = "2".data, types = wl_output_events_done_types.data},
    .{name = "scale".data, signature = "2i".data, types = wl_output_events_scale_types.data},
    .{name = "name".data, signature = "4s".data, types = wl_output_events_name_types.data},
    .{name = "description".data, signature = "4s".data, types = wl_output_events_description_types.data},
];

wl_output_interface: wl_interface;

wl_output_release :: (self: *wl_output) {
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

wl_output_listener :: struct {
    geometry: #type (data: *void, self: *wl_output, x: s32, y: s32, physical_width: s32, physical_height: s32, subpixel: s32, make: *u8, model: *u8, transform: s32) #c_call;
    mode: #type (data: *void, self: *wl_output, flags: u32, width: s32, height: s32, refresh: s32) #c_call;
    done: #type (data: *void, self: *wl_output) #c_call;
    scale: #type (data: *void, self: *wl_output, factor: s32) #c_call;
    name: #type (data: *void, self: *wl_output, name: *u8) #c_call;
    description: #type (data: *void, self: *wl_output, description: *u8) #c_call;
}

wl_output_add_listener :: (self: *wl_output, listener: *wl_output_listener, data: *void) -> s32 {
    return wl_proxy_add_listener(xx self, xx listener, data);
}

wl_region :: struct {};

WL_REGION_DESTROY :: 0;
WL_REGION_ADD :: 1;
WL_REGION_SUBTRACT :: 2;

wl_region_methods_destroy_types := (*wl_interface).[
];
wl_region_methods_add_types := (*wl_interface).[
    null,
    null,
    null,
    null,
];
wl_region_methods_subtract_types := (*wl_interface).[
    null,
    null,
    null,
    null,
];
wl_region_methods := wl_message.[
    .{name = "destroy".data, signature = "".data, types = wl_region_methods_destroy_types.data},
    .{name = "add".data, signature = "iiii".data, types = wl_region_methods_add_types.data},
    .{name = "subtract".data, signature = "iiii".data, types = wl_region_methods_subtract_types.data},
];

wl_region_interface: wl_interface;

wl_region_destroy :: (self: *wl_region) {
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

wl_region_add :: (self: *wl_region, x: s32, y: s32, width: s32, height: s32) {
    args := wl_argument.[
        .{i = x},
        .{i = y},
        .{i = width},
        .{i = height},
    ];
    wl_proxy_marshal_array_flags(xx self, 1, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_region_subtract :: (self: *wl_region, x: s32, y: s32, width: s32, height: s32) {
    args := wl_argument.[
        .{i = x},
        .{i = y},
        .{i = width},
        .{i = height},
    ];
    wl_proxy_marshal_array_flags(xx self, 2, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_subcompositor :: struct {};

Wl_Subcompositor_Error :: enum u32 {
    BAD_SURFACE :: 0;
    BAD_PARENT :: 1;
}

WL_SUBCOMPOSITOR_DESTROY :: 0;
WL_SUBCOMPOSITOR_GET_SUBSURFACE :: 1;

wl_subcompositor_methods_destroy_types := (*wl_interface).[
];
wl_subcompositor_methods_get_subsurface_types := (*wl_interface).[
    *wl_subsurface_interface,
    *wl_surface_interface,
    *wl_surface_interface,
];
wl_subcompositor_methods := wl_message.[
    .{name = "destroy".data, signature = "".data, types = wl_subcompositor_methods_destroy_types.data},
    .{name = "get_subsurface".data, signature = "noo".data, types = wl_subcompositor_methods_get_subsurface_types.data},
];

wl_subcompositor_interface: wl_interface;

wl_subcompositor_destroy :: (self: *wl_subcompositor) {
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

wl_subcompositor_get_subsurface :: (self: *wl_subcompositor, surface: *wl_surface, parent: *wl_surface) -> *wl_subsurface {
    args := wl_argument.[
        .{n = 0},
        .{o = xx surface},
        .{o = xx parent},
    ];
    return xx wl_proxy_marshal_array_flags(xx self, 1, *wl_subsurface_interface, wl_proxy_get_version(xx self), 0, args.data);
}

wl_subsurface :: struct {};

Wl_Subsurface_Error :: enum u32 {
    BAD_SURFACE :: 0;
}

WL_SUBSURFACE_DESTROY :: 0;
WL_SUBSURFACE_SET_POSITION :: 1;
WL_SUBSURFACE_PLACE_ABOVE :: 2;
WL_SUBSURFACE_PLACE_BELOW :: 3;
WL_SUBSURFACE_SET_SYNC :: 4;
WL_SUBSURFACE_SET_DESYNC :: 5;

wl_subsurface_methods_destroy_types := (*wl_interface).[
];
wl_subsurface_methods_set_position_types := (*wl_interface).[
    null,
    null,
];
wl_subsurface_methods_place_above_types := (*wl_interface).[
    *wl_surface_interface,
];
wl_subsurface_methods_place_below_types := (*wl_interface).[
    *wl_surface_interface,
];
wl_subsurface_methods_set_sync_types := (*wl_interface).[
];
wl_subsurface_methods_set_desync_types := (*wl_interface).[
];
wl_subsurface_methods := wl_message.[
    .{name = "destroy".data, signature = "".data, types = wl_subsurface_methods_destroy_types.data},
    .{name = "set_position".data, signature = "ii".data, types = wl_subsurface_methods_set_position_types.data},
    .{name = "place_above".data, signature = "o".data, types = wl_subsurface_methods_place_above_types.data},
    .{name = "place_below".data, signature = "o".data, types = wl_subsurface_methods_place_below_types.data},
    .{name = "set_sync".data, signature = "".data, types = wl_subsurface_methods_set_sync_types.data},
    .{name = "set_desync".data, signature = "".data, types = wl_subsurface_methods_set_desync_types.data},
];

wl_subsurface_interface: wl_interface;

wl_subsurface_destroy :: (self: *wl_subsurface) {
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

wl_subsurface_set_position :: (self: *wl_subsurface, x: s32, y: s32) {
    args := wl_argument.[
        .{i = x},
        .{i = y},
    ];
    wl_proxy_marshal_array_flags(xx self, 1, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_subsurface_place_above :: (self: *wl_subsurface, sibling: *wl_surface) {
    args := wl_argument.[
        .{o = xx sibling},
    ];
    wl_proxy_marshal_array_flags(xx self, 2, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_subsurface_place_below :: (self: *wl_subsurface, sibling: *wl_surface) {
    args := wl_argument.[
        .{o = xx sibling},
    ];
    wl_proxy_marshal_array_flags(xx self, 3, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_subsurface_set_sync :: (self: *wl_subsurface) {
    wl_proxy_marshal_array_flags(xx self, 4, null, wl_proxy_get_version(xx self), 0, null);
}

wl_subsurface_set_desync :: (self: *wl_subsurface) {
    wl_proxy_marshal_array_flags(xx self, 5, null, wl_proxy_get_version(xx self), 0, null);
}

wl_fixes :: struct {};

Wl_Fixes_Error :: enum u32 {
    INVALID_ACK_REMOVE :: 0;
}

WL_FIXES_DESTROY :: 0;
WL_FIXES_DESTROY_REGISTRY :: 1;
WL_FIXES_ACK_GLOBAL_REMOVE :: 2;

wl_fixes_methods_destroy_types := (*wl_interface).[
];
wl_fixes_methods_destroy_registry_types := (*wl_interface).[
    *wl_registry_interface,
];
wl_fixes_methods_ack_global_remove_types := (*wl_interface).[
    *wl_registry_interface,
    null,
];
wl_fixes_methods := wl_message.[
    .{name = "destroy".data, signature = "".data, types = wl_fixes_methods_destroy_types.data},
    .{name = "destroy_registry".data, signature = "o".data, types = wl_fixes_methods_destroy_registry_types.data},
    .{name = "ack_global_remove".data, signature = "2ou".data, types = wl_fixes_methods_ack_global_remove_types.data},
];

wl_fixes_interface: wl_interface;

wl_fixes_destroy :: (self: *wl_fixes) {
    wl_proxy_marshal_array_flags(xx self, 0, null, wl_proxy_get_version(xx self), WL_MARSHAL_FLAG_DESTROY, null);
}

wl_fixes_destroy_registry :: (self: *wl_fixes, registry: *wl_registry) {
    args := wl_argument.[
        .{o = xx registry},
    ];
    wl_proxy_marshal_array_flags(xx self, 1, null, wl_proxy_get_version(xx self), 0, args.data);
}

wl_fixes_ack_global_remove :: (self: *wl_fixes, registry: *wl_registry, name: u32) {
    args := wl_argument.[
        .{o = xx registry},
        .{u = name},
    ];
    wl_proxy_marshal_array_flags(xx self, 2, null, wl_proxy_get_version(xx self), 0, args.data);
}

init_wayland_interfaces :: () {
    wl_display_interface = .{
        name = "wl_display".data,
        version = 1,
        method_count = 2,
        methods = wl_display_methods.data,
        event_count = 2,
        events = wl_display_events.data,
    };
    wl_registry_interface = .{
        name = "wl_registry".data,
        version = 1,
        method_count = 1,
        methods = wl_registry_methods.data,
        event_count = 2,
        events = wl_registry_events.data,
    };
    wl_callback_interface = .{
        name = "wl_callback".data,
        version = 1,
        method_count = 0,
        event_count = 1,
        events = wl_callback_events.data,
    };
    wl_compositor_interface = .{
        name = "wl_compositor".data,
        version = 7,
        method_count = 3,
        methods = wl_compositor_methods.data,
        event_count = 0,
    };
    wl_shm_pool_interface = .{
        name = "wl_shm_pool".data,
        version = 3,
        method_count = 3,
        methods = wl_shm_pool_methods.data,
        event_count = 0,
    };
    wl_shm_interface = .{
        name = "wl_shm".data,
        version = 3,
        method_count = 2,
        methods = wl_shm_methods.data,
        event_count = 1,
        events = wl_shm_events.data,
    };
    wl_buffer_interface = .{
        name = "wl_buffer".data,
        version = 1,
        method_count = 1,
        methods = wl_buffer_methods.data,
        event_count = 1,
        events = wl_buffer_events.data,
    };
    wl_data_offer_interface = .{
        name = "wl_data_offer".data,
        version = 4,
        method_count = 5,
        methods = wl_data_offer_methods.data,
        event_count = 3,
        events = wl_data_offer_events.data,
    };
    wl_data_source_interface = .{
        name = "wl_data_source".data,
        version = 4,
        method_count = 3,
        methods = wl_data_source_methods.data,
        event_count = 6,
        events = wl_data_source_events.data,
    };
    wl_data_device_interface = .{
        name = "wl_data_device".data,
        version = 4,
        method_count = 3,
        methods = wl_data_device_methods.data,
        event_count = 6,
        events = wl_data_device_events.data,
    };
    wl_data_device_manager_interface = .{
        name = "wl_data_device_manager".data,
        version = 4,
        method_count = 3,
        methods = wl_data_device_manager_methods.data,
        event_count = 0,
    };
    wl_shell_interface = .{
        name = "wl_shell".data,
        version = 1,
        method_count = 1,
        methods = wl_shell_methods.data,
        event_count = 0,
    };
    wl_shell_surface_interface = .{
        name = "wl_shell_surface".data,
        version = 1,
        method_count = 10,
        methods = wl_shell_surface_methods.data,
        event_count = 3,
        events = wl_shell_surface_events.data,
    };
    wl_surface_interface = .{
        name = "wl_surface".data,
        version = 7,
        method_count = 12,
        methods = wl_surface_methods.data,
        event_count = 4,
        events = wl_surface_events.data,
    };
    wl_seat_interface = .{
        name = "wl_seat".data,
        version = 11,
        method_count = 4,
        methods = wl_seat_methods.data,
        event_count = 2,
        events = wl_seat_events.data,
    };
    wl_pointer_interface = .{
        name = "wl_pointer".data,
        version = 11,
        method_count = 2,
        methods = wl_pointer_methods.data,
        event_count = 12,
        events = wl_pointer_events.data,
    };
    wl_keyboard_interface = .{
        name = "wl_keyboard".data,
        version = 11,
        method_count = 1,
        methods = wl_keyboard_methods.data,
        event_count = 6,
        events = wl_keyboard_events.data,
    };
    wl_touch_interface = .{
        name = "wl_touch".data,
        version = 11,
        method_count = 1,
        methods = wl_touch_methods.data,
        event_count = 7,
        events = wl_touch_events.data,
    };
    wl_output_interface = .{
        name = "wl_output".data,
        version = 4,
        method_count = 1,
        methods = wl_output_methods.data,
        event_count = 6,
        events = wl_output_events.data,
    };
    wl_region_interface = .{
        name = "wl_region".data,
        version = 7,
        method_count = 3,
        methods = wl_region_methods.data,
        event_count = 0,
    };
    wl_subcompositor_interface = .{
        name = "wl_subcompositor".data,
        version = 1,
        method_count = 2,
        methods = wl_subcompositor_methods.data,
        event_count = 0,
    };
    wl_subsurface_interface = .{
        name = "wl_subsurface".data,
        version = 1,
        method_count = 6,
        methods = wl_subsurface_methods.data,
        event_count = 0,
    };
    wl_fixes_interface = .{
        name = "wl_fixes".data,
        version = 2,
        method_count = 3,
        methods = wl_fixes_methods.data,
        event_count = 0,
    };
}

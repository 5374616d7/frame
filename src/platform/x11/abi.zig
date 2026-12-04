const std = @import("std");
const dynlib = @import("../dynlib.zig");

pub const connection_t = opaque {};
pub const setup_t = opaque {};
pub const window_t = u32;
pub const visualid_t = u32;
pub const colormap_t = u32;
pub const atom_t = u32;
pub const gcontext_t = u32;
pub const font_t = u32;
pub const pixmap_t = u32;
pub const cursor_t = u32;
pub const timestamp_t = u32;
pub const IMAGE_FORMAT_Z_PIXMAP: u8 = 2;

pub const COPY_FROM_PARENT: u32 = 0;
pub const WINDOW_CLASS_INPUT_OUTPUT: u16 = 1;

pub const CW_BACK_PIXEL: u32 = 2;
pub const CW_BORDER_PIXEL: u32 = 8;
pub const CW_OVERRIDE_REDIRECT: u32 = 512;
pub const CW_EVENT_MASK: u32 = 2048;
pub const CW_COLORMAP: u32 = 8192;
pub const CW_CURSOR: u32 = 16384;

pub const EVENT_MASK_KEY_PRESS: u32 = 1 << 0;
pub const EVENT_MASK_KEY_RELEASE: u32 = 1 << 1;
pub const EVENT_MASK_BUTTON_PRESS: u32 = 1 << 2;
pub const EVENT_MASK_BUTTON_RELEASE: u32 = 1 << 3;
pub const EVENT_MASK_ENTER_WINDOW: u32 = 1 << 4;
pub const EVENT_MASK_LEAVE_WINDOW: u32 = 1 << 5;
pub const EVENT_MASK_POINTER_MOTION: u32 = 1 << 6;
pub const EVENT_MASK_EXPOSURE: u32 = 1 << 15;
pub const EVENT_MASK_STRUCTURE_NOTIFY: u32 = 1 << 17;
pub const EVENT_MASK_FOCUS_CHANGE: u32 = 1 << 21;
pub const EVENT_MASK_PROPERTY_CHANGE: u32 = 1 << 22;

pub const PROP_MODE_REPLACE: u8 = 0;
pub const PROPERTY_NEW_VALUE: u8 = 0;
pub const ATOM_PRIMARY: atom_t = 1;
pub const ATOM_ATOM: atom_t = 4;
pub const ATOM_CARDINAL: atom_t = 6;
pub const ATOM_RESOURCE_MANAGER: atom_t = 23;
pub const ATOM_STRING: atom_t = 31;
pub const ATOM_WINDOW: atom_t = 33;
pub const ATOM_WM_TRANSIENT_FOR: atom_t = 68;
pub const ATOM_WM_CLASS: atom_t = 67;
pub const ATOM_WM_NAME: atom_t = 39;
pub const ATOM_WM_NORMAL_HINTS: atom_t = 40;

pub const KEY_PRESS: u8 = 2;
pub const KEY_RELEASE: u8 = 3;
pub const BUTTON_PRESS: u8 = 4;
pub const BUTTON_RELEASE: u8 = 5;
pub const MOTION_NOTIFY: u8 = 6;
pub const ENTER_NOTIFY: u8 = 7;
pub const LEAVE_NOTIFY: u8 = 8;
pub const FOCUS_IN: u8 = 9;
pub const FOCUS_OUT: u8 = 10;
pub const EXPOSE: u8 = 12;
pub const CONFIGURE_NOTIFY: u8 = 22;
pub const PROPERTY_NOTIFY: u8 = 28;
pub const SELECTION_REQUEST: u8 = 30;
pub const SELECTION_NOTIFY: u8 = 31;
pub const CLIENT_MESSAGE: u8 = 33;
pub const GE_GENERIC: u8 = 35;

pub const XI_RAW_MOTION: u16 = 17;
pub const XI_TOUCH_BEGIN: u16 = 18;
pub const XI_TOUCH_UPDATE: u16 = 19;
pub const XI_TOUCH_END: u16 = 20;
pub const XI_ALL_MASTER_DEVICES: u16 = 1;

pub const screen_t = extern struct {
    root: window_t,
    default_colormap: colormap_t,
    white_pixel: u32,
    black_pixel: u32,
    current_input_masks: u32,
    width_in_pixels: u16,
    height_in_pixels: u16,
    width_in_millimeters: u16,
    height_in_millimeters: u16,
    min_installed_maps: u16,
    max_installed_maps: u16,
    root_visual: visualid_t,
    backing_stores: u8,
    save_unders: u8,
    root_depth: u8,
    allowed_depths_len: u8,
};

pub const screen_iterator_t = extern struct {
    data: ?*screen_t,
    rem: c_int,
    index: c_int,
};

pub const depth_t = extern struct {
    depth: u8,
    pad0: u8,
    visuals_len: u16,
    pad1: [4]u8,
};

pub const depth_iterator_t = extern struct {
    data: ?*depth_t,
    rem: c_int,
    index: c_int,
};

pub const visualtype_t = extern struct {
    visual_id: visualid_t,
    class: u8,
    bits_per_rgb_value: u8,
    colormap_entries: u16,
    red_mask: u32,
    green_mask: u32,
    blue_mask: u32,
    pad0: [4]u8,
};

pub const visualtype_iterator_t = extern struct {
    data: ?*visualtype_t,
    rem: c_int,
    index: c_int,
};

pub const generic_event_t = extern struct {
    response_type: u8,
    pad0: u8,
    sequence: u16,
    pad: [7]u32,
    full_sequence: u32,
};

pub const ge_generic_event_t = extern struct {
    response_type: u8,
    extension: u8,
    sequence: u16,
    length: u32,
    event_type: u16,
    pad0: [22]u8,
    full_sequence: u32,
};

pub const key_press_event_t = extern struct {
    response_type: u8,
    detail: u8,
    sequence: u16,
    time: timestamp_t,
    root: window_t,
    event: window_t,
    child: window_t,
    root_x: i16,
    root_y: i16,
    event_x: i16,
    event_y: i16,
    state: u16,
    same_screen: u8,
    pad0: u8,
};

pub const button_press_event_t = key_press_event_t;
pub const motion_notify_event_t = key_press_event_t;

pub const enter_notify_event_t = extern struct {
    response_type: u8,
    detail: u8,
    sequence: u16,
    time: timestamp_t,
    root: window_t,
    event: window_t,
    child: window_t,
    root_x: i16,
    root_y: i16,
    event_x: i16,
    event_y: i16,
    state: u16,
    mode: u8,
    same_screen_focus: u8,
};

pub const focus_in_event_t = extern struct {
    response_type: u8,
    detail: u8,
    sequence: u16,
    event: window_t,
    mode: u8,
    pad0: [3]u8,
};

pub const configure_notify_event_t = extern struct {
    response_type: u8,
    pad0: u8,
    sequence: u16,
    event: window_t,
    window: window_t,
    above_sibling: window_t,
    x: i16,
    y: i16,
    width: u16,
    height: u16,
    border_width: u16,
    override_redirect: u8,
    pad1: u8,
};

pub const expose_event_t = extern struct {
    response_type: u8,
    pad0: u8,
    sequence: u16,
    window: window_t,
    x: u16,
    y: u16,
    width: u16,
    height: u16,
    count: u16,
    pad1: [2]u8,
};

pub const property_notify_event_t = extern struct {
    response_type: u8,
    pad0: u8,
    sequence: u16,
    window: window_t,
    atom: atom_t,
    time: timestamp_t,
    state: u8,
    pad1: [3]u8,
};

pub const get_property_reply_t = extern struct {
    response_type: u8,
    format: u8,
    sequence: u16,
    length: u32,
    type_: atom_t,
    bytes_after: u32,
    value_len: u32,
    pad0: [12]u8,
};

pub const get_atom_name_reply_t = extern struct {
    response_type: u8,
    pad0: u8,
    sequence: u16,
    length: u32,
    name_len: u16,
    pad1: [22]u8,
};

pub const translate_coordinates_reply_t = extern struct {
    response_type: u8,
    same_screen: u8,
    sequence: u16,
    length: u32,
    child: window_t,
    dst_x: i16,
    dst_y: i16,
};

pub const selection_request_event_t = extern struct {
    response_type: u8,
    pad0: u8,
    sequence: u16,
    time: timestamp_t,
    owner: window_t,
    requestor: window_t,
    selection: atom_t,
    target: atom_t,
    property: atom_t,
};

pub const selection_notify_event_t = extern struct {
    response_type: u8,
    pad0: u8,
    sequence: u16,
    time: timestamp_t,
    requestor: window_t,
    selection: atom_t,
    target: atom_t,
    property: atom_t,
};

pub const client_message_event_t = extern struct {
    response_type: u8,
    format: u8,
    sequence: u16,
    window: window_t,
    type: atom_t,
    data: extern union {
        data8: [20]u8,
        data16: [10]u16,
        data32: [5]u32,
    },
};

pub const cookie_t = extern struct {
    sequence: u32,
};

pub const intern_atom_reply_t = extern struct {
    response_type: u8,
    pad0: u8,
    sequence: u16,
    length: u32,
    atom: atom_t,
};

pub const query_extension_reply_t = extern struct {
    response_type: u8,
    pad0: u8,
    sequence: u16,
    length: u32,
    present: u8,
    major_opcode: u8,
    first_event: u8,
    first_error: u8,
};

pub const xi_event_mask_t = extern struct {
    deviceid: u16,
    mask_len: u16,
    mask: u32,
};

pub const xi_fp3232_t = extern struct {
    integral: i32,
    frac: u32,

    pub fn toDouble(self: xi_fp3232_t) f64 {
        return @as(f64, @floatFromInt(self.integral)) + @as(f64, @floatFromInt(self.frac)) / 4294967296.0;
    }
};

pub const xi_device_event_t = extern struct {
    response_type: u8,
    extension: u8,
    sequence: u16,
    length: u32,
    event_type: u16,
    deviceid: u16,
    time: timestamp_t,
    detail: u32,
    root: window_t,
    event: window_t,
    child: window_t,
    full_sequence: u32,
    root_x: i32,
    root_y: i32,
    event_x: i32,
    event_y: i32,
};

pub const xi_raw_device_event_t = extern struct {
    response_type: u8,
    extension: u8,
    sequence: u16,
    length: u32,
    event_type: u16,
    deviceid: u16,
    time: timestamp_t,
    detail: u32,
    sourceid: u16,
    valuators_len: u16,
    flags: u32,
    pad0: [4]u8,
    full_sequence: u32,
};

pub const LibXcb = struct {
    dyn: std.DynLib,
    dyn_libc: std.DynLib,
    c_free: *const fn (?*anyopaque) callconv(.c) void,

    connect: *const fn (displayname: ?[*:0]const u8, screenp: ?*c_int) callconv(.c) ?*connection_t,
    disconnect: *const fn (c: *connection_t) callconv(.c) void,
    connection_has_error: *const fn (c: *connection_t) callconv(.c) c_int,
    get_file_descriptor: *const fn (c: *connection_t) callconv(.c) c_int,
    get_setup: *const fn (c: *connection_t) callconv(.c) *const setup_t,
    setup_roots_iterator: *const fn (r: *const setup_t) callconv(.c) screen_iterator_t,
    screen_next: *const fn (i: *screen_iterator_t) callconv(.c) void,
    screen_allowed_depths_iterator: *const fn (r: *const screen_t) callconv(.c) depth_iterator_t,
    depth_next: *const fn (i: *depth_iterator_t) callconv(.c) void,
    depth_visuals_iterator: *const fn (r: *const depth_t) callconv(.c) visualtype_iterator_t,
    visualtype_next: *const fn (i: *visualtype_iterator_t) callconv(.c) void,
    generate_id: *const fn (c: *connection_t) callconv(.c) u32,
    create_colormap: *const fn (c: *connection_t, alloc: u8, mid: colormap_t, window: window_t, visual: visualid_t) callconv(.c) cookie_t,
    free_colormap: *const fn (c: *connection_t, cmap: colormap_t) callconv(.c) cookie_t,
    create_window: *const fn (
        c: *connection_t,
        depth: u8,
        wid: window_t,
        parent: window_t,
        x: i16,
        y: i16,
        width: u16,
        height: u16,
        border_width: u16,
        _class: u16,
        visual: visualid_t,
        value_mask: u32,
        value_list: ?*const anyopaque,
    ) callconv(.c) cookie_t,
    destroy_window: *const fn (c: *connection_t, window: window_t) callconv(.c) cookie_t,
    map_window: *const fn (c: *connection_t, window: window_t) callconv(.c) cookie_t,
    flush: *const fn (c: *connection_t) callconv(.c) c_int,
    poll_for_event: *const fn (c: *connection_t) callconv(.c) ?*generic_event_t,
    intern_atom: *const fn (c: *connection_t, only_if_exists: u8, name_len: u16, name: [*]const u8) callconv(.c) cookie_t,
    intern_atom_reply: *const fn (c: *connection_t, cookie: cookie_t, e: ?*?*anyopaque) callconv(.c) ?*intern_atom_reply_t,
    change_property: *const fn (
        c: *connection_t,
        mode: u8,
        window: window_t,
        property: atom_t,
        type_: atom_t,
        format: u8,
        data_len: u32,
        data: ?*const anyopaque,
    ) callconv(.c) cookie_t,
    send_event: *const fn (c: *connection_t, propagate: u8, destination: window_t, event_mask: u32, event: *const anyopaque) callconv(.c) cookie_t,
    query_extension: *const fn (c: *connection_t, name_len: u16, name: [*]const u8) callconv(.c) cookie_t,
    query_extension_reply: *const fn (c: *connection_t, cookie: cookie_t, e: ?*?*anyopaque) callconv(.c) ?*query_extension_reply_t,
    get_property: *const fn (c: *connection_t, delete: u8, window: window_t, property: atom_t, type_: atom_t, long_offset: u32, long_length: u32) callconv(.c) cookie_t,
    get_property_reply: *const fn (c: *connection_t, cookie: cookie_t, e: ?*?*anyopaque) callconv(.c) ?*get_property_reply_t,
    get_property_value: *const fn (r: *const get_property_reply_t) callconv(.c) ?*anyopaque,
    get_property_value_length: *const fn (r: *const get_property_reply_t) callconv(.c) c_int,
    open_font: *const fn (c: *connection_t, fid: font_t, name_len: u16, name: [*]const u8) callconv(.c) cookie_t,
    close_font: *const fn (c: *connection_t, font: font_t) callconv(.c) cookie_t,
    create_glyph_cursor: *const fn (
        c: *connection_t,
        cid: cursor_t,
        source_font: font_t,
        mask_font: font_t,
        source_char: u16,
        mask_char: u16,
        fore_r: u16,
        fore_g: u16,
        fore_b: u16,
        back_r: u16,
        back_g: u16,
        back_b: u16,
    ) callconv(.c) cookie_t,
    create_pixmap: *const fn (c: *connection_t, depth: u8, pid: pixmap_t, drawable: window_t, width: u16, height: u16) callconv(.c) cookie_t,
    free_pixmap: *const fn (c: *connection_t, pixmap: pixmap_t) callconv(.c) cookie_t,
    create_cursor: *const fn (
        c: *connection_t,
        cid: cursor_t,
        source: pixmap_t,
        mask: pixmap_t,
        fore_r: u16,
        fore_g: u16,
        fore_b: u16,
        back_r: u16,
        back_g: u16,
        back_b: u16,
        x: u16,
        y: u16,
    ) callconv(.c) cookie_t,
    free_cursor: *const fn (c: *connection_t, cursor: cursor_t) callconv(.c) cookie_t,
    change_window_attributes: *const fn (c: *connection_t, window: window_t, value_mask: u32, value_list: ?*const anyopaque) callconv(.c) cookie_t,
    grab_pointer: *const fn (
        c: *connection_t,
        owner_events: u8,
        grab_window: window_t,
        event_mask: u16,
        pointer_mode: u8,
        keyboard_mode: u8,
        confine_to: window_t,
        cursor: cursor_t,
        time: timestamp_t,
    ) callconv(.c) cookie_t,
    ungrab_pointer: *const fn (c: *connection_t, time: timestamp_t) callconv(.c) cookie_t,
    set_selection_owner: *const fn (c: *connection_t, owner: window_t, selection: atom_t, time: timestamp_t) callconv(.c) cookie_t,
    convert_selection: *const fn (c: *connection_t, requestor: window_t, selection: atom_t, target: atom_t, property: atom_t, time: timestamp_t) callconv(.c) cookie_t,
    translate_coordinates: *const fn (c: *connection_t, src_window: window_t, dst_window: window_t, src_x: i16, src_y: i16) callconv(.c) cookie_t,
    translate_coordinates_reply: *const fn (c: *connection_t, cookie: cookie_t, e: ?*?*anyopaque) callconv(.c) ?*translate_coordinates_reply_t,
    get_atom_name: *const fn (c: *connection_t, atom: atom_t) callconv(.c) cookie_t,
    get_atom_name_reply: *const fn (c: *connection_t, cookie: cookie_t, e: ?*?*anyopaque) callconv(.c) ?*get_atom_name_reply_t,
    get_atom_name_name: *const fn (r: *const get_atom_name_reply_t) callconv(.c) [*]const u8,
    get_atom_name_name_length: *const fn (r: *const get_atom_name_reply_t) callconv(.c) c_int,
    create_gc: *const fn (c: *connection_t, cid: gcontext_t, drawable: window_t, value_mask: u32, value_list: ?*const anyopaque) callconv(.c) cookie_t,
    free_gc: *const fn (c: *connection_t, gc: gcontext_t) callconv(.c) cookie_t,
    put_image: *const fn (
        c: *connection_t,
        format: u8,
        drawable: window_t,
        gc: gcontext_t,
        width: u16,
        height: u16,
        dst_x: i16,
        dst_y: i16,
        left_pad: u8,
        depth: u8,
        data_len: u32,
        data: [*]const u8,
    ) callconv(.c) cookie_t,

    pub fn load() !LibXcb {
        var dyn = std.DynLib.open("libxcb.so.1") catch
            try std.DynLib.open("libxcb.so");
        errdefer dyn.close();

        var dyn_libc = std.DynLib.open("libc.so.6") catch
            try std.DynLib.open("libc.so");
        errdefer dyn_libc.close();

        const c_free = dyn_libc.lookup(*const fn (?*anyopaque) callconv(.c) void, "free") orelse return error.SymbolNotFound;

        var self: LibXcb = undefined;
        self.dyn = dyn;
        self.dyn_libc = dyn_libc;
        self.c_free = c_free;
        try dynlib.populateSymbols(&self, &dyn, "xcb_");
        return self;
    }

    pub fn unload(self: *LibXcb) void {
        self.dyn_libc.close();
        self.dyn.close();
    }
};

pub const LibXcbXinput = struct {
    dyn: std.DynLib,
    xi_select_events: *const fn (c: *connection_t, window: window_t, num_mask: u16, masks: *const xi_event_mask_t) callconv(.c) cookie_t,

    pub fn load() ?LibXcbXinput {
        var dyn = std.DynLib.open("libxcb-xinput.so.0") catch
            std.DynLib.open("libxcb-xinput.so") catch return null;
        var self: LibXcbXinput = undefined;
        self.dyn = dyn;
        dynlib.populateSymbols(&self, &dyn, "xcb_input_") catch {
            dyn.close();
            return null;
        };
        return self;
    }

    pub fn unload(self: *LibXcbXinput) void {
        self.dyn.close();
    }
};

test "XCB C-ABI struct sizes" {
    try std.testing.expectEqual(@as(usize, 36), @sizeOf(generic_event_t));
    try std.testing.expectEqual(@as(usize, 36), @sizeOf(ge_generic_event_t));
    try std.testing.expectEqual(@as(usize, 32), @sizeOf(client_message_event_t));
}

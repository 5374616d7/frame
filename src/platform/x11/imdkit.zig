const std = @import("std");
const dynlib = @import("../dynlib.zig");
const xcb = @import("abi.zig");

pub const xcb_xim_t = opaque {};
pub const xcb_xic_t = u32;

pub const xcb_point_t = extern struct {
    x: i16,
    y: i16,
};

pub const xcb_xim_nested_list = extern struct {
    data: ?[*]u8,
    length: usize,
};

pub const xcb_im_preedit_draw_fr_t = extern struct {
    input_method_ID: u16,
    input_context_ID: u16,
    caret: u32,
    chg_first: u32,
    chg_length: u32,
    status: u32,
    length_of_preedit_string: u16,
    preedit_string: ?[*]const u8,
    feedback_size: u32,
    feedback_items: ?[*]u32,
};

pub const xcb_xim_im_callback = extern struct {
    set_event_mask: ?*const fn (?*xcb_xim_t, xcb_xic_t, u32, u32, ?*anyopaque) callconv(.c) void = null,
    forward_event: ?*const fn (?*xcb_xim_t, xcb_xic_t, *xcb.key_press_event_t, ?*anyopaque) callconv(.c) void = null,
    commit_string: ?*const fn (?*xcb_xim_t, xcb_xic_t, u32, ?[*]const u8, u32, ?*u32, usize, ?*anyopaque) callconv(.c) void = null,
    geometry: ?*const anyopaque = null,
    preedit_start: ?*const fn (?*xcb_xim_t, xcb_xic_t, ?*anyopaque) callconv(.c) void = null,
    preedit_draw: ?*const fn (?*xcb_xim_t, xcb_xic_t, *xcb_im_preedit_draw_fr_t, ?*anyopaque) callconv(.c) void = null,
    preedit_caret: ?*const anyopaque = null,
    preedit_done: ?*const fn (?*xcb_xim_t, xcb_xic_t, ?*anyopaque) callconv(.c) void = null,
    status_start: ?*const anyopaque = null,
    status_draw_text: ?*const anyopaque = null,
    status_draw_bitmap: ?*const anyopaque = null,
    status_done: ?*const anyopaque = null,
    sync: ?*const anyopaque = null,
    disconnected: ?*const fn (?*xcb_xim_t, ?*anyopaque) callconv(.c) void = null,
};

pub const XIM_PREEDIT_NOTHING: u32 = 0x0008;
pub const XIM_STATUS_NOTHING: u32 = 0x0400;
pub const XIM_PREEDIT_CALLBACKS: u32 = 0x0004;

pub const LibImdkit = struct {
    dyn: std.DynLib,

    create: *const fn (conn: *xcb.connection_t, screen_id: c_int, imname: ?[*:0]const u8) callconv(.c) ?*xcb_xim_t,
    destroy: *const fn (im: *xcb_xim_t) callconv(.c) void,
    set_use_utf8_string: *const fn (im: *xcb_xim_t, enable: bool) callconv(.c) void,
    open: *const fn (im: *xcb_xim_t, cb: ?*const fn (?*xcb_xim_t, ?*anyopaque) callconv(.c) void, auto_connect: bool, user_data: ?*anyopaque) callconv(.c) bool,
    close: *const fn (im: *xcb_xim_t) callconv(.c) void,
    set_im_callback: *const fn (im: *xcb_xim_t, callbacks: *const xcb_xim_im_callback, user_data: ?*anyopaque) callconv(.c) void,
    filter_event: *const fn (im: *xcb_xim_t, event: *xcb.generic_event_t) callconv(.c) bool,
    create_ic: *const fn (im: *xcb_xim_t, cb: ?*const fn (?*xcb_xim_t, xcb_xic_t, ?*anyopaque) callconv(.c) void, user_data: ?*anyopaque, ...) callconv(.c) bool,
    destroy_ic: *const fn (im: *xcb_xim_t, ic: xcb_xic_t, cb: ?*const anyopaque, user_data: ?*anyopaque) callconv(.c) bool,
    set_ic_focus: *const fn (im: *xcb_xim_t, ic: xcb_xic_t) callconv(.c) bool,
    unset_ic_focus: *const fn (im: *xcb_xim_t, ic: xcb_xic_t) callconv(.c) bool,
    create_nested_list: *const fn (im: *xcb_xim_t, ...) callconv(.c) xcb_xim_nested_list,
    set_ic_values: *const fn (im: *xcb_xim_t, ic: xcb_xic_t, cb: ?*const anyopaque, user_data: ?*anyopaque, ...) callconv(.c) bool,

    pub fn load() ?LibImdkit {
        var dyn = std.DynLib.open("libxcb-imdkit.so.1") catch
            std.DynLib.open("libxcb-imdkit.so") catch return null;
        var self: LibImdkit = undefined;
        self.dyn = dyn;
        dynlib.populateSymbols(&self, &dyn, "xcb_xim_") catch {
            dyn.close();
            return null;
        };
        return self;
    }

    pub fn unload(self: *LibImdkit) void {
        self.dyn.close();
    }
};

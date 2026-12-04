const std = @import("std");
const events = @import("../events.zig");
const dynlib = @import("dynlib.zig");

pub const xkb_context = opaque {};
pub const xkb_keymap = opaque {};
pub const xkb_state = opaque {};

pub const XKB_KEYMAP_FORMAT_TEXT_V1: u32 = 1;
pub const XKB_STATE_MODS_EFFECTIVE: u32 = 1 << 3;
pub const XKB_KEY_UP: u32 = 0;
pub const XKB_KEY_DOWN: u32 = 1;

pub const LibXkb = struct {
    dyn: std.DynLib,
    context_new: *const fn (flags: u32) callconv(.c) ?*xkb_context,
    context_unref: *const fn (ctx: *xkb_context) callconv(.c) void,
    keymap_new_from_string: *const fn (ctx: *xkb_context, string: [*:0]const u8, format: u32, flags: u32) callconv(.c) ?*xkb_keymap,
    keymap_unref: *const fn (keymap: *xkb_keymap) callconv(.c) void,
    state_new: *const fn (keymap: *xkb_keymap) callconv(.c) ?*xkb_state,
    state_unref: *const fn (state: *xkb_state) callconv(.c) void,
    state_update_mask: *const fn (
        state: *xkb_state,
        depressed_mods: u32,
        latched_mods: u32,
        locked_mods: u32,
        depressed_layout: u32,
        latched_layout: u32,
        locked_layout: u32,
    ) callconv(.c) u32,
    state_update_key: *const fn (state: *xkb_state, key: u32, direction: u32) callconv(.c) u32,
    state_key_get_one_sym: *const fn (state: *xkb_state, key: u32) callconv(.c) u32,
    state_key_get_utf8: *const fn (state: *xkb_state, key: u32, buffer: [*]u8, size: usize) callconv(.c) c_int,
    state_mod_name_is_active: *const fn (state: *xkb_state, name: [*:0]const u8, type_: u32) callconv(.c) c_int,
    keymap_key_repeats: *const fn (keymap: *xkb_keymap, key: u32) callconv(.c) c_int,

    pub fn load() !LibXkb {
        var dyn = std.DynLib.open("libxkbcommon.so.0") catch
            try std.DynLib.open("libxkbcommon.so");
        errdefer dyn.close();

        var self: LibXkb = undefined;
        self.dyn = dyn;
        try dynlib.populateSymbols(&self, &dyn, "xkb_");
        return self;
    }

    pub fn unload(self: *LibXkb) void {
        self.dyn.close();
    }
};

pub const LibXkbX11 = struct {
    dyn: std.DynLib,
    setup_xkb_extension: *const fn (
        conn: *anyopaque,
        major: u16,
        minor: u16,
        flags: u32,
        major_out: ?*u16,
        minor_out: ?*u16,
        base_event_out: ?*u8,
        base_error_out: ?*u8,
    ) callconv(.c) c_int,
    get_core_keyboard_device_id: *const fn (conn: *anyopaque) callconv(.c) i32,
    keymap_new_from_device: *const fn (ctx: *xkb_context, conn: *anyopaque, device_id: i32, flags: u32) callconv(.c) ?*xkb_keymap,
    state_new_from_device: *const fn (keymap: *xkb_keymap, conn: *anyopaque, device_id: i32) callconv(.c) ?*xkb_state,

    pub fn load() !LibXkbX11 {
        var dyn = std.DynLib.open("libxkbcommon-x11.so.0") catch
            try std.DynLib.open("libxkbcommon-x11.so");
        errdefer dyn.close();

        var self: LibXkbX11 = undefined;
        self.dyn = dyn;
        try dynlib.populateSymbols(&self, &dyn, "xkb_x11_");
        return self;
    }

    pub fn unload(self: *LibXkbX11) void {
        self.dyn.close();
    }
};

pub const XkbContext = struct {
    lib: ?LibXkb = null,
    ctx: ?*xkb_context = null,
    keymap: ?*xkb_keymap = null,
    state: ?*xkb_state = null,

    pub fn init() XkbContext {
        var lib = LibXkb.load() catch return .{};
        const ctx = lib.context_new(0) orelse {
            lib.unload();
            return .{};
        };
        return .{
            .lib = lib,
            .ctx = ctx,
        };
    }

    pub fn deinit(self: *XkbContext) void {
        if (self.lib) |*lib| {
            if (self.state) |st| lib.state_unref(st);
            if (self.keymap) |km| lib.keymap_unref(km);
            if (self.ctx) |c| lib.context_unref(c);
            lib.unload();
        }
        self.* = .{};
    }

    pub fn loadKeymapFromFd(self: *XkbContext, fd: std.posix.fd_t, size: u32) void {
        const lib = &(self.lib orelse return);
        const ctx = self.ctx orelse return;
        if (size == 0) return;

        const map = std.posix.mmap(
            null,
            size,
            .{ .READ = true },
            .{ .TYPE = .PRIVATE },
            fd,
            0,
        ) catch return;
        defer std.posix.munmap(map);

        const cstr: [*:0]const u8 = @ptrCast(map.ptr);
        const new_keymap = lib.keymap_new_from_string(ctx, cstr, XKB_KEYMAP_FORMAT_TEXT_V1, 0) orelse return;
        const new_state = lib.state_new(new_keymap) orelse {
            lib.keymap_unref(new_keymap);
            return;
        };

        if (self.state) |st| lib.state_unref(st);
        if (self.keymap) |km| lib.keymap_unref(km);
        self.keymap = new_keymap;
        self.state = new_state;
    }

    pub fn updateMask(
        self: *XkbContext,
        depressed_mods: u32,
        latched_mods: u32,
        locked_mods: u32,
        depressed_layout: u32,
        latched_layout: u32,
        locked_layout: u32,
    ) void {
        const lib = &(self.lib orelse return);
        const st = self.state orelse return;
        _ = lib.state_update_mask(st, depressed_mods, latched_mods, locked_mods, depressed_layout, latched_layout, locked_layout);
    }

    pub fn modifiers(self: *const XkbContext) events.Modifiers {
        const lib = &(self.lib orelse return .{});
        const st = self.state orelse return .{};
        return .{
            .shift = lib.state_mod_name_is_active(st, "Shift", XKB_STATE_MODS_EFFECTIVE) > 0,
            .ctrl = lib.state_mod_name_is_active(st, "Control", XKB_STATE_MODS_EFFECTIVE) > 0,
            .alt = lib.state_mod_name_is_active(st, "Mod1", XKB_STATE_MODS_EFFECTIVE) > 0,
            .super = lib.state_mod_name_is_active(st, "Mod4", XKB_STATE_MODS_EFFECTIVE) > 0,
            .caps_lock = lib.state_mod_name_is_active(st, "Lock", XKB_STATE_MODS_EFFECTIVE) > 0,
            .num_lock = lib.state_mod_name_is_active(st, "Mod2", XKB_STATE_MODS_EFFECTIVE) > 0,
        };
    }

    pub fn translateKey(self: *XkbContext, xkb_keycode: u32, pressed: bool) struct {
        keysym: u32,
        utf8_len: u8,
        utf8_buf: [16]u8,
    } {
        var out_buf: [16]u8 = @splat(0);
        const lib = &(self.lib orelse return .{ .keysym = 0, .utf8_len = 0, .utf8_buf = out_buf });
        const st = self.state orelse return .{ .keysym = 0, .utf8_len = 0, .utf8_buf = out_buf };

        const sym = lib.state_key_get_one_sym(st, xkb_keycode);
        var utf8_len: u8 = 0;
        if (pressed) {
            const n = lib.state_key_get_utf8(st, xkb_keycode, &out_buf, out_buf.len);
            if (n > 0) {
                utf8_len = @intCast(@min(@as(usize, @intCast(n)), out_buf.len));
            }
        }
        return .{
            .keysym = sym,
            .utf8_len = utf8_len,
            .utf8_buf = out_buf,
        };
    }
};

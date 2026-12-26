const std = @import("std");
const dynlib = @import("../dynlib.zig");

pub const wl_proxy = opaque {};
pub const wl_display_raw = opaque {};

pub const WL_MARSHAL_FLAG_DESTROY: u32 = 1 << 0;

pub const wl_fixed_t = i32;

pub fn fixedToDouble(f: wl_fixed_t) f64 {
    return @as(f64, @floatFromInt(f)) / 256.0;
}

pub const wl_array = extern struct {
    size: usize,
    alloc: usize,
    data: ?*anyopaque,

    pub fn slice(self: *const wl_array, comptime T: type) []const T {
        if (self.data == null or self.size == 0) return &.{};
        const ptr: [*]const T = @ptrCast(@alignCast(self.data));
        return ptr[0 .. self.size / @sizeOf(T)];
    }
};

pub const wl_message = extern struct {
    name: [*:0]const u8,
    signature: [*:0]const u8,
    types: ?[*]const ?*const wl_interface,
};

pub const wl_interface = extern struct {
    name: [*:0]const u8,
    version: c_int,
    method_count: c_int,
    methods: ?[*]const wl_message,
    event_count: c_int,
    events: ?[*]const wl_message,
};

pub const wl_argument = extern union {
    i: i32,
    u: u32,
    f: wl_fixed_t,
    s: ?[*:0]const u8,
    o: ?*anyopaque,
    n: u32,
    a: ?*wl_array,
    h: i32,
};

pub const LibWayland = struct {
    dyn: std.DynLib,

    display_connect: *const fn (name: ?[*:0]const u8) callconv(.c) ?*wl_display_raw,
    display_disconnect: *const fn (display: *wl_display_raw) callconv(.c) void,
    display_get_fd: *const fn (display: *wl_display_raw) callconv(.c) c_int,
    display_flush: *const fn (display: *wl_display_raw) callconv(.c) c_int,
    display_roundtrip: *const fn (display: *wl_display_raw) callconv(.c) c_int,
    display_dispatch: *const fn (display: *wl_display_raw) callconv(.c) c_int,
    display_dispatch_pending: *const fn (display: *wl_display_raw) callconv(.c) c_int,
    display_prepare_read: *const fn (display: *wl_display_raw) callconv(.c) c_int,
    display_read_events: *const fn (display: *wl_display_raw) callconv(.c) c_int,
    display_cancel_read: *const fn (display: *wl_display_raw) callconv(.c) void,
    display_get_error: *const fn (display: *wl_display_raw) callconv(.c) c_int,

    proxy_marshal_array_flags: *const fn (
        proxy: *wl_proxy,
        opcode: u32,
        interface: ?*const wl_interface,
        version: u32,
        flags: u32,
        args: ?[*]wl_argument,
    ) callconv(.c) ?*wl_proxy,
    proxy_add_listener: *const fn (
        proxy: *wl_proxy,
        implementation: [*]const ?*const anyopaque,
        data: ?*anyopaque,
    ) callconv(.c) c_int,
    proxy_destroy: *const fn (proxy: *wl_proxy) callconv(.c) void,
    proxy_get_version: *const fn (proxy: *wl_proxy) callconv(.c) u32,

    pub fn load() !LibWayland {
        var dyn = std.DynLib.open("libwayland-client.so.0") catch
            try std.DynLib.open("libwayland-client.so");
        errdefer dyn.close();

        var self: LibWayland = undefined;
        self.dyn = dyn;

        try dynlib.populateSymbols(&self, &dyn, "wl_");

        return self;
    }

    pub fn unload(self: *LibWayland) void {
        self.dyn.close();
    }
};

test "Wayland C-ABI struct sizes" {
    try std.testing.expectEqual(@sizeOf(usize) * 3, @sizeOf(wl_array));
    try std.testing.expectEqual(@sizeOf(usize) * 3, @sizeOf(wl_message));
    try std.testing.expectEqual(@sizeOf(usize), @sizeOf(wl_argument));
}

test "every message with an object argument has a table of types" {
    // libwayland reads it without checking, at the latest with WAYLAND_DEBUG=1.
    @setEvalBranchQuota(100_000);
    const protocols = @import("protocols.zig");
    inline for (comptime std.meta.declarations(protocols)) |namespace| {
        if (comptime std.mem.eql(u8, namespace, "abi")) continue;
        const ns = @field(protocols, namespace);
        inline for (comptime std.meta.declarations(ns)) |name| {
            const interface: *const wl_interface = &@field(ns, name).interface;
            const lists = [_]struct { ?[*]const wl_message, c_int }{
                .{ interface.methods, interface.method_count },
                .{ interface.events, interface.event_count },
            };
            for (lists) |list| {
                const messages = (list[0] orelse continue)[0..@intCast(list[1])];
                for (messages) |m| {
                    if (std.mem.findAny(u8, std.mem.span(m.signature), "no") == null) continue;
                    if (m.types == null) {
                        std.debug.print("{s}.{s} has no types\n", .{ interface.name, m.name });
                        return error.MissingTypes;
                    }
                }
            }
        }
    }
}

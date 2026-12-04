const std = @import("std");

pub const Window = @import("window.zig").Window;

pub const Backend = enum {
    auto,
    wayland,
    x11,
};

pub const DecorationMode = enum {
    prefer_server,
    force_client,
    none,
};

pub const Size = struct {
    width: u32,
    height: u32,
};

pub const WindowId = u64;

pub const RawWindowHandle = union(enum) {
    wayland: struct {
        display: *anyopaque,
        surface: *anyopaque,
    },
    x11: struct {
        connection: *anyopaque,
        screen_number: c_int,
        window: u32,
        visual_id: u32,
    },
};

pub const GlobalHook = *const fn (
    ctx: *anyopaque,
    registry: *anyopaque,
    name: u32,
    interface: []const u8,
    version: u32,
) void;

pub const GlobalRemoveHook = *const fn (
    ctx: *anyopaque,
    registry: *anyopaque,
    name: u32,
) void;

pub const X11RawEventHook = *const fn (
    ctx: *anyopaque,
    event: *const anyopaque,
) bool;

pub const WaylandConfig = struct {
    on_global: ?GlobalHook = null,
    on_global_remove: ?GlobalRemoveHook = null,
    on_global_ctx: ?*anyopaque = null,
};

pub const X11Config = struct {
    on_raw_event: ?X11RawEventHook = null,
    on_raw_event_ctx: ?*anyopaque = null,
};

pub const DisplayConfig = struct {
    backend: Backend = .auto,
    wayland: WaylandConfig = .{},
    x11: X11Config = .{},
};

pub const WindowConfig = struct {
    title: [:0]const u8 = "frame",
    size: Size = .{ .width = 800, .height = 600 },
    app_id: ?[:0]const u8 = null,
    decorations: DecorationMode = .prefer_server,
    csd_fallback: bool = true,
    transparent: bool = false,
    resizable: bool = true,
    min_size: ?Size = null,
    max_size: ?Size = null,
    parent: ?Window = null,
    activation_token: ?[:0]const u8 = null,
};

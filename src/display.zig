const std = @import("std");
const types = @import("types.zig");
const events = @import("events.zig");
const Window = @import("window.zig").Window;

const WaylandDisplay = @import("platform/wayland/WaylandDisplay.zig").WaylandDisplay;
const X11Display = @import("platform/x11/X11Display.zig").X11Display;

pub const Display = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        createWindow: *const fn (ptr: *anyopaque, config: types.WindowConfig) anyerror!Window,
        nextEvent: *const fn (ptr: *anyopaque) anyerror!?events.Event,
        pollEvent: *const fn (ptr: *anyopaque) ?events.Event,
        fd: *const fn (ptr: *anyopaque) std.posix.fd_t,
        dispatch: *const fn (ptr: *anyopaque) anyerror!usize,
        flush: *const fn (ptr: *anyopaque) anyerror!void,
        deinit: *const fn (ptr: *anyopaque) void,
    };

    pub fn init(allocator: std.mem.Allocator, config: types.DisplayConfig) !Display {
        return switch (config.backend) {
            .wayland => (try WaylandDisplay.init(allocator, config.wayland)).asDisplay(),
            .x11 => (try X11Display.init(allocator, config.x11)).asDisplay(),
            .auto => {
                if (WaylandDisplay.init(allocator, config.wayland)) |wl_disp| {
                    return wl_disp.asDisplay();
                } else |_| {
                    return (try X11Display.init(allocator, config.x11)).asDisplay();
                }
            },
        };
    }

    pub fn deinit(self: Display) void {
        self.vtable.deinit(self.ptr);
    }

    pub fn createWindow(self: Display, config: types.WindowConfig) !Window {
        return self.vtable.createWindow(self.ptr, config);
    }

    pub fn nextEvent(self: Display) !?events.Event {
        return self.vtable.nextEvent(self.ptr);
    }

    pub fn pollEvent(self: Display) ?events.Event {
        return self.vtable.pollEvent(self.ptr);
    }

    pub fn fd(self: Display) std.posix.fd_t {
        return self.vtable.fd(self.ptr);
    }

    pub fn dispatch(self: Display) !usize {
        return self.vtable.dispatch(self.ptr);
    }

    pub fn flush(self: Display) !void {
        return self.vtable.flush(self.ptr);
    }

    /// Layer 3 zero-cost typed downcast to a concrete backend display (e.g. `WaylandDisplay`, `X11Display`).
    pub fn as(self: Display, comptime T: type) ?*T {
        if (self.vtable != &T.vtable) return null;
        return @ptrCast(@alignCast(self.ptr));
    }
};

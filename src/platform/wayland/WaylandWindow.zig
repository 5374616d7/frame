const std = @import("std");
const types = @import("../../types.zig");
const Window = @import("../../window.zig").Window;
const protocols = @import("protocols.zig");
const csd_mod = @import("csd.zig");

const wl = protocols.wl;
const xdg = protocols.xdg;
const zxdg = protocols.zxdg;

const WaylandDisplay = @import("WaylandDisplay.zig").WaylandDisplay;

pub const WaylandWindow = struct {
    allocator: std.mem.Allocator,
    display: *WaylandDisplay,
    window_id: types.WindowId,

    // Layer 3 direct protocol proxies
    surface: *wl.Surface,
    xdg_surface: *xdg.Surface,
    xdg_toplevel: *xdg.Toplevel,
    decoration: ?*zxdg.ToplevelDecorationV1 = null,

    csd: ?csd_mod.CsdFallback = null,
    csd_fallback_enabled: bool = true,
    decorations_mode: types.DecorationMode = .prefer_server,

    logical_size: types.Size,
    pending_size: types.Size,
    scale_factor: i32 = 1,
    resizable: bool = true,
    configured: bool = false,
    redraw_pending: bool = false,
    frame_callback: ?*wl.Callback = null,

    pub const vtable = Window.VTable{
        .id = vtId,
        .rawHandle = vtRawHandle,
        .size = vtSize,
        .requestRedraw = vtRequestRedraw,
        .setTitle = vtSetTitle,
        .setMinSize = vtSetMinSize,
        .setMaxSize = vtSetMaxSize,
        .setResizable = vtSetResizable,
        .setParent = vtSetParent,
        .activate = vtActivate,
        .deinit = vtDeinit,
    };

    pub fn asWindow(self: *WaylandWindow) Window {
        return .{
            .ptr = self,
            .vtable = &vtable,
        };
    }

    pub fn init(display: *WaylandDisplay, window_id: types.WindowId, config: types.WindowConfig) !*WaylandWindow {
        const lib = &display.lib;
        const surface = display.compositor.createSurface(lib) orelse return error.WaylandObjectCreationFailed;
        errdefer surface.destroy(lib);

        const xdg_surface = display.xdg_wm_base.getXdgSurface(lib, surface) orelse return error.WaylandObjectCreationFailed;
        errdefer xdg_surface.destroy(lib);

        const xdg_toplevel = xdg_surface.getToplevel(lib) orelse return error.WaylandObjectCreationFailed;
        errdefer xdg_toplevel.destroy(lib);

        const self = try display.allocator.create(WaylandWindow);
        errdefer display.allocator.destroy(self);

        self.* = .{
            .allocator = display.allocator,
            .display = display,
            .window_id = window_id,
            .surface = surface,
            .xdg_surface = xdg_surface,
            .xdg_toplevel = xdg_toplevel,
            .csd_fallback_enabled = config.csd_fallback,
            .decorations_mode = config.decorations,
            .logical_size = config.size,
            .pending_size = config.size,
            .resizable = config.resizable,
        };

        xdg_surface.addListener(lib, &xdg_surface_listener, self);
        xdg_toplevel.addListener(lib, &xdg_toplevel_listener, self);

        xdg_toplevel.setTitle(lib, config.title.ptr);
        if (config.app_id) |app_id| {
            xdg_toplevel.setAppId(lib, app_id.ptr);
        }
        if (config.parent) |parent_win| {
            if (parent_win.as(WaylandWindow)) |pw| {
                xdg_toplevel.setParent(lib, pw.xdg_toplevel);
            }
        }
        self.applySizeConstraints(config.min_size, config.max_size, config.resizable);

        if (config.decorations != .none) {
            if (display.decoration_manager) |dm| {
                if (dm.getToplevelDecoration(lib, xdg_toplevel)) |dec| {
                    self.decoration = dec;
                    dec.addListener(lib, &decoration_listener, self);
                    const mode: u32 = switch (config.decorations) {
                        .prefer_server => zxdg.ToplevelDecorationV1.MODE_SERVER_SIDE,
                        .force_client => zxdg.ToplevelDecorationV1.MODE_CLIENT_SIDE,
                        .none => unreachable,
                    };
                    dec.setMode(lib, mode);
                }
            }
        }

        if (config.decorations == .force_client or (config.decorations == .prefer_server and display.decoration_manager == null)) {
            self.ensureCsd(true);
        }

        if (config.activation_token) |token| {
            if (display.activation) |act| {
                act.activate(lib, token.ptr, surface);
            }
        }

        surface.commit(lib);
        _ = lib.display_roundtrip(@ptrCast(display.display));

        return self;
    }

    pub fn deinit(self: *WaylandWindow) void {
        const lib = &self.display.lib;
        self.display.removeWindow(self);

        if (self.frame_callback) |cb| cb.destroy(lib);
        if (self.csd) |*csd| csd.deinit();
        if (self.decoration) |dec| dec.destroy(lib);
        self.xdg_toplevel.destroy(lib);
        self.xdg_surface.destroy(lib);
        self.surface.destroy(lib);

        const alloc = self.allocator;
        alloc.destroy(self);
    }

    fn ensureCsd(self: *WaylandWindow, visible: bool) void {
        if (!self.csd_fallback_enabled or self.decorations_mode == .none) return;
        const sub = self.display.subcompositor orelse return;
        const shm = self.display.shm orelse return;

        if (self.csd == null and visible) {
            self.csd = csd_mod.CsdFallback.init(
                &self.display.lib,
                self.display.compositor,
                sub,
                shm,
                self.surface,
            ) catch null;
        }
        if (self.csd) |*csd| {
            csd.setVisible(visible, self.logical_size.width);
        }
    }

    fn applySizeConstraints(self: *WaylandWindow, min_size: ?types.Size, max_size: ?types.Size, resizable: bool) void {
        const lib = &self.display.lib;
        if (!resizable) {
            const w: i32 = @intCast(self.logical_size.width);
            const h: i32 = @intCast(self.logical_size.height);
            self.xdg_toplevel.setMinSize(lib, w, h);
            self.xdg_toplevel.setMaxSize(lib, w, h);
            return;
        }
        if (min_size) |mn| {
            self.xdg_toplevel.setMinSize(lib, @intCast(mn.width), @intCast(mn.height));
        } else {
            self.xdg_toplevel.setMinSize(lib, 0, 0);
        }
        if (max_size) |mx| {
            self.xdg_toplevel.setMaxSize(lib, @intCast(mx.width), @intCast(mx.height));
        } else {
            self.xdg_toplevel.setMaxSize(lib, 0, 0);
        }
    }

    // VTable implementations //

    fn vtId(ptr: *anyopaque) types.WindowId {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        return self.window_id;
    }

    fn vtRawHandle(ptr: *anyopaque) types.RawWindowHandle {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        return .{
            .wayland = .{
                .display = self.display.display,
                .surface = self.surface,
            },
        };
    }

    fn vtSize(ptr: *anyopaque) types.Size {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        return self.logical_size;
    }

    fn vtRequestRedraw(ptr: *anyopaque) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        if (self.redraw_pending) return;
        self.redraw_pending = true;
        if (self.frame_callback == null) {
            const lib = &self.display.lib;
            if (self.surface.frame(lib)) |cb| {
                self.frame_callback = cb;
                cb.addListener(lib, &frame_cb_listener, self);
                self.surface.commit(lib);
            } else {
                self.display.events.push(.{ .redraw_requested = self.window_id });
            }
        }
    }

    fn vtSetTitle(ptr: *anyopaque, title: [:0]const u8) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        self.xdg_toplevel.setTitle(&self.display.lib, title.ptr);
    }

    fn vtSetMinSize(ptr: *anyopaque, min: ?types.Size) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        if (min) |m| {
            self.xdg_toplevel.setMinSize(&self.display.lib, @intCast(m.width), @intCast(m.height));
        } else {
            self.xdg_toplevel.setMinSize(&self.display.lib, 0, 0);
        }
    }

    fn vtSetMaxSize(ptr: *anyopaque, max: ?types.Size) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        if (max) |m| {
            self.xdg_toplevel.setMaxSize(&self.display.lib, @intCast(m.width), @intCast(m.height));
        } else {
            self.xdg_toplevel.setMaxSize(&self.display.lib, 0, 0);
        }
    }

    fn vtSetResizable(ptr: *anyopaque, resizable: bool) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        self.resizable = resizable;
        self.applySizeConstraints(null, null, resizable);
    }

    fn vtSetParent(ptr: *anyopaque, parent: ?Window) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        const p_toplevel: ?*xdg.Toplevel = if (parent) |p| blk: {
            if (p.as(WaylandWindow)) |pw| break :blk pw.xdg_toplevel;
            break :blk null;
        } else null;
        self.xdg_toplevel.setParent(&self.display.lib, p_toplevel);
    }

    fn vtActivate(ptr: *anyopaque, token: [:0]const u8) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        if (self.display.activation) |act| {
            act.activate(&self.display.lib, token.ptr, self.surface);
        }
    }

    fn vtDeinit(ptr: *anyopaque) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        self.deinit();
    }

    // Wayland Listeners //

    const xdg_surface_listener = xdg.Surface.Listener{
        .configure = onXdgSurfaceConfigure,
    };

    fn onXdgSurfaceConfigure(data: ?*anyopaque, xdg_surface: *xdg.Surface, serial: u32) callconv(.c) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(data));
        const lib = &self.display.lib;
        xdg_surface.ackConfigure(lib, serial);

        const size_changed = self.pending_size.width != self.logical_size.width or
            self.pending_size.height != self.logical_size.height;
        self.logical_size = self.pending_size;

        if (self.csd) |*csd| {
            if (csd.active) csd.resize(self.logical_size.width);
        }

        if (!self.configured or size_changed) {
            self.configured = true;
            const scale: u32 = @intCast(@max(self.scale_factor, 1));
            self.display.events.push(.{
                .resized = .{
                    .window_id = self.window_id,
                    .width = self.logical_size.width,
                    .height = self.logical_size.height,
                    .physical_width = self.logical_size.width * scale,
                    .physical_height = self.logical_size.height * scale,
                    .scale_factor = @floatFromInt(scale),
                },
            });
            self.display.events.push(.{ .redraw_requested = self.window_id });
        }
    }

    const xdg_toplevel_listener = xdg.Toplevel.Listener{
        .configure = onToplevelConfigure,
        .close = onToplevelClose,
        .configure_bounds = onToplevelConfigureBounds,
        .wm_capabilities = onToplevelWmCapabilities,
    };

    fn onToplevelConfigure(
        data: ?*anyopaque,
        _: *xdg.Toplevel,
        width: i32,
        height: i32,
        _: *protocols.abi.wl_array,
    ) callconv(.c) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(data));
        if (width > 0 and height > 0) {
            self.pending_size = .{
                .width = @intCast(width),
                .height = @intCast(height),
            };
        }
    }

    fn onToplevelClose(data: ?*anyopaque, _: *xdg.Toplevel) callconv(.c) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(data));
        self.display.events.push(.{ .close_requested = self.window_id });
    }

    fn onToplevelConfigureBounds(_: ?*anyopaque, _: *xdg.Toplevel, _: i32, _: i32) callconv(.c) void {}
    fn onToplevelWmCapabilities(_: ?*anyopaque, _: *xdg.Toplevel, _: *protocols.abi.wl_array) callconv(.c) void {}

    const decoration_listener = zxdg.ToplevelDecorationV1.Listener{
        .configure = onDecorationConfigure,
    };

    fn onDecorationConfigure(data: ?*anyopaque, _: *zxdg.ToplevelDecorationV1, mode: u32) callconv(.c) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(data));
        const use_csd = (mode == zxdg.ToplevelDecorationV1.MODE_CLIENT_SIDE);
        self.ensureCsd(use_csd);
    }

    const frame_cb_listener = wl.Callback.Listener{
        .done = onFrameDone,
    };

    fn onFrameDone(data: ?*anyopaque, cb: *wl.Callback, _: u32) callconv(.c) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(data));
        cb.destroy(&self.display.lib);
        self.frame_callback = null;
        if (self.redraw_pending) {
            self.redraw_pending = false;
            self.display.events.push(.{ .redraw_requested = self.window_id });
        }
    }
};

const std = @import("std");
const types = @import("../../types.zig");
const events = @import("../../events.zig");
const Window = @import("../../window.zig").Window;
const protocols = @import("protocols.zig");
const csd_mod = @import("csd.zig");

const wl = protocols.wl;
const xdg = protocols.xdg;
const zxdg = protocols.zxdg;
const zwp = protocols.zwp;
const wp = protocols.wp;
const zwlr = protocols.zwlr;

const WaylandDisplay = @import("WaylandDisplay.zig").WaylandDisplay;

pub const WaylandWindow = struct {
    allocator: std.mem.Allocator,
    display: *WaylandDisplay,
    window_id: types.WindowId,

    // Layer 3 direct protocol proxies
    surface: *wl.Surface,
    xdg_surface: ?*xdg.Surface = null,
    xdg_toplevel: ?*xdg.Toplevel = null,
    xdg_popup: ?*xdg.Popup = null,
    layer_surface: ?*zwlr.LayerSurfaceV1 = null,
    decoration: ?*zxdg.ToplevelDecorationV1 = null,
    viewport: ?*wp.Viewport = null,
    fractional_scale: ?*wp.FractionalScaleV1 = null,
    dialog: ?*xdg.DialogV1 = null,
    tearing_control: ?*wp.TearingControlV1 = null,
    idle_inhibitor: ?*zwp.IdleInhibitorV1 = null,
    shortcuts_inhibitor: ?*zwp.KeyboardShortcutsInhibitorV1 = null,
    /// Kept to grab again when a pointer comes back.
    cursor_grab: types.CursorGrabMode = .none,
    locked_pointer: ?*zwp.LockedPointerV1 = null,
    confined_pointer: ?*zwp.ConfinedPointerV1 = null,

    cursor_icon: types.CursorIcon = .default,
    cursor_visible: bool = true,
    custom_geometry: ?types.Rect = null,
    ime_cursor_area: ?types.Rect = null,

    csd: ?csd_mod.CsdFallback = null,
    csd_desired: bool = false,
    csd_fallback_enabled: bool = true,
    decorations_mode: types.DecorationMode = .prefer_server,

    logical_size: types.Size,
    pending_size: types.Size,
    scale_120: u32 = 120,
    window_state: events.WindowStateChangedEvent,
    tiled_edges: types.TiledEdges = .{},
    resizable: bool = true,
    configured: bool = false,
    redraw_pending: bool = false,
    frame_callback: ?*wl.Callback = null,

    pub const vtable = Window.VTable{
        .id = vtId,
        .rawHandle = vtRawHandle,
        .size = vtSize,
        .tiledEdges = vtTiledEdges,
        .requestRedraw = vtRequestRedraw,
        .setTitle = vtSetTitle,
        .setMinSize = vtSetMinSize,
        .setMaxSize = vtSetMaxSize,
        .setResizable = vtSetResizable,
        .setParent = vtSetParent,
        .activate = vtActivate,
        .setCursorIcon = vtSetCursorIcon,
        .setCursorVisible = vtSetCursorVisible,
        .setCursorGrab = vtSetCursorGrab,
        .setIdleInhibited = vtSetIdleInhibited,
        .setShortcutsInhibited = vtSetShortcutsInhibited,
        .setAllowTearing = vtSetAllowTearing,
        .setWindowGeometry = vtSetWindowGeometry,
        .setImeCursorArea = vtSetImeCursorArea,
        .setFullscreen = vtSetFullscreen,
        .isFullscreen = vtIsFullscreen,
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
            .window_state = .{ .window_id = window_id },
            .resizable = config.resizable,
        };

        if (display.viewporter) |vp| {
            self.viewport = vp.getViewport(lib, surface);
        }
        if (display.fractional_scale_manager) |fsm| {
            if (fsm.getFractionalScale(lib, surface)) |fs| {
                self.fractional_scale = fs;
                fs.addListener(lib, &fractional_scale_listener, self);
            }
        }
        if (self.fractional_scale == null) {
            surface.addListener(lib, &wl_surface_listener, self);
        }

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
            self.csd_desired = true;
            self.ensureCsd(!config.fullscreen);
        }
        if (self.csd) |*csd| {
            csd.setTitle(config.title);
        }

        if (config.modal) {
            if (display.xdg_wm_dialog) |wd| {
                if (wd.getXdgDialog(lib, xdg_toplevel)) |dlg| {
                    self.dialog = dlg;
                    dlg.setModal(lib);
                }
            }
        }
        if (config.allow_tearing) vtSetAllowTearing(self, true);
        if (config.inhibit_idle) vtSetIdleInhibited(self, true);
        if (config.inhibit_shortcuts) vtSetShortcutsInhibited(self, true);
        if (config.fullscreen) xdg_toplevel.setFullscreen(lib, null);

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
        if (self.locked_pointer) |lp| lp.destroy(lib);
        if (self.confined_pointer) |cp| cp.destroy(lib);
        if (self.shortcuts_inhibitor) |si| si.destroy(lib);
        if (self.idle_inhibitor) |ii| ii.destroy(lib);
        if (self.tearing_control) |tc| tc.destroy(lib);
        if (self.dialog) |dlg| dlg.destroy(lib);
        if (self.fractional_scale) |fs| fs.destroy(lib);
        if (self.viewport) |vp| vp.destroy(lib);
        if (self.csd) |*csd| csd.deinit();
        if (self.decoration) |dec| dec.destroy(lib);
        if (self.xdg_popup) |xp| xp.destroy(lib);
        if (self.xdg_toplevel) |xt| xt.destroy(lib);
        if (self.xdg_surface) |xs| xs.destroy(lib);
        if (self.layer_surface) |ls| ls.destroy(lib);
        self.surface.destroy(lib);

        const alloc = self.allocator;
        alloc.destroy(self);
    }

    pub fn initPopup(display: *WaylandDisplay, window_id: types.WindowId, config: types.PopupConfig) !*WaylandWindow {
        const lib = &display.lib;
        const parent_win = config.parent.as(WaylandWindow) orelse return error.InvalidParentWindow;

        const surface = display.compositor.createSurface(lib) orelse return error.WaylandObjectCreationFailed;
        errdefer surface.destroy(lib);

        const xdg_surface = display.xdg_wm_base.getXdgSurface(lib, surface) orelse return error.WaylandObjectCreationFailed;
        errdefer xdg_surface.destroy(lib);

        const pos = display.xdg_wm_base.createPositioner(lib) orelse return error.WaylandObjectCreationFailed;
        defer pos.destroy(lib);

        pos.setSize(lib, @intCast(config.size.width), @intCast(config.size.height));
        pos.setAnchorRect(lib, config.x, config.y, 1, 1);
        pos.setAnchor(lib, xdg.Positioner.ANCHOR_TOP_LEFT);
        pos.setGravity(lib, xdg.Positioner.GRAVITY_BOTTOM_RIGHT);

        const xdg_popup = xdg_surface.getPopup(lib, parent_win.xdg_surface, pos) orelse return error.WaylandObjectCreationFailed;
        errdefer xdg_popup.destroy(lib);

        const self = try display.allocator.create(WaylandWindow);
        errdefer display.allocator.destroy(self);

        self.* = .{
            .allocator = display.allocator,
            .display = display,
            .window_id = window_id,
            .surface = surface,
            .xdg_surface = xdg_surface,
            .xdg_popup = xdg_popup,
            .logical_size = config.size,
            .pending_size = config.size,
            .window_state = .{ .window_id = window_id },
            .resizable = false,
        };

        xdg_surface.addListener(lib, &xdg_surface_listener, self);
        xdg_popup.addListener(lib, &xdg_popup_listener, self);

        if (parent_win.layer_surface) |ls| {
            ls.getPopup(lib, xdg_popup);
        }
        if (config.grab) {
            if (display.seat) |seat| {
                xdg_popup.grab(lib, seat, display.last_serial);
            }
        }

        surface.commit(lib);
        _ = lib.display_roundtrip(@ptrCast(display.display));
        return self;
    }

    pub fn initLayer(display: *WaylandDisplay, window_id: types.WindowId, config: types.LayerSurfaceConfig) !*WaylandWindow {
        const lib = &display.lib;
        const ls_mgr = display.layer_shell orelse return error.LayerShellNotSupported;

        const surface = display.compositor.createSurface(lib) orelse return error.WaylandObjectCreationFailed;
        errdefer surface.destroy(lib);

        const layer_surface = ls_mgr.getLayerSurface(
            lib,
            surface,
            null,
            @backingInt(config.layer),
            config.namespace.ptr,
        ) orelse return error.WaylandObjectCreationFailed;
        errdefer layer_surface.destroy(lib);

        const self = try display.allocator.create(WaylandWindow);
        errdefer display.allocator.destroy(self);

        self.* = .{
            .allocator = display.allocator,
            .display = display,
            .window_id = window_id,
            .surface = surface,
            .layer_surface = layer_surface,
            .logical_size = config.size,
            .pending_size = config.size,
            .window_state = .{ .window_id = window_id },
            .resizable = false,
        };

        layer_surface.addListener(lib, &layer_surface_listener, self);
        layer_surface.setSize(lib, config.size.width, config.size.height);
        var anchor_bits: u32 = 0;
        if (config.anchor.top) anchor_bits |= zwlr.LayerSurfaceV1.ANCHOR_TOP;
        if (config.anchor.bottom) anchor_bits |= zwlr.LayerSurfaceV1.ANCHOR_BOTTOM;
        if (config.anchor.left) anchor_bits |= zwlr.LayerSurfaceV1.ANCHOR_LEFT;
        if (config.anchor.right) anchor_bits |= zwlr.LayerSurfaceV1.ANCHOR_RIGHT;
        layer_surface.setAnchor(lib, anchor_bits);
        layer_surface.setExclusiveZone(lib, config.exclusive_zone);
        layer_surface.setMargin(lib, config.margin.top, config.margin.right, config.margin.bottom, config.margin.left);
        layer_surface.setKeyboardInteractivity(lib, @backingInt(config.keyboard_interactivity));

        surface.commit(lib);
        _ = lib.display_roundtrip(@ptrCast(display.display));
        return self;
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
        const xt = self.xdg_toplevel orelse return;
        const lib = &self.display.lib;
        if (!resizable) {
            const w: i32 = @intCast(self.logical_size.width);
            const h: i32 = @intCast(self.logical_size.height);
            xt.setMinSize(lib, w, h);
            xt.setMaxSize(lib, w, h);
            return;
        }
        if (min_size) |mn| {
            xt.setMinSize(lib, @intCast(mn.width), @intCast(mn.height));
        } else {
            xt.setMinSize(lib, 0, 0);
        }
        if (max_size) |mx| {
            xt.setMaxSize(lib, @intCast(mx.width), @intCast(mx.height));
        } else {
            xt.setMaxSize(lib, 0, 0);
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

    fn vtTiledEdges(ptr: *anyopaque) types.TiledEdges {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        return self.tiled_edges;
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
        if (self.xdg_toplevel) |xt| xt.setTitle(&self.display.lib, title.ptr);
        if (self.csd) |*csd| csd.setTitle(title);
    }

    fn vtSetMinSize(ptr: *anyopaque, min: ?types.Size) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        const xt = self.xdg_toplevel orelse return;
        if (min) |m| {
            xt.setMinSize(&self.display.lib, @intCast(m.width), @intCast(m.height));
        } else {
            xt.setMinSize(&self.display.lib, 0, 0);
        }
    }

    fn vtSetMaxSize(ptr: *anyopaque, max: ?types.Size) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        const xt = self.xdg_toplevel orelse return;
        if (max) |m| {
            xt.setMaxSize(&self.display.lib, @intCast(m.width), @intCast(m.height));
        } else {
            xt.setMaxSize(&self.display.lib, 0, 0);
        }
    }

    fn vtSetResizable(ptr: *anyopaque, resizable: bool) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        self.resizable = resizable;
        self.applySizeConstraints(null, null, resizable);
    }

    fn vtSetParent(ptr: *anyopaque, parent: ?Window) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        const xt = self.xdg_toplevel orelse return;
        const p_toplevel: ?*xdg.Toplevel = if (parent) |p| blk: {
            if (p.as(WaylandWindow)) |pw| break :blk pw.xdg_toplevel;
            break :blk null;
        } else null;
        xt.setParent(&self.display.lib, p_toplevel);
    }

    fn vtActivate(ptr: *anyopaque, token: [:0]const u8) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        if (self.display.activation) |act| {
            act.activate(&self.display.lib, token.ptr, self.surface);
        }
    }

    fn vtSetCursorIcon(ptr: *anyopaque, icon: types.CursorIcon) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        self.cursor_icon = icon;
        if (self.display.pointer_focus_window == self) {
            self.display.applyCursor(icon, self.cursor_visible);
        }
    }

    fn vtSetCursorVisible(ptr: *anyopaque, visible: bool) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        self.cursor_visible = visible;
        if (self.display.pointer_focus_window == self) {
            self.display.applyCursor(self.cursor_icon, visible);
        }
    }

    fn vtSetCursorGrab(ptr: *anyopaque, mode: types.CursorGrabMode) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        self.cursor_grab = mode;
        self.applyCursorGrab();
    }

    pub fn destroyCursorGrab(self: *WaylandWindow) void {
        const lib = &self.display.lib;
        if (self.locked_pointer) |lp| {
            lp.destroy(lib);
            self.locked_pointer = null;
        }
        if (self.confined_pointer) |cp| {
            cp.destroy(lib);
            self.confined_pointer = null;
        }
    }

    pub fn applyCursorGrab(self: *WaylandWindow) void {
        const lib = &self.display.lib;
        self.destroyCursorGrab();
        const pc = self.display.pointer_constraints orelse return;
        const p = self.display.pointer orelse return;
        switch (self.cursor_grab) {
            .none => {},
            .locked => {
                self.locked_pointer = pc.lockPointer(
                    lib,
                    self.surface,
                    p,
                    null,
                    protocols.zwp.PointerConstraintsV1.LIFETIME_PERSISTENT,
                );
            },
            .confined => {
                self.confined_pointer = pc.confinePointer(
                    lib,
                    self.surface,
                    p,
                    null,
                    protocols.zwp.PointerConstraintsV1.LIFETIME_PERSISTENT,
                );
            },
        }
    }

    fn vtSetIdleInhibited(ptr: *anyopaque, inhibited: bool) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        const lib = &self.display.lib;
        if (inhibited) {
            if (self.idle_inhibitor == null) {
                if (self.display.idle_inhibit_manager) |mgr| {
                    self.idle_inhibitor = mgr.createInhibitor(lib, self.surface);
                }
            }
        } else {
            if (self.idle_inhibitor) |ii| {
                ii.destroy(lib);
                self.idle_inhibitor = null;
            }
        }
    }

    fn vtSetShortcutsInhibited(ptr: *anyopaque, inhibited: bool) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        const lib = &self.display.lib;
        if (inhibited) {
            if (self.shortcuts_inhibitor == null) {
                if (self.display.shortcuts_inhibit_manager) |mgr| {
                    if (self.display.seat) |seat| {
                        self.shortcuts_inhibitor = mgr.inhibitShortcuts(lib, self.surface, seat);
                    }
                }
            }
        } else {
            if (self.shortcuts_inhibitor) |si| {
                si.destroy(lib);
                self.shortcuts_inhibitor = null;
            }
        }
    }

    fn vtSetAllowTearing(ptr: *anyopaque, allow: bool) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        const lib = &self.display.lib;
        if (allow) {
            if (self.tearing_control == null) {
                if (self.display.tearing_control_manager) |tcm| {
                    self.tearing_control = tcm.getTearingControl(lib, self.surface);
                }
            }
            if (self.tearing_control) |tc| {
                tc.setPresentationHint(lib, wp.TearingControlV1.PRESENTATION_HINT_ASYNC);
            }
        } else {
            if (self.tearing_control) |tc| {
                tc.destroy(lib);
                self.tearing_control = null;
            }
        }
        _ = lib.display_flush(@ptrCast(self.display.display));
    }

    fn vtSetWindowGeometry(ptr: *anyopaque, rect: ?types.Rect) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        self.custom_geometry = rect;
        const xs = self.xdg_surface orelse return;
        const lib = &self.display.lib;
        if (rect) |r| {
            xs.setWindowGeometry(lib, r.x, r.y, @intCast(r.width), @intCast(r.height));
        } else if (self.csd) |csd| {
            if (csd.active) {
                xs.setWindowGeometry(
                    lib,
                    0,
                    -csd_mod.TITLEBAR_HEIGHT,
                    @intCast(self.logical_size.width),
                    @intCast(self.logical_size.height + @as(u32, @intCast(csd_mod.TITLEBAR_HEIGHT))),
                );
                return;
            }
            xs.setWindowGeometry(lib, 0, 0, @intCast(self.logical_size.width), @intCast(self.logical_size.height));
        } else {
            xs.setWindowGeometry(lib, 0, 0, @intCast(self.logical_size.width), @intCast(self.logical_size.height));
        }
    }

    fn vtSetImeCursorArea(ptr: *anyopaque, rect: types.Rect) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        self.ime_cursor_area = rect;
        if (self.display.ime_focus_window == self) {
            if (self.display.text_input) |ti| {
                ti.setCursorRectangle(&self.display.lib, rect.x, rect.y, @intCast(rect.width), @intCast(rect.height));
                ti.commit(&self.display.lib);
            }
        }
    }

    fn vtSetFullscreen(ptr: *anyopaque, fullscreen: bool) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        const xt = self.xdg_toplevel orelse return;
        const lib = &self.display.lib;
        if (fullscreen) {
            xt.setFullscreen(lib, null);
        } else {
            xt.unsetFullscreen(lib);
        }
        _ = lib.display_flush(@ptrCast(self.display.display));
    }

    fn vtIsFullscreen(ptr: *anyopaque) bool {
        const self: *WaylandWindow = @ptrCast(@alignCast(ptr));
        return self.window_state.fullscreen;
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

        if (self.viewport) |vp| {
            if (self.logical_size.width > 0 and self.logical_size.height > 0) {
                vp.setDestination(lib, @intCast(self.logical_size.width), @intCast(self.logical_size.height));
            }
        }

        if (self.csd_desired) {
            self.ensureCsd(!self.window_state.fullscreen);
        }

        if (self.custom_geometry) |r| {
            xdg_surface.setWindowGeometry(lib, r.x, r.y, @intCast(r.width), @intCast(r.height));
        } else if (self.csd) |*csd| {
            if (csd.active) {
                csd.resize(self.logical_size.width);
                xdg_surface.setWindowGeometry(
                    lib,
                    0,
                    -csd_mod.TITLEBAR_HEIGHT,
                    @intCast(self.logical_size.width),
                    @intCast(self.logical_size.height + @as(u32, @intCast(csd_mod.TITLEBAR_HEIGHT))),
                );
            } else {
                xdg_surface.setWindowGeometry(lib, 0, 0, @intCast(self.logical_size.width), @intCast(self.logical_size.height));
            }
        }

        if (!self.configured or size_changed) {
            self.configured = true;
            const sf: f32 = @as(f32, @floatFromInt(self.scale_120)) / 120.0;
            const phys_w: u32 = @max(1, @as(u32, @intFromFloat(@round(@as(f32, @floatFromInt(self.logical_size.width)) * sf))));
            const phys_h: u32 = @max(1, @as(u32, @intFromFloat(@round(@as(f32, @floatFromInt(self.logical_size.height)) * sf))));
            self.display.events.push(.{
                .resized = .{
                    .window_id = self.window_id,
                    .width = self.logical_size.width,
                    .height = self.logical_size.height,
                    .physical_width = phys_w,
                    .physical_height = phys_h,
                    .scale_factor = sf,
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
        states: *protocols.abi.wl_array,
    ) callconv(.c) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(data));
        if (width > 0 and height > 0) {
            self.pending_size = .{
                .width = @intCast(width),
                .height = @intCast(height),
            };
        }

        var next_state = events.WindowStateChangedEvent{ .window_id = self.window_id };
        var next_tiled = types.TiledEdges{};
        for (states.slice(u32)) |st| {
            switch (st) {
                xdg.Toplevel.STATE_MAXIMIZED => next_state.maximized = true,
                xdg.Toplevel.STATE_FULLSCREEN => next_state.fullscreen = true,
                xdg.Toplevel.STATE_ACTIVATED => next_state.activated = true,
                xdg.Toplevel.STATE_SUSPENDED => next_state.minimized = true,
                xdg.Toplevel.STATE_TILED_LEFT => next_tiled.left = true,
                xdg.Toplevel.STATE_TILED_RIGHT => next_tiled.right = true,
                xdg.Toplevel.STATE_TILED_TOP => next_tiled.top = true,
                xdg.Toplevel.STATE_TILED_BOTTOM => next_tiled.bottom = true,
                else => {},
            }
        }
        if (next_state.maximized != self.window_state.maximized or
            next_state.fullscreen != self.window_state.fullscreen or
            next_state.activated != self.window_state.activated or
            next_state.minimized != self.window_state.minimized)
        {
            self.window_state = next_state;
            self.display.events.push(.{ .window_state_changed = next_state });
        }
        if (@as(u8, @bitCast(next_tiled)) != @as(u8, @bitCast(self.tiled_edges))) {
            self.tiled_edges = next_tiled;
            self.display.events.push(.{ .tiled = .{
                .window_id = self.window_id,
                .edges = next_tiled,
            } });
        }
    }

    const fractional_scale_listener = wp.FractionalScaleV1.Listener{
        .preferred_scale = onFractionalScale,
    };

    fn onFractionalScale(data: ?*anyopaque, _: *wp.FractionalScaleV1, scale: u32) callconv(.c) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(data));
        if (scale == 0 or scale == self.scale_120) return;
        self.scale_120 = scale;
        const sf: f32 = @as(f32, @floatFromInt(scale)) / 120.0;
        const phys_w: u32 = @max(1, @as(u32, @intFromFloat(@round(@as(f32, @floatFromInt(self.logical_size.width)) * sf))));
        const phys_h: u32 = @max(1, @as(u32, @intFromFloat(@round(@as(f32, @floatFromInt(self.logical_size.height)) * sf))));
        self.display.events.push(.{
            .scale_factor_changed = .{
                .window_id = self.window_id,
                .scale_factor = sf,
                .physical_width = phys_w,
                .physical_height = phys_h,
            },
        });
    }

    const wl_surface_listener = wl.Surface.Listener{
        .enter = onSurfaceEnter,
        .leave = onSurfaceLeave,
        .preferred_buffer_scale = onSurfacePreferredScale,
        .preferred_buffer_transform = onSurfacePreferredTransform,
    };

    fn onSurfaceEnter(_: ?*anyopaque, _: *wl.Surface, _: ?*wl.Output) callconv(.c) void {}
    fn onSurfaceLeave(_: ?*anyopaque, _: *wl.Surface, _: ?*wl.Output) callconv(.c) void {}
    fn onSurfacePreferredTransform(_: ?*anyopaque, _: *wl.Surface, _: u32) callconv(.c) void {}

    fn onSurfacePreferredScale(data: ?*anyopaque, surface: *wl.Surface, factor: i32) callconv(.c) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(data));
        if (self.fractional_scale != null) return;
        const scale_i: i32 = @max(factor, 1);
        const scale_120: u32 = @intCast(scale_i * 120);
        if (scale_120 == self.scale_120) return;
        self.scale_120 = scale_120;
        surface.setBufferScale(&self.display.lib, scale_i);
        const sf: f32 = @floatFromInt(scale_i);
        const phys_w: u32 = self.logical_size.width * @as(u32, @intCast(scale_i));
        const phys_h: u32 = self.logical_size.height * @as(u32, @intCast(scale_i));
        self.display.events.push(.{
            .scale_factor_changed = .{
                .window_id = self.window_id,
                .scale_factor = sf,
                .physical_width = phys_w,
                .physical_height = phys_h,
            },
        });
    }

    fn onToplevelClose(data: ?*anyopaque, _: *xdg.Toplevel) callconv(.c) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(data));
        self.display.events.push(.{ .close_requested = self.window_id });
    }

    fn onToplevelConfigureBounds(_: ?*anyopaque, _: *xdg.Toplevel, _: i32, _: i32) callconv(.c) void {}
    fn onToplevelWmCapabilities(_: ?*anyopaque, _: *xdg.Toplevel, _: *protocols.abi.wl_array) callconv(.c) void {}

    const xdg_popup_listener = xdg.Popup.Listener{
        .configure = onPopupConfigure,
        .popup_done = onPopupDone,
        .repositioned = onPopupRepositioned,
    };

    fn onPopupConfigure(data: ?*anyopaque, _: *xdg.Popup, _: i32, _: i32, width: i32, height: i32) callconv(.c) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(data));
        if (width > 0 and height > 0) {
            self.pending_size = .{ .width = @intCast(width), .height = @intCast(height) };
        }
    }

    fn onPopupDone(data: ?*anyopaque, _: *xdg.Popup) callconv(.c) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(data));
        self.display.events.push(.{ .close_requested = self.window_id });
    }

    fn onPopupRepositioned(_: ?*anyopaque, _: *xdg.Popup, _: u32) callconv(.c) void {}

    const layer_surface_listener = zwlr.LayerSurfaceV1.Listener{
        .configure = onLayerConfigure,
        .closed = onLayerClosed,
    };

    fn onLayerConfigure(data: ?*anyopaque, ls: *zwlr.LayerSurfaceV1, serial: u32, width: u32, height: u32) callconv(.c) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(data));
        ls.ackConfigure(&self.display.lib, serial);
        if (width > 0) self.pending_size.width = width;
        if (height > 0) self.pending_size.height = height;
        const size_changed = self.pending_size.width != self.logical_size.width or
            self.pending_size.height != self.logical_size.height;
        self.logical_size = self.pending_size;
        if (!self.configured or size_changed) {
            self.configured = true;
            const sf: f32 = @as(f32, @floatFromInt(self.scale_120)) / 120.0;
            const phys_w: u32 = @max(1, @as(u32, @intFromFloat(@round(@as(f32, @floatFromInt(self.logical_size.width)) * sf))));
            const phys_h: u32 = @max(1, @as(u32, @intFromFloat(@round(@as(f32, @floatFromInt(self.logical_size.height)) * sf))));
            self.display.events.push(.{ .resized = .{
                .window_id = self.window_id,
                .width = self.logical_size.width,
                .height = self.logical_size.height,
                .physical_width = phys_w,
                .physical_height = phys_h,
                .scale_factor = sf,
            } });
            self.display.events.push(.{ .redraw_requested = self.window_id });
        }
    }

    fn onLayerClosed(data: ?*anyopaque, _: *zwlr.LayerSurfaceV1) callconv(.c) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(data));
        self.display.events.push(.{ .close_requested = self.window_id });
    }

    const decoration_listener = zxdg.ToplevelDecorationV1.Listener{
        .configure = onDecorationConfigure,
    };

    fn onDecorationConfigure(data: ?*anyopaque, _: *zxdg.ToplevelDecorationV1, mode: u32) callconv(.c) void {
        const self: *WaylandWindow = @ptrCast(@alignCast(data));
        const use_csd = (mode == zxdg.ToplevelDecorationV1.MODE_CLIENT_SIDE);
        self.csd_desired = use_csd;
        self.ensureCsd(use_csd and !self.window_state.fullscreen);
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

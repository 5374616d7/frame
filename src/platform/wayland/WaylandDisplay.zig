const std = @import("std");
const types = @import("../../types.zig");
const events = @import("../../events.zig");
const Display = @import("../../display.zig").Display;
const Window = @import("../../window.zig").Window;
const XkbContext = @import("../xkb.zig").XkbContext;

pub const abi = @import("abi.zig");
pub const protocols = @import("protocols.zig");
pub const WaylandWindow = @import("WaylandWindow.zig").WaylandWindow;

const LibWayland = abi.LibWayland;
const wl = protocols.wl;
const xdg = protocols.xdg;
const zxdg = protocols.zxdg;
const zwp = protocols.zwp;
const wp = protocols.wp;
const zwlr = protocols.zwlr;

const OwnedClipboardEntry = struct {
    mime_type: []u8,
    data: []u8,
};

pub const WaylandDisplay = struct {
    allocator: std.mem.Allocator,
    io: std.Io,
    lib: LibWayland,

    // Layer 3 direct protocol access
    display: *wl.Display,
    registry: *wl.Registry,
    compositor: *wl.Compositor = undefined,
    xdg_wm_base: *xdg.WmBase = undefined,
    has_compositor: bool = false,
    has_wm_base: bool = false,
    subcompositor: ?*wl.Subcompositor = null,
    shm: ?*wl.Shm = null,
    seat: ?*wl.Seat = null,
    pointer: ?*wl.Pointer = null,
    keyboard: ?*wl.Keyboard = null,
    touch: ?*wl.Touch = null,
    decoration_manager: ?*zxdg.DecorationManagerV1 = null,
    viewporter: ?*wp.Viewporter = null,
    fractional_scale_manager: ?*wp.FractionalScaleManagerV1 = null,
    relative_pointer_manager: ?*zwp.RelativePointerManagerV1 = null,
    relative_pointer: ?*zwp.RelativePointerV1 = null,
    cursor_shape_manager: ?*wp.CursorShapeManagerV1 = null,
    cursor_shape_device: ?*wp.CursorShapeDeviceV1 = null,
    pointer_constraints: ?*zwp.PointerConstraintsV1 = null,
    idle_inhibit_manager: ?*zwp.IdleInhibitManagerV1 = null,
    shortcuts_inhibit_manager: ?*zwp.KeyboardShortcutsInhibitManagerV1 = null,
    xdg_wm_dialog: ?*xdg.WmDialogV1 = null,
    tearing_control_manager: ?*wp.TearingControlManagerV1 = null,
    layer_shell: ?*zwlr.LayerShellV1 = null,
    primary_selection_manager: ?*zwp.PrimarySelectionDeviceManagerV1 = null,
    primary_selection_device: ?*zwp.PrimarySelectionDeviceV1 = null,
    primary_offer: ?*zwp.PrimarySelectionOfferV1 = null,
    primary_source: ?*zwp.PrimarySelectionSourceV1 = null,
    clipboard_offer: ?*wl.DataOffer = null,
    clipboard_source: ?*wl.DataSource = null,
    clipboard_entries: []OwnedClipboardEntry = &.{},
    primary_entries: []OwnedClipboardEntry = &.{},
    pending_offer_mimes: std.ArrayListUnmanaged([]u8) = .empty,
    clipboard_offer_mimes: std.ArrayListUnmanaged([]u8) = .empty,
    pending_primary_mimes: std.ArrayListUnmanaged([]u8) = .empty,
    primary_offer_mimes: std.ArrayListUnmanaged([]u8) = .empty,
    pointer_gestures: ?*zwp.PointerGesturesV1 = null,
    pinch_gesture: ?*zwp.PointerGesturePinchV1 = null,
    swipe_gesture: ?*zwp.PointerGestureSwipeV1 = null,
    tablet_manager: ?*zwp.TabletManagerV2 = null,
    tablet_seat: ?*zwp.TabletSeatV2 = null,
    data_device_manager: ?*wl.DataDeviceManager = null,
    data_device: ?*wl.DataDevice = null,
    dnd_offer: ?*wl.DataOffer = null,
    dnd_has_uri_list: bool = false,
    dnd_focus_window: ?*WaylandWindow = null,
    text_input_manager: ?*zwp.TextInputManagerV3 = null,
    text_input: ?*zwp.TextInputV3 = null,
    activation: ?*xdg.ActivationV1 = null,

    // Layer 3 global hooks
    on_global: ?types.GlobalHook = null,
    on_global_remove: ?types.GlobalRemoveHook = null,
    on_global_ctx: ?*anyopaque = null,

    xkb: XkbContext,
    events: events.EventQueue,
    windows: std.ArrayListUnmanaged(*WaylandWindow) = .empty,
    next_window_id: types.WindowId = 1,

    pointer_focus_window: ?*WaylandWindow = null,
    pointer_focus_csd: ?*WaylandWindow = null,
    keyboard_focus_window: ?*WaylandWindow = null,
    ime_focus_window: ?*WaylandWindow = null,
    touch_focus_window: ?*WaylandWindow = null,
    gesture_focus_window: ?*WaylandWindow = null,
    tablet_focus_window: ?*WaylandWindow = null,
    tablet_x: f64 = 0,
    tablet_y: f64 = 0,
    tablet_pressure: f32 = 0,
    tablet_tilt_x: f32 = 0,
    tablet_tilt_y: f32 = 0,
    last_pointer_x: f64 = 0,
    last_pointer_y: f64 = 0,
    last_serial: u32 = 0,
    repeat_rate: i32 = 25,
    repeat_delay: i32 = 600,
    repeat_key: ?u32 = null,
    repeat_next_ms: i64 = 0,
    pending_release: ?struct { key: u32, time: u32, window_id: types.WindowId } = null,
    read_prepared: bool = false,
    closed: bool = false,

    pub const vtable = Display.VTable{
        .createWindow = vtCreateWindow,
        .createPopup = vtCreatePopup,
        .nextEvent = vtNextEvent,
        .pollEvent = vtPollEvent,
        .fd = vtFd,
        .dispatch = vtDispatch,
        .flush = vtFlush,
        .preparePoll = vtPreparePoll,
        .finishPoll = vtFinishPoll,
        .setClipboardEntries = vtSetClipboardEntries,
        .getClipboardData = vtGetClipboardData,
        .getClipboardMimeTypes = vtGetClipboardMimeTypes,
        .deinit = vtDeinit,
    };

    pub fn asDisplay(self: *WaylandDisplay) Display {
        return .{
            .ptr = self,
            .vtable = &vtable,
        };
    }

    pub fn init(allocator: std.mem.Allocator, io: std.Io, config: types.WaylandConfig) !*WaylandDisplay {
        var lib = try LibWayland.load();
        errdefer lib.unload();

        const raw_display = lib.display_connect(null) orelse return error.WaylandConnectFailed;
        errdefer lib.display_disconnect(raw_display);

        const display: *wl.Display = @ptrCast(raw_display);
        const registry = display.getRegistry(&lib) orelse return error.WaylandRegistryFailed;
        errdefer registry.destroy(&lib);

        var eq = try events.EventQueue.init(allocator, 64);
        errdefer eq.deinit();

        const self = try allocator.create(WaylandDisplay);
        errdefer allocator.destroy(self);

        self.* = .{
            .allocator = allocator,
            .io = io,
            .lib = lib,
            .display = display,
            .registry = registry,
            .compositor = undefined,
            .xdg_wm_base = undefined,
            .on_global = config.on_global,
            .on_global_remove = config.on_global_remove,
            .on_global_ctx = config.on_global_ctx,
            .xkb = XkbContext.init(),
            .events = eq,
        };

        registry.addListener(&lib, &registry_listener, self);
        _ = lib.display_roundtrip(raw_display);

        if (!self.has_compositor or !self.has_wm_base) {
            self.cleanupPartial();
            return error.WaylandMissingGlobals;
        }
        self.bindSeatDevices();
        return self;
    }

    pub fn deinit(self: *WaylandDisplay) void {
        while (self.windows.items.len > 0) {
            self.windows.items[self.windows.items.len - 1].deinit();
        }
        self.windows.deinit(self.allocator);
        self.cleanupPartial();
        self.allocator.destroy(self);
    }

    /// Installs or replaces the Wayland registry global/remove hooks at runtime.
    pub fn setGlobalHook(
        self: *WaylandDisplay,
        ctx: ?*anyopaque,
        on_global: ?types.GlobalHook,
        on_global_remove: ?types.GlobalRemoveHook,
    ) void {
        self.on_global_ctx = ctx;
        self.on_global = on_global;
        self.on_global_remove = on_global_remove;
    }

    /// Performs a synchronous Wayland roundtrip (`wl_display_roundtrip`).
    pub fn roundtrip(self: *WaylandDisplay) void {
        _ = self.lib.display_roundtrip(@ptrCast(self.display));
    }

    /// Creates a Wayland `zwlr_layer_shell_v1` layer surface (Layer 3).
    pub fn createLayerSurface(self: *WaylandDisplay, config: types.LayerSurfaceConfig) !Window {
        const wid = self.next_window_id;
        self.next_window_id += 1;

        const win = try WaylandWindow.initLayer(self, wid, config);
        errdefer win.deinit();

        try self.windows.append(self.allocator, win);
        return win.asWindow();
    }

    pub fn removeWindow(self: *WaylandDisplay, win: *WaylandWindow) void {
        if (self.pointer_focus_window == win) self.pointer_focus_window = null;
        if (self.pointer_focus_csd == win) self.pointer_focus_csd = null;
        if (self.keyboard_focus_window == win) self.keyboard_focus_window = null;
        if (self.ime_focus_window == win) self.ime_focus_window = null;
        if (self.touch_focus_window == win) self.touch_focus_window = null;
        if (self.gesture_focus_window == win) self.gesture_focus_window = null;
        if (self.tablet_focus_window == win) self.tablet_focus_window = null;
        if (self.dnd_focus_window == win) self.dnd_focus_window = null;

        for (self.windows.items, 0..) |w, i| {
            if (w == win) {
                _ = self.windows.swapRemove(i);
                break;
            }
        }
    }

    fn cleanupPartial(self: *WaylandDisplay) void {
        if (self.read_prepared) {
            self.lib.display_cancel_read(@ptrCast(self.display));
            self.read_prepared = false;
        }
        self.freeOwnedEntries(&self.clipboard_entries);
        self.freeOwnedEntries(&self.primary_entries);
        self.freeMimeList(&self.pending_offer_mimes);
        self.freeMimeList(&self.clipboard_offer_mimes);
        self.freeMimeList(&self.pending_primary_mimes);
        self.freeMimeList(&self.primary_offer_mimes);
        if (self.clipboard_source) |s| s.destroy(&self.lib);
        if (self.clipboard_offer) |o| o.destroy(&self.lib);
        if (self.primary_source) |s| s.destroy(&self.lib);
        if (self.primary_offer) |o| o.destroy(&self.lib);
        if (self.primary_selection_device) |psd| psd.destroy(&self.lib);
        if (self.primary_selection_manager) |psm| psm.destroy(&self.lib);
        if (self.cursor_shape_device) |csd| csd.destroy(&self.lib);
        if (self.cursor_shape_manager) |csm| csm.destroy(&self.lib);
        if (self.pointer_constraints) |pc| pc.destroy(&self.lib);
        if (self.idle_inhibit_manager) |iim| iim.destroy(&self.lib);
        if (self.shortcuts_inhibit_manager) |sim| sim.destroy(&self.lib);
        if (self.xdg_wm_dialog) |wd| wd.destroy(&self.lib);
        if (self.tearing_control_manager) |tcm| tcm.destroy(&self.lib);
        if (self.layer_shell) |ls| ls.destroy(&self.lib);
        if (self.text_input) |ti| ti.destroy(&self.lib);
        if (self.text_input_manager) |tim| tim.destroy(&self.lib);
        if (self.dnd_offer) |o| o.destroy(&self.lib);
        if (self.data_device) |dd| dd.release(&self.lib);
        if (self.data_device_manager) |ddm| ddm.destroy(&self.lib);
        if (self.tablet_seat) |ts| ts.destroy(&self.lib);
        if (self.tablet_manager) |tm| tm.destroy(&self.lib);
        if (self.pinch_gesture) |pg| pg.destroy(&self.lib);
        if (self.swipe_gesture) |sg| sg.destroy(&self.lib);
        if (self.pointer_gestures) |pgs| pgs.destroy(&self.lib);
        if (self.relative_pointer) |rp| rp.destroy(&self.lib);
        if (self.relative_pointer_manager) |rpm| rpm.destroy(&self.lib);
        if (self.fractional_scale_manager) |fsm| fsm.destroy(&self.lib);
        if (self.viewporter) |vp| vp.destroy(&self.lib);
        if (self.decoration_manager) |dm| dm.destroy(&self.lib);
        if (self.activation) |act| act.destroy(&self.lib);
        if (self.touch) |t| t.release(&self.lib);
        if (self.pointer) |p| p.release(&self.lib);
        if (self.keyboard) |k| k.release(&self.lib);
        if (self.seat) |s| s.release(&self.lib);
        if (self.shm) |s| s.destroy(&self.lib);
        if (self.subcompositor) |sc| sc.destroy(&self.lib);
        self.registry.destroy(&self.lib);
        self.lib.display_disconnect(@ptrCast(self.display));
        self.xkb.deinit();
        self.events.deinit();
        self.lib.unload();
    }

    fn findWindowBySurface(self: *WaylandDisplay, surface: ?*wl.Surface) ?*WaylandWindow {
        const s = surface orelse return null;
        for (self.windows.items) |w| {
            if (w.surface == s) return w;
        }
        return null;
    }

    fn findWindowByCsdSurface(self: *WaylandDisplay, surface: ?*wl.Surface) ?*WaylandWindow {
        const s = surface orelse return null;
        for (self.windows.items) |w| {
            if (w.csd) |csd| {
                if (csd.surface == s) return w;
            }
        }
        return null;
    }

    // VTable implementations //

    fn vtCreateWindow(ptr: *anyopaque, config: types.WindowConfig) anyerror!Window {
        const self: *WaylandDisplay = @ptrCast(@alignCast(ptr));
        const wid = self.next_window_id;
        self.next_window_id += 1;

        const win = try WaylandWindow.init(self, wid, config);
        errdefer win.deinit();

        try self.windows.append(self.allocator, win);
        return win.asWindow();
    }

    fn vtCreatePopup(ptr: *anyopaque, config: types.PopupConfig) anyerror!Window {
        const self: *WaylandDisplay = @ptrCast(@alignCast(ptr));
        const wid = self.next_window_id;
        self.next_window_id += 1;

        const win = try WaylandWindow.initPopup(self, wid, config);
        errdefer win.deinit();

        try self.windows.append(self.allocator, win);
        return win.asWindow();
    }

    fn nowMs(self: *const WaylandDisplay) i64 {
        return std.Io.Timestamp.now(self.io, .awake).toMilliseconds();
    }

    fn emitRepeatIfDue(self: *WaylandDisplay) void {
        const key = self.repeat_key orelse return;
        if (self.repeat_rate <= 0) return;
        const win = self.keyboard_focus_window orelse {
            self.repeat_key = null;
            return;
        };
        const now = self.nowMs();
        if (now < self.repeat_next_ms) return;
        const interval: i64 = @max(1, @divTrunc(@as(i64, 1000), @as(i64, self.repeat_rate)));
        self.repeat_next_ms = now + interval;

        const tr = self.xkb.translateKey(key + 8, true);
        self.events.push(.{ .key = .{
            .window_id = win.window_id,
            .scancode = key,
            .keysym = tr.keysym,
            .key = events.Key.fromKeysym(tr.keysym),
            .state = .repeat,
            .modifiers = self.xkb.modifiers(),
            .utf8_len = tr.utf8_len,
            .utf8_buf = tr.utf8_buf,
        } });
    }

    fn vtNextEvent(ptr: *anyopaque) anyerror!?events.Event {
        const self: *WaylandDisplay = @ptrCast(@alignCast(ptr));
        const raw: *abi.wl_display_raw = @ptrCast(self.display);

        while (true) {
            self.emitRepeatIfDue();
            if (self.events.pop()) |ev| return ev;
            if (self.closed) return null;

            while (self.lib.display_prepare_read(raw) != 0) {
                if (self.lib.display_dispatch_pending(raw) < 0) return error.WaylandDispatchFailed;
                if (self.events.pop()) |ev| return ev;
            }

            _ = self.lib.display_flush(raw);

            const timeout_ms: i32 = if (self.repeat_key != null and self.repeat_rate > 0)
                @intCast(@max(0, @min(self.repeat_next_ms - self.nowMs(), std.math.maxInt(i32))))
            else
                -1;

            var fds = [_]std.posix.pollfd{.{
                .fd = self.lib.display_get_fd(raw),
                .events = std.posix.POLL.IN,
                .revents = 0,
            }};
            const n = std.posix.poll(&fds, timeout_ms) catch |err| {
                self.lib.display_cancel_read(raw);
                return err;
            };

            if (n > 0 and (fds[0].revents & std.posix.POLL.IN) != 0) {
                if (self.lib.display_read_events(raw) < 0) return error.WaylandReadFailed;
                if (self.lib.display_dispatch_pending(raw) < 0) return error.WaylandDispatchFailed;
                self.flushPendingRelease();
            } else {
                self.lib.display_cancel_read(raw);
                if (n > 0 and (fds[0].revents & (std.posix.POLL.ERR | std.posix.POLL.HUP)) != 0) {
                    self.closed = true;
                    return null;
                }
            }
        }
    }

    fn vtPollEvent(ptr: *anyopaque) ?events.Event {
        const self: *WaylandDisplay = @ptrCast(@alignCast(ptr));
        return self.events.pop();
    }

    fn vtFd(ptr: *anyopaque) std.posix.fd_t {
        const self: *WaylandDisplay = @ptrCast(@alignCast(ptr));
        return self.lib.display_get_fd(@ptrCast(self.display));
    }

    fn vtDispatch(ptr: *anyopaque) anyerror!usize {
        const self: *WaylandDisplay = @ptrCast(@alignCast(ptr));
        const raw: *abi.wl_display_raw = @ptrCast(self.display);

        while (self.lib.display_prepare_read(raw) != 0) {
            if (self.lib.display_dispatch_pending(raw) < 0) return error.WaylandDispatchFailed;
        }
        _ = self.lib.display_flush(raw);

        var fds = [_]std.posix.pollfd{.{
            .fd = self.lib.display_get_fd(raw),
            .events = std.posix.POLL.IN,
            .revents = 0,
        }};
        const n = std.posix.poll(&fds, 0) catch |err| {
            self.lib.display_cancel_read(raw);
            return err;
        };

        if (n > 0 and (fds[0].revents & std.posix.POLL.IN) != 0) {
            if (self.lib.display_read_events(raw) < 0) return error.WaylandReadFailed;
        } else {
            self.lib.display_cancel_read(raw);
        }

        const dispatched = self.lib.display_dispatch_pending(raw);
        if (dispatched < 0) return error.WaylandDispatchFailed;
        self.flushPendingRelease();
        return @intCast(dispatched);
    }

    fn vtFlush(ptr: *anyopaque) anyerror!void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(ptr));
        if (self.lib.display_flush(@ptrCast(self.display)) < 0) {
            return error.WaylandFlushFailed;
        }
    }

    fn vtPreparePoll(ptr: *anyopaque) anyerror!bool {
        const self: *WaylandDisplay = @ptrCast(@alignCast(ptr));
        const raw: *abi.wl_display_raw = @ptrCast(self.display);

        if (!self.events.isEmpty()) return false;
        if (self.read_prepared) return true;

        while (self.lib.display_prepare_read(raw) != 0) {
            if (self.lib.display_dispatch_pending(raw) < 0) return error.WaylandDispatchFailed;
            if (!self.events.isEmpty()) return false;
        }

        if (!self.events.isEmpty()) {
            self.lib.display_cancel_read(raw);
            return false;
        }

        _ = self.lib.display_flush(raw);
        self.read_prepared = true;
        return true;
    }

    fn vtFinishPoll(ptr: *anyopaque, readable: bool) anyerror!usize {
        const self: *WaylandDisplay = @ptrCast(@alignCast(ptr));
        const raw: *abi.wl_display_raw = @ptrCast(self.display);

        if (!self.read_prepared) {
            const d = self.lib.display_dispatch_pending(raw);
            if (d < 0) return error.WaylandDispatchFailed;
            return @intCast(d);
        }
        self.read_prepared = false;

        if (!readable) {
            self.lib.display_cancel_read(raw);
            return 0;
        }

        if (self.lib.display_read_events(raw) < 0) return error.WaylandReadFailed;
        const d = self.lib.display_dispatch_pending(raw);
        if (d < 0) return error.WaylandDispatchFailed;
        return @intCast(d);
    }

    fn vtDeinit(ptr: *anyopaque) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(ptr));
        self.deinit();
    }

    // Registry & Global Listeners //

    const registry_listener = wl.Registry.Listener{
        .global = onRegistryGlobal,
        .global_remove = onRegistryGlobalRemove,
    };

    fn onRegistryGlobal(
        data: ?*anyopaque,
        registry: *wl.Registry,
        name: u32,
        iface_z: [*:0]const u8,
        version: u32,
    ) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        const lib = &self.lib;
        const iface = std.mem.span(iface_z);

        if (std.mem.eql(u8, iface, "wl_compositor")) {
            if (registry.bind(lib, name, wl.Compositor, @min(version, 6))) |c| {
                self.compositor = c;
                self.has_compositor = true;
            }
        } else if (std.mem.eql(u8, iface, "wl_subcompositor")) {
            self.subcompositor = registry.bind(lib, name, wl.Subcompositor, 1);
        } else if (std.mem.eql(u8, iface, "wl_shm")) {
            self.shm = registry.bind(lib, name, wl.Shm, 1);
        } else if (std.mem.eql(u8, iface, "xdg_wm_base")) {
            if (registry.bind(lib, name, xdg.WmBase, @min(version, 5))) |wm| {
                self.xdg_wm_base = wm;
                self.has_wm_base = true;
                wm.addListener(lib, &wm_base_listener, self);
            }
        } else if (std.mem.eql(u8, iface, "wl_seat")) {
            if (registry.bind(lib, name, wl.Seat, @min(version, 7))) |seat| {
                self.seat = seat;
                seat.addListener(lib, &seat_listener, self);
            }
        } else if (std.mem.eql(u8, iface, "zxdg_decoration_manager_v1")) {
            self.decoration_manager = registry.bind(lib, name, zxdg.DecorationManagerV1, 1);
        } else if (std.mem.eql(u8, iface, "wp_viewporter")) {
            self.viewporter = registry.bind(lib, name, wp.Viewporter, 1);
        } else if (std.mem.eql(u8, iface, "wp_fractional_scale_manager_v1")) {
            self.fractional_scale_manager = registry.bind(lib, name, wp.FractionalScaleManagerV1, 1);
        } else if (std.mem.eql(u8, iface, "wp_cursor_shape_manager_v1")) {
            self.cursor_shape_manager = registry.bind(lib, name, wp.CursorShapeManagerV1, @min(version, 2));
        } else if (std.mem.eql(u8, iface, "zwp_pointer_constraints_v1")) {
            self.pointer_constraints = registry.bind(lib, name, zwp.PointerConstraintsV1, 1);
        } else if (std.mem.eql(u8, iface, "zwp_idle_inhibit_manager_v1")) {
            self.idle_inhibit_manager = registry.bind(lib, name, zwp.IdleInhibitManagerV1, 1);
        } else if (std.mem.eql(u8, iface, "zwp_keyboard_shortcuts_inhibit_manager_v1")) {
            self.shortcuts_inhibit_manager = registry.bind(lib, name, zwp.KeyboardShortcutsInhibitManagerV1, 1);
        } else if (std.mem.eql(u8, iface, "xdg_wm_dialog_v1")) {
            self.xdg_wm_dialog = registry.bind(lib, name, xdg.WmDialogV1, 1);
        } else if (std.mem.eql(u8, iface, "wp_tearing_control_manager_v1")) {
            self.tearing_control_manager = registry.bind(lib, name, wp.TearingControlManagerV1, 1);
        } else if (std.mem.eql(u8, iface, "zwlr_layer_shell_v1")) {
            self.layer_shell = registry.bind(lib, name, zwlr.LayerShellV1, @min(version, 4));
        } else if (std.mem.eql(u8, iface, "zwp_primary_selection_device_manager_v1")) {
            self.primary_selection_manager = registry.bind(lib, name, zwp.PrimarySelectionDeviceManagerV1, 1);
        } else if (std.mem.eql(u8, iface, "zwp_relative_pointer_manager_v1")) {
            self.relative_pointer_manager = registry.bind(lib, name, zwp.RelativePointerManagerV1, 1);
        } else if (std.mem.eql(u8, iface, "zwp_pointer_gestures_v1")) {
            self.pointer_gestures = registry.bind(lib, name, zwp.PointerGesturesV1, @min(version, 3));
        } else if (std.mem.eql(u8, iface, "zwp_tablet_manager_v2")) {
            self.tablet_manager = registry.bind(lib, name, zwp.TabletManagerV2, @min(version, 2));
        } else if (std.mem.eql(u8, iface, "wl_data_device_manager")) {
            self.data_device_manager = registry.bind(lib, name, wl.DataDeviceManager, @min(version, 3));
        } else if (std.mem.eql(u8, iface, "zwp_text_input_manager_v3")) {
            self.text_input_manager = registry.bind(lib, name, zwp.TextInputManagerV3, 1);
        } else if (std.mem.eql(u8, iface, "xdg_activation_v1")) {
            self.activation = registry.bind(lib, name, xdg.ActivationV1, 1);
        }

        if (self.on_global) |hook| {
            const hook_ctx = self.on_global_ctx orelse @as(*anyopaque, @ptrCast(self));
            hook(hook_ctx, registry, name, iface, version);
        }
    }

    fn onRegistryGlobalRemove(data: ?*anyopaque, registry: *wl.Registry, name: u32) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        if (self.on_global_remove) |hook| {
            const hook_ctx = self.on_global_ctx orelse @as(*anyopaque, @ptrCast(self));
            hook(hook_ctx, registry, name);
        }
    }

    const wm_base_listener = xdg.WmBase.Listener{
        .ping = onWmBasePing,
    };

    fn onWmBasePing(data: ?*anyopaque, wm_base: *xdg.WmBase, serial: u32) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        wm_base.pong(&self.lib, serial);
    }

    // Seat / Pointer / Keyboard / Relative Pointer / IME //

    const seat_listener = wl.Seat.Listener{
        .capabilities = onSeatCapabilities,
        .name = onSeatName,
    };

    fn bindSeatDevices(self: *WaylandDisplay) void {
        const lib = &self.lib;
        if (self.pointer) |p| {
            if (self.cursor_shape_device == null) {
                if (self.cursor_shape_manager) |csm| {
                    self.cursor_shape_device = csm.getPointer(lib, p);
                }
            }
            if (self.relative_pointer == null) {
                if (self.relative_pointer_manager) |rpm| {
                    if (rpm.getRelativePointer(lib, p)) |rp| {
                        self.relative_pointer = rp;
                        rp.addListener(lib, &relative_pointer_listener, self);
                    }
                }
            }
            if (self.pointer_gestures) |pgs| {
                if (self.swipe_gesture == null) {
                    if (pgs.getSwipeGesture(lib, p)) |sg| {
                        self.swipe_gesture = sg;
                        sg.addListener(lib, &swipe_listener, self);
                    }
                }
                if (self.pinch_gesture == null) {
                    if (pgs.getPinchGesture(lib, p)) |pg| {
                        self.pinch_gesture = pg;
                        pg.addListener(lib, &pinch_listener, self);
                    }
                }
            }
        }
        const seat = self.seat orelse return;
        if (self.tablet_seat == null) {
            if (self.tablet_manager) |tm| {
                if (tm.getTabletSeat(lib, seat)) |ts| {
                    self.tablet_seat = ts;
                    ts.addListener(lib, &tablet_seat_listener, self);
                }
            }
        }
        if (self.data_device == null) {
            if (self.data_device_manager) |ddm| {
                if (ddm.getDataDevice(lib, seat)) |dd| {
                    self.data_device = dd;
                    dd.addListener(lib, &data_device_listener, self);
                }
            }
        }
        if (self.primary_selection_device == null) {
            if (self.primary_selection_manager) |psm| {
                if (psm.getDevice(lib, seat)) |psd| {
                    self.primary_selection_device = psd;
                    psd.addListener(lib, &primary_device_listener, self);
                }
            }
        }
        if (self.text_input == null) {
            if (self.text_input_manager) |tim| {
                if (tim.getTextInput(lib, seat)) |ti| {
                    self.text_input = ti;
                    ti.addListener(lib, &text_input_listener, self);
                }
            }
        }
    }

    fn onSeatCapabilities(data: ?*anyopaque, seat: *wl.Seat, caps: u32) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        const lib = &self.lib;

        // A device that comes back needs a new object: the old one gets no more events.
        if ((caps & wl.Seat.CAPABILITY_POINTER) == 0) self.releasePointer();
        if ((caps & wl.Seat.CAPABILITY_KEYBOARD) == 0) self.releaseKeyboard();
        if ((caps & wl.Seat.CAPABILITY_TOUCH) == 0) self.releaseTouch();

        if ((caps & wl.Seat.CAPABILITY_POINTER) != 0 and self.pointer == null) {
            if (seat.getPointer(lib)) |p| {
                self.pointer = p;
                p.addListener(lib, &pointer_listener, self);
                for (self.windows.items) |win| win.applyCursorGrab();
            }
        }
        if ((caps & wl.Seat.CAPABILITY_KEYBOARD) != 0 and self.keyboard == null) {
            if (seat.getKeyboard(lib)) |k| {
                self.keyboard = k;
                k.addListener(lib, &keyboard_listener, self);
            }
        }
        if ((caps & wl.Seat.CAPABILITY_TOUCH) != 0 and self.touch == null) {
            if (seat.getTouch(lib)) |t| {
                self.touch = t;
                t.addListener(lib, &touch_listener, self);
            }
        }
        self.bindSeatDevices();
    }

    /// With everything that was made for it.
    fn releasePointer(self: *WaylandDisplay) void {
        const lib = &self.lib;
        const p = self.pointer orelse return;
        for (self.windows.items) |win| win.destroyCursorGrab();
        if (self.cursor_shape_device) |csd| csd.destroy(lib);
        if (self.relative_pointer) |rp| rp.destroy(lib);
        if (self.swipe_gesture) |sg| sg.destroy(lib);
        if (self.pinch_gesture) |pg| pg.destroy(lib);
        self.cursor_shape_device = null;
        self.relative_pointer = null;
        self.swipe_gesture = null;
        self.pinch_gesture = null;
        self.gesture_focus_window = null;
        p.release(lib);
        self.pointer = null;

        self.pointer_focus_csd = null;
        if (self.pointer_focus_window) |win| {
            self.events.push(.{ .pointer_leave = win.window_id });
            self.pointer_focus_window = null;
        }
    }

    fn releaseKeyboard(self: *WaylandDisplay) void {
        const k = self.keyboard orelse return;
        k.release(&self.lib);
        self.keyboard = null;
        self.repeat_key = null;
        if (self.keyboard_focus_window) |win| {
            self.events.push(.{ .focus_changed = .{ .window_id = win.window_id, .focused = false } });
            self.keyboard_focus_window = null;
        }
    }

    fn releaseTouch(self: *WaylandDisplay) void {
        const t = self.touch orelse return;
        t.release(&self.lib);
        self.touch = null;
        if (self.touch_focus_window) |win| {
            self.events.push(.{ .touch_cancel = win.window_id });
            self.touch_focus_window = null;
        }
    }

    fn onSeatName(_: ?*anyopaque, _: *wl.Seat, _: [*:0]const u8) callconv(.c) void {}

    const pointer_listener = wl.Pointer.Listener{
        .enter = onPointerEnter,
        .leave = onPointerLeave,
        .motion = onPointerMotion,
        .button = onPointerButton,
        .axis = onPointerAxis,
        .frame = onPointerFrame,
        .axis_source = onPointerAxisSource,
        .axis_stop = onPointerAxisStop,
        .axis_discrete = onPointerAxisDiscrete,
        .axis_value120 = onPointerAxisValue120,
        .axis_relative_direction = onPointerAxisRelativeDirection,
        .warp = onPointerWarp,
    };

    fn onPointerEnter(
        data: ?*anyopaque,
        _: *wl.Pointer,
        serial: u32,
        surface: ?*wl.Surface,
        sx: abi.wl_fixed_t,
        sy: abi.wl_fixed_t,
    ) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.last_serial = serial;
        self.last_pointer_x = abi.fixedToDouble(sx);
        self.last_pointer_y = abi.fixedToDouble(sy);

        if (self.findWindowByCsdSurface(surface)) |win| {
            self.pointer_focus_csd = win;
            self.pointer_focus_window = null;
            return;
        }
        self.pointer_focus_csd = null;
        if (self.findWindowBySurface(surface)) |win| {
            self.pointer_focus_window = win;
            self.applyCursor(win.cursor_icon, win.cursor_visible);
            self.events.push(.{
                .pointer_enter = .{
                    .window_id = win.window_id,
                    .x = self.last_pointer_x,
                    .y = self.last_pointer_y,
                },
            });
        }
    }

    fn onPointerLeave(data: ?*anyopaque, _: *wl.Pointer, serial: u32, _: ?*wl.Surface) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.last_serial = serial;
        self.pointer_focus_csd = null;
        if (self.pointer_focus_window) |win| {
            self.events.push(.{ .pointer_leave = win.window_id });
            self.pointer_focus_window = null;
        }
    }

    fn onPointerMotion(
        data: ?*anyopaque,
        _: *wl.Pointer,
        _: u32,
        sx: abi.wl_fixed_t,
        sy: abi.wl_fixed_t,
    ) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.last_pointer_x = abi.fixedToDouble(sx);
        self.last_pointer_y = abi.fixedToDouble(sy);
        if (self.pointer_focus_window) |win| {
            self.events.push(.{
                .pointer_motion = .{
                    .window_id = win.window_id,
                    .x = self.last_pointer_x,
                    .y = self.last_pointer_y,
                },
            });
        }
    }

    fn onPointerButton(
        data: ?*anyopaque,
        _: *wl.Pointer,
        serial: u32,
        _: u32,
        button: u32,
        state: u32,
    ) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.last_serial = serial;

        if (self.pointer_focus_csd) |win| {
            if (state == 1 and button == @backingInt(events.MouseButton.left)) {
                if (win.csd) |*csd| {
                    if (csd.isCloseButtonHit(self.last_pointer_x, self.last_pointer_y)) {
                        self.events.push(.{ .close_requested = win.window_id });
                    } else if (self.seat) |seat| {
                        if (csd.resizeEdgeHit(self.last_pointer_x, self.last_pointer_y)) |edge| {
                            if (win.xdg_toplevel) |xt| xt.resize(&self.lib, seat, serial, edge);
                        } else {
                            if (win.xdg_toplevel) |xt| xt.move(&self.lib, seat, serial);
                        }
                    }
                }
            }
            return;
        }

        if (self.pointer_focus_window) |win| {
            self.events.push(.{
                .pointer_button = .{
                    .window_id = win.window_id,
                    .button = @fromBackingInt(@intCast(button)),
                    .state = if (state == 1) .pressed else .released,
                    .x = self.last_pointer_x,
                    .y = self.last_pointer_y,
                },
            });
        }
    }

    fn onPointerAxis(data: ?*anyopaque, _: *wl.Pointer, _: u32, axis: u32, value: abi.wl_fixed_t) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        if (self.pointer_focus_window) |win| {
            const v = abi.fixedToDouble(value);
            self.events.push(.{
                .pointer_scroll = .{
                    .window_id = win.window_id,
                    .dx = if (axis == 1) v else 0.0,
                    .dy = if (axis == 0) v else 0.0,
                },
            });
        }
    }

    fn onPointerFrame(_: ?*anyopaque, _: *wl.Pointer) callconv(.c) void {}
    fn onPointerAxisSource(_: ?*anyopaque, _: *wl.Pointer, _: u32) callconv(.c) void {}
    fn onPointerAxisStop(_: ?*anyopaque, _: *wl.Pointer, _: u32, _: u32) callconv(.c) void {}
    fn onPointerAxisDiscrete(_: ?*anyopaque, _: *wl.Pointer, _: u32, _: i32) callconv(.c) void {}
    fn onPointerAxisValue120(_: ?*anyopaque, _: *wl.Pointer, _: u32, _: i32) callconv(.c) void {}
    fn onPointerAxisRelativeDirection(_: ?*anyopaque, _: *wl.Pointer, _: u32, _: u32) callconv(.c) void {}
    fn onPointerWarp(_: ?*anyopaque, _: *wl.Pointer, _: abi.wl_fixed_t, _: abi.wl_fixed_t) callconv(.c) void {}

    const relative_pointer_listener = zwp.RelativePointerV1.Listener{
        .relative_motion = onRelativeMotion,
    };

    fn onRelativeMotion(
        data: ?*anyopaque,
        _: *zwp.RelativePointerV1,
        _: u32,
        _: u32,
        dx: abi.wl_fixed_t,
        dy: abi.wl_fixed_t,
        dx_unaccel: abi.wl_fixed_t,
        dy_unaccel: abi.wl_fixed_t,
    ) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.events.push(.{
            .raw_pointer_delta = .{
                .dx = abi.fixedToDouble(dx),
                .dy = abi.fixedToDouble(dy),
                .dx_unaccel = abi.fixedToDouble(dx_unaccel),
                .dy_unaccel = abi.fixedToDouble(dy_unaccel),
            },
        });
    }

    const keyboard_listener = wl.Keyboard.Listener{
        .keymap = onKeyboardKeymap,
        .enter = onKeyboardEnter,
        .leave = onKeyboardLeave,
        .key = onKeyboardKey,
        .modifiers = onKeyboardModifiers,
        .repeat_info = onKeyboardRepeatInfo,
    };

    fn onKeyboardKeymap(data: ?*anyopaque, _: *wl.Keyboard, format: u32, fd: i32, size: u32) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        defer _ = std.os.linux.close(fd);
        if (format == 1) {
            self.xkb.loadKeymapFromFd(fd, size);
        }
    }

    fn onKeyboardEnter(
        data: ?*anyopaque,
        _: *wl.Keyboard,
        serial: u32,
        surface: ?*wl.Surface,
        _: *abi.wl_array,
    ) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.last_serial = serial;
        if (self.findWindowBySurface(surface)) |win| {
            self.keyboard_focus_window = win;
            self.events.push(.{
                .focus_changed = .{
                    .window_id = win.window_id,
                    .focused = true,
                },
            });
        }
    }

    fn onKeyboardLeave(data: ?*anyopaque, _: *wl.Keyboard, serial: u32, _: ?*wl.Surface) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.last_serial = serial;
        self.repeat_key = null;
        if (self.keyboard_focus_window) |win| {
            self.events.push(.{
                .focus_changed = .{
                    .window_id = win.window_id,
                    .focused = false,
                },
            });
            self.keyboard_focus_window = null;
        }
    }

    fn flushPendingRelease(self: *WaylandDisplay) void {
        if (self.pending_release) |pr| {
            self.pending_release = null;
            if (self.repeat_key == pr.key) self.repeat_key = null;
            const tr = self.xkb.translateKey(pr.key + 8, false);
            self.events.push(.{
                .key = .{
                    .window_id = pr.window_id,
                    .scancode = pr.key,
                    .keysym = tr.keysym,
                    .key = events.Key.fromKeysym(tr.keysym),
                    .state = .released,
                    .modifiers = self.xkb.modifiers(),
                    .utf8_len = tr.utf8_len,
                    .utf8_buf = tr.utf8_buf,
                },
            });
        }
    }

    fn onKeyboardKey(
        data: ?*anyopaque,
        _: *wl.Keyboard,
        serial: u32,
        time: u32,
        key: u32,
        state: u32,
    ) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.last_serial = serial;
        const win = self.keyboard_focus_window orelse return;
        const pressed = (state == 1);

        if (!pressed) {
            self.flushPendingRelease();
            self.pending_release = .{ .key = key, .time = time, .window_id = win.window_id };
            return;
        }

        var is_repeat = false;
        if (self.pending_release) |pr| {
            if (pr.key == key and pr.window_id == win.window_id) {
                is_repeat = true;
                self.pending_release = null;
            } else {
                self.flushPendingRelease();
            }
        }

        if (!is_repeat) {
            self.repeat_key = key;
            self.repeat_next_ms = self.nowMs() + @as(i64, @max(self.repeat_delay, 0));
        }

        const tr = self.xkb.translateKey(key + 8, true);
        self.events.push(.{
            .key = .{
                .window_id = win.window_id,
                .scancode = key,
                .keysym = tr.keysym,
                .key = events.Key.fromKeysym(tr.keysym),
                .state = if (is_repeat) .repeat else .pressed,
                .modifiers = self.xkb.modifiers(),
                .utf8_len = tr.utf8_len,
                .utf8_buf = tr.utf8_buf,
            },
        });
    }

    fn onKeyboardModifiers(
        data: ?*anyopaque,
        _: *wl.Keyboard,
        serial: u32,
        mods_depressed: u32,
        mods_latched: u32,
        mods_locked: u32,
        group: u32,
    ) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.last_serial = serial;
        self.xkb.updateMask(mods_depressed, mods_latched, mods_locked, 0, 0, group);
        if (self.keyboard_focus_window) |win| {
            self.events.push(.{
                .modifiers_changed = .{
                    .window_id = win.window_id,
                    .modifiers = self.xkb.modifiers(),
                },
            });
        }
    }

    fn onKeyboardRepeatInfo(data: ?*anyopaque, _: *wl.Keyboard, rate: i32, delay: i32) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.repeat_rate = rate;
        self.repeat_delay = delay;
    }

    const text_input_listener = zwp.TextInputV3.Listener{
        .enter = onImeEnter,
        .leave = onImeLeave,
        .preedit_string = onImePreedit,
        .commit_string = onImeCommit,
        .delete_surrounding_text = onImeDeleteSurrounding,
        .done = onImeDone,
        .action = onImeAction,
        .language = onImeLanguage,
        .preedit_hint = onImePreeditHint,
    };

    fn onImeEnter(data: ?*anyopaque, ti: *zwp.TextInputV3, surface: ?*wl.Surface) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.ime_focus_window = self.findWindowBySurface(surface);
        ti.enable(&self.lib);
        if (self.ime_focus_window) |win| {
            if (win.ime_cursor_area) |r| {
                ti.setCursorRectangle(&self.lib, r.x, r.y, @intCast(r.width), @intCast(r.height));
            }
        }
        ti.commit(&self.lib);
    }

    fn onImeLeave(data: ?*anyopaque, ti: *zwp.TextInputV3, _: ?*wl.Surface) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.ime_focus_window = null;
        ti.disable(&self.lib);
        ti.commit(&self.lib);
    }

    fn onImePreedit(
        data: ?*anyopaque,
        _: *zwp.TextInputV3,
        text_z: ?[*:0]const u8,
        cursor_begin: i32,
        cursor_end: i32,
    ) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        const win = self.ime_focus_window orelse return;
        const text = if (text_z) |tz| self.events.allocText(std.mem.span(tz)) else "";
        self.events.push(.{
            .ime_preedit = .{
                .window_id = win.window_id,
                .text = text,
                .cursor_begin = cursor_begin,
                .cursor_end = cursor_end,
            },
        });
    }

    fn onImeCommit(data: ?*anyopaque, _: *zwp.TextInputV3, text_z: ?[*:0]const u8) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        const win = self.ime_focus_window orelse return;
        const text = if (text_z) |tz| self.events.allocText(std.mem.span(tz)) else "";
        self.events.push(.{
            .ime_commit = .{
                .window_id = win.window_id,
                .text = text,
            },
        });
    }

    fn onImeDeleteSurrounding(_: ?*anyopaque, _: *zwp.TextInputV3, _: u32, _: u32) callconv(.c) void {}
    fn onImeDone(_: ?*anyopaque, _: *zwp.TextInputV3, _: u32) callconv(.c) void {}
    fn onImeAction(_: ?*anyopaque, _: *zwp.TextInputV3, _: u32, _: u32) callconv(.c) void {}
    fn onImeLanguage(_: ?*anyopaque, _: *zwp.TextInputV3, _: [*:0]const u8) callconv(.c) void {}
    fn onImePreeditHint(_: ?*anyopaque, _: *zwp.TextInputV3, _: u32, _: u32, _: u32) callconv(.c) void {}

    // Touch //

    const touch_listener = wl.Touch.Listener{
        .down = onTouchDown,
        .up = onTouchUp,
        .motion = onTouchMotion,
        .frame = onTouchFrame,
        .cancel = onTouchCancel,
        .shape = onTouchShape,
        .orientation = onTouchOrientation,
    };

    fn onTouchDown(data: ?*anyopaque, _: *wl.Touch, serial: u32, _: u32, surface: ?*wl.Surface, id: i32, x: abi.wl_fixed_t, y: abi.wl_fixed_t) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.last_serial = serial;
        const win = self.findWindowBySurface(surface) orelse return;
        self.touch_focus_window = win;
        self.events.push(.{ .touch_down = .{
            .window_id = win.window_id,
            .id = id,
            .x = abi.fixedToDouble(x),
            .y = abi.fixedToDouble(y),
        } });
    }

    fn onTouchUp(data: ?*anyopaque, _: *wl.Touch, serial: u32, _: u32, id: i32) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.last_serial = serial;
        const win = self.touch_focus_window orelse return;
        self.events.push(.{ .touch_up = .{ .window_id = win.window_id, .id = id, .x = 0, .y = 0 } });
    }

    fn onTouchMotion(data: ?*anyopaque, _: *wl.Touch, _: u32, id: i32, x: abi.wl_fixed_t, y: abi.wl_fixed_t) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        const win = self.touch_focus_window orelse return;
        self.events.push(.{ .touch_motion = .{
            .window_id = win.window_id,
            .id = id,
            .x = abi.fixedToDouble(x),
            .y = abi.fixedToDouble(y),
        } });
    }

    fn onTouchCancel(data: ?*anyopaque, _: *wl.Touch) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        if (self.touch_focus_window) |win| {
            self.events.push(.{ .touch_cancel = win.window_id });
            self.touch_focus_window = null;
        }
    }

    fn onTouchFrame(_: ?*anyopaque, _: *wl.Touch) callconv(.c) void {}
    fn onTouchShape(_: ?*anyopaque, _: *wl.Touch, _: i32, _: abi.wl_fixed_t, _: abi.wl_fixed_t) callconv(.c) void {}
    fn onTouchOrientation(_: ?*anyopaque, _: *wl.Touch, _: i32, _: abi.wl_fixed_t) callconv(.c) void {}

    // Trackpad Gestures //

    const swipe_listener = zwp.PointerGestureSwipeV1.Listener{
        .begin = onSwipeBegin,
        .update = onSwipeUpdate,
        .end = onSwipeEnd,
    };

    fn onSwipeBegin(data: ?*anyopaque, _: *zwp.PointerGestureSwipeV1, serial: u32, _: u32, surface: ?*wl.Surface, fingers: u32) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.last_serial = serial;
        const win = self.findWindowBySurface(surface) orelse return;
        self.gesture_focus_window = win;
        self.events.push(.{ .gesture_swipe = .{
            .window_id = win.window_id,
            .phase = .begin,
            .fingers = fingers,
            .dx = 0,
            .dy = 0,
        } });
    }

    fn onSwipeUpdate(data: ?*anyopaque, _: *zwp.PointerGestureSwipeV1, _: u32, dx: abi.wl_fixed_t, dy: abi.wl_fixed_t) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        const win = self.gesture_focus_window orelse return;
        self.events.push(.{ .gesture_swipe = .{
            .window_id = win.window_id,
            .phase = .update,
            .fingers = 0,
            .dx = @floatCast(abi.fixedToDouble(dx)),
            .dy = @floatCast(abi.fixedToDouble(dy)),
        } });
    }

    fn onSwipeEnd(data: ?*anyopaque, _: *zwp.PointerGestureSwipeV1, serial: u32, _: u32, cancelled: i32) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.last_serial = serial;
        const win = self.gesture_focus_window orelse return;
        self.gesture_focus_window = null;
        self.events.push(.{ .gesture_swipe = .{
            .window_id = win.window_id,
            .phase = if (cancelled != 0) .cancelled else .end,
            .fingers = 0,
            .dx = 0,
            .dy = 0,
        } });
    }

    const pinch_listener = zwp.PointerGesturePinchV1.Listener{
        .begin = onPinchBegin,
        .update = onPinchUpdate,
        .end = onPinchEnd,
    };

    fn onPinchBegin(data: ?*anyopaque, _: *zwp.PointerGesturePinchV1, serial: u32, _: u32, surface: ?*wl.Surface, fingers: u32) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.last_serial = serial;
        const win = self.findWindowBySurface(surface) orelse return;
        self.gesture_focus_window = win;
        self.events.push(.{ .gesture_pinch = .{
            .window_id = win.window_id,
            .phase = .begin,
            .fingers = fingers,
            .dx = 0,
            .dy = 0,
            .scale = 1,
            .rotation = 0,
        } });
    }

    fn onPinchUpdate(
        data: ?*anyopaque,
        _: *zwp.PointerGesturePinchV1,
        _: u32,
        dx: abi.wl_fixed_t,
        dy: abi.wl_fixed_t,
        scale: abi.wl_fixed_t,
        rotation: abi.wl_fixed_t,
    ) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        const win = self.gesture_focus_window orelse return;
        self.events.push(.{ .gesture_pinch = .{
            .window_id = win.window_id,
            .phase = .update,
            .fingers = 0,
            .dx = @floatCast(abi.fixedToDouble(dx)),
            .dy = @floatCast(abi.fixedToDouble(dy)),
            .scale = @floatCast(abi.fixedToDouble(scale)),
            .rotation = @floatCast(abi.fixedToDouble(rotation)),
        } });
    }

    fn onPinchEnd(data: ?*anyopaque, _: *zwp.PointerGesturePinchV1, serial: u32, _: u32, cancelled: i32) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.last_serial = serial;
        const win = self.gesture_focus_window orelse return;
        self.gesture_focus_window = null;
        self.events.push(.{ .gesture_pinch = .{
            .window_id = win.window_id,
            .phase = if (cancelled != 0) .cancelled else .end,
            .fingers = 0,
            .dx = 0,
            .dy = 0,
            .scale = 1,
            .rotation = 0,
        } });
    }

    // Tablet / Stylus //

    const tablet_seat_listener = zwp.TabletSeatV2.Listener{
        .tablet_added = onTabletAdded,
        .tool_added = onTabletToolAdded,
        .pad_added = onTabletPadAdded,
    };

    fn onTabletAdded(_: ?*anyopaque, _: *zwp.TabletSeatV2, _: ?*zwp.TabletV2) callconv(.c) void {}
    fn onTabletPadAdded(_: ?*anyopaque, _: *zwp.TabletSeatV2, _: ?*zwp.TabletPadV2) callconv(.c) void {}

    fn onTabletToolAdded(data: ?*anyopaque, _: *zwp.TabletSeatV2, tool: ?*zwp.TabletToolV2) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        if (tool) |t| {
            t.addListener(&self.lib, &tablet_tool_listener, self);
        }
    }

    const tablet_tool_listener = zwp.TabletToolV2.Listener{
        .type = onTabletType,
        .hardware_serial = onTabletHwSerial,
        .hardware_id_wacom = onTabletHwWacom,
        .capability = onTabletCap,
        .done = onTabletDone,
        .removed = onTabletRemoved,
        .proximity_in = onTabletProximityIn,
        .proximity_out = onTabletProximityOut,
        .down = onTabletDown,
        .up = onTabletUp,
        .motion = onTabletMotion,
        .pressure = onTabletPressure,
        .distance = onTabletDistance,
        .tilt = onTabletTilt,
        .rotation = onTabletRotation,
        .slider = onTabletSlider,
        .wheel = onTabletWheel,
        .button = onTabletButton,
        .frame = onTabletFrame,
    };

    fn onTabletType(_: ?*anyopaque, _: *zwp.TabletToolV2, _: u32) callconv(.c) void {}
    fn onTabletHwSerial(_: ?*anyopaque, _: *zwp.TabletToolV2, _: u32, _: u32) callconv(.c) void {}
    fn onTabletHwWacom(_: ?*anyopaque, _: *zwp.TabletToolV2, _: u32, _: u32) callconv(.c) void {}
    fn onTabletCap(_: ?*anyopaque, _: *zwp.TabletToolV2, _: u32) callconv(.c) void {}
    fn onTabletDone(_: ?*anyopaque, _: *zwp.TabletToolV2) callconv(.c) void {}
    fn onTabletRemoved(_: ?*anyopaque, _: *zwp.TabletToolV2) callconv(.c) void {}
    fn onTabletDistance(_: ?*anyopaque, _: *zwp.TabletToolV2, _: u32) callconv(.c) void {}
    fn onTabletRotation(_: ?*anyopaque, _: *zwp.TabletToolV2, _: abi.wl_fixed_t) callconv(.c) void {}
    fn onTabletSlider(_: ?*anyopaque, _: *zwp.TabletToolV2, _: i32) callconv(.c) void {}
    fn onTabletWheel(_: ?*anyopaque, _: *zwp.TabletToolV2, _: abi.wl_fixed_t, _: i32) callconv(.c) void {}

    fn onTabletProximityIn(data: ?*anyopaque, _: *zwp.TabletToolV2, serial: u32, _: ?*zwp.TabletV2, surface: ?*wl.Surface) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.last_serial = serial;
        const win = self.findWindowBySurface(surface) orelse return;
        self.tablet_focus_window = win;
        self.events.push(.{ .tablet_proximity = .{ .window_id = win.window_id, .in_proximity = true } });
    }

    fn onTabletProximityOut(data: ?*anyopaque, _: *zwp.TabletToolV2) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        if (self.tablet_focus_window) |win| {
            self.events.push(.{ .tablet_proximity = .{ .window_id = win.window_id, .in_proximity = false } });
            self.tablet_focus_window = null;
        }
    }

    fn onTabletDown(data: ?*anyopaque, _: *zwp.TabletToolV2, serial: u32) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.last_serial = serial;
        const win = self.tablet_focus_window orelse return;
        self.events.push(.{ .tablet_button = .{ .window_id = win.window_id, .button = 0, .state = .pressed } });
    }

    fn onTabletUp(data: ?*anyopaque, _: *zwp.TabletToolV2) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        const win = self.tablet_focus_window orelse return;
        self.events.push(.{ .tablet_button = .{ .window_id = win.window_id, .button = 0, .state = .released } });
    }

    fn onTabletMotion(data: ?*anyopaque, _: *zwp.TabletToolV2, x: abi.wl_fixed_t, y: abi.wl_fixed_t) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.tablet_x = abi.fixedToDouble(x);
        self.tablet_y = abi.fixedToDouble(y);
    }

    fn onTabletPressure(data: ?*anyopaque, _: *zwp.TabletToolV2, pressure: u32) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.tablet_pressure = @as(f32, @floatFromInt(pressure)) / 65535.0;
    }

    fn onTabletTilt(data: ?*anyopaque, _: *zwp.TabletToolV2, tx: abi.wl_fixed_t, ty: abi.wl_fixed_t) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.tablet_tilt_x = @floatCast(abi.fixedToDouble(tx));
        self.tablet_tilt_y = @floatCast(abi.fixedToDouble(ty));
    }

    fn onTabletButton(data: ?*anyopaque, _: *zwp.TabletToolV2, serial: u32, button: u32, state: u32) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.last_serial = serial;
        const win = self.tablet_focus_window orelse return;
        self.events.push(.{ .tablet_button = .{
            .window_id = win.window_id,
            .button = button,
            .state = if (state == zwp.TabletToolV2.BUTTON_STATE_PRESSED) .pressed else .released,
        } });
    }

    fn onTabletFrame(data: ?*anyopaque, _: *zwp.TabletToolV2, _: u32) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        const win = self.tablet_focus_window orelse return;
        self.events.push(.{ .tablet_motion = .{
            .window_id = win.window_id,
            .x = self.tablet_x,
            .y = self.tablet_y,
            .pressure = self.tablet_pressure,
            .tilt_x = self.tablet_tilt_x,
            .tilt_y = self.tablet_tilt_y,
        } });
    }

    // Drag & Drop //

    const data_device_listener = wl.DataDevice.Listener{
        .data_offer = onDataOffer,
        .enter = onDndEnter,
        .leave = onDndLeave,
        .motion = onDndMotion,
        .drop = onDndDrop,
        .selection = onDataSelection,
    };

    const data_offer_listener = wl.DataOffer.Listener{
        .offer = onDataOfferMime,
        .source_actions = onDataOfferActions,
        .action = onDataOfferAction,
    };

    fn onDataOffer(data: ?*anyopaque, _: *wl.DataDevice, id: ?*wl.DataOffer) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.clearMimeList(&self.pending_offer_mimes);
        if (id) |offer| {
            offer.addListener(&self.lib, &data_offer_listener, self);
        }
    }

    fn onDataOfferMime(data: ?*anyopaque, _: *wl.DataOffer, mime_z: [*:0]const u8) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        const mime = std.mem.span(mime_z);
        if (std.mem.eql(u8, mime, "text/uri-list")) {
            self.dnd_has_uri_list = true;
        }
        const dup = self.allocator.dupe(u8, mime) catch return;
        self.pending_offer_mimes.append(self.allocator, dup) catch self.allocator.free(dup);
    }

    fn onDataOfferActions(_: ?*anyopaque, _: *wl.DataOffer, _: u32) callconv(.c) void {}
    fn onDataOfferAction(_: ?*anyopaque, _: *wl.DataOffer, _: u32) callconv(.c) void {}
    fn onDataSelection(data: ?*anyopaque, _: *wl.DataDevice, id: ?*wl.DataOffer) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        if (self.clipboard_offer) |old| old.destroy(&self.lib);
        self.clipboard_offer = id;
        // The whole list is replaced, so its memory has to go too.
        self.freeMimeList(&self.clipboard_offer_mimes);
        self.clipboard_offer_mimes = .empty;
        if (id != null) {
            self.clipboard_offer_mimes = self.pending_offer_mimes;
            self.pending_offer_mimes = .empty;
        }
    }

    fn freeOwnedEntries(self: *WaylandDisplay, entries: *[]OwnedClipboardEntry) void {
        for (entries.*) |e| {
            self.allocator.free(e.mime_type);
            self.allocator.free(e.data);
        }
        if (entries.len > 0) self.allocator.free(entries.*);
        entries.* = &.{};
    }

    fn cloneEntries(self: *WaylandDisplay, entries: []const types.ClipboardEntry) ![]OwnedClipboardEntry {
        const out = try self.allocator.alloc(OwnedClipboardEntry, entries.len);
        var built: usize = 0;
        errdefer {
            for (out[0..built]) |e| {
                self.allocator.free(e.mime_type);
                self.allocator.free(e.data);
            }
            self.allocator.free(out);
        }
        for (entries, 0..) |e, i| {
            const m = try self.allocator.dupe(u8, e.mime_type);
            errdefer self.allocator.free(m);
            const d = try self.allocator.dupe(u8, e.data);
            out[i] = .{ .mime_type = m, .data = d };
            built += 1;
        }
        return out;
    }

    fn clearMimeList(self: *WaylandDisplay, list: *std.ArrayListUnmanaged([]u8)) void {
        for (list.items) |s| self.allocator.free(s);
        list.clearRetainingCapacity();
    }

    fn freeMimeList(self: *WaylandDisplay, list: *std.ArrayListUnmanaged([]u8)) void {
        for (list.items) |s| self.allocator.free(s);
        list.deinit(self.allocator);
    }

    // Cursor & Clipboard helpers //

    pub fn applyCursor(self: *WaylandDisplay, icon: types.CursorIcon, visible: bool) void {
        const p = self.pointer orelse return;
        if (!visible) {
            p.setCursor(&self.lib, self.last_serial, null, 0, 0);
            return;
        }
        const csd = self.cursor_shape_device orelse return;
        const shape: u32 = switch (icon) {
            .default => wp.CursorShapeDeviceV1.SHAPE_DEFAULT,
            .pointer => wp.CursorShapeDeviceV1.SHAPE_POINTER,
            .text => wp.CursorShapeDeviceV1.SHAPE_TEXT,
            .crosshair => wp.CursorShapeDeviceV1.SHAPE_CROSSHAIR,
            .grab => wp.CursorShapeDeviceV1.SHAPE_GRAB,
            .grabbing => wp.CursorShapeDeviceV1.SHAPE_GRABBING,
            .move => wp.CursorShapeDeviceV1.SHAPE_MOVE,
            .not_allowed => wp.CursorShapeDeviceV1.SHAPE_NOT_ALLOWED,
            .wait => wp.CursorShapeDeviceV1.SHAPE_WAIT,
            .progress => wp.CursorShapeDeviceV1.SHAPE_PROGRESS,
            .resize_n => wp.CursorShapeDeviceV1.SHAPE_N_RESIZE,
            .resize_s => wp.CursorShapeDeviceV1.SHAPE_S_RESIZE,
            .resize_e => wp.CursorShapeDeviceV1.SHAPE_E_RESIZE,
            .resize_w => wp.CursorShapeDeviceV1.SHAPE_W_RESIZE,
            .resize_ne => wp.CursorShapeDeviceV1.SHAPE_NE_RESIZE,
            .resize_nw => wp.CursorShapeDeviceV1.SHAPE_NW_RESIZE,
            .resize_se => wp.CursorShapeDeviceV1.SHAPE_SE_RESIZE,
            .resize_sw => wp.CursorShapeDeviceV1.SHAPE_SW_RESIZE,
        };
        csd.setShape(&self.lib, self.last_serial, shape);
    }

    const data_source_listener = wl.DataSource.Listener{
        .target = onDataSourceTarget,
        .send = onDataSourceSend,
        .cancelled = onDataSourceCancelled,
        .dnd_drop_performed = onDataSourceDnd,
        .dnd_finished = onDataSourceDnd,
        .action = onDataSourceAction,
    };

    fn onDataSourceTarget(_: ?*anyopaque, _: *wl.DataSource, _: ?[*:0]const u8) callconv(.c) void {}
    fn onDataSourceDnd(_: ?*anyopaque, _: *wl.DataSource) callconv(.c) void {}
    fn onDataSourceAction(_: ?*anyopaque, _: *wl.DataSource, _: u32) callconv(.c) void {}

    fn onDataSourceSend(data: ?*anyopaque, _: *wl.DataSource, mime_z: [*:0]const u8, fd: i32) callconv(.c) void {
        defer _ = std.os.linux.close(fd);
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        const req_mime = std.mem.span(mime_z);
        for (self.clipboard_entries) |e| {
            if (std.mem.eql(u8, e.mime_type, req_mime)) {
                _ = std.os.linux.write(fd, e.data.ptr, e.data.len);
                return;
            }
        }
    }

    fn onDataSourceCancelled(data: ?*anyopaque, src: *wl.DataSource) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        if (self.clipboard_source == src) {
            src.destroy(&self.lib);
            self.clipboard_source = null;
        }
    }

    const primary_device_listener = zwp.PrimarySelectionDeviceV1.Listener{
        .data_offer = onPrimaryDataOffer,
        .selection = onPrimarySelection,
    };

    const primary_offer_listener = zwp.PrimarySelectionOfferV1.Listener{
        .offer = onPrimaryOfferMime,
    };

    const primary_source_listener = zwp.PrimarySelectionSourceV1.Listener{
        .send = onPrimarySourceSend,
        .cancelled = onPrimarySourceCancelled,
    };

    fn onPrimaryDataOffer(data: ?*anyopaque, _: *zwp.PrimarySelectionDeviceV1, offer: ?*zwp.PrimarySelectionOfferV1) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.clearMimeList(&self.pending_primary_mimes);
        if (offer) |o| o.addListener(&self.lib, &primary_offer_listener, self);
    }

    fn onPrimaryOfferMime(data: ?*anyopaque, _: *zwp.PrimarySelectionOfferV1, mime_z: [*:0]const u8) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        const dup = self.allocator.dupe(u8, std.mem.span(mime_z)) catch return;
        self.pending_primary_mimes.append(self.allocator, dup) catch self.allocator.free(dup);
    }

    fn onPrimarySelection(data: ?*anyopaque, _: *zwp.PrimarySelectionDeviceV1, id: ?*zwp.PrimarySelectionOfferV1) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        if (self.primary_offer) |old| old.destroy(&self.lib);
        self.primary_offer = id;
        // The whole list is replaced, so its memory has to go too.
        self.freeMimeList(&self.primary_offer_mimes);
        self.primary_offer_mimes = .empty;
        if (id != null) {
            self.primary_offer_mimes = self.pending_primary_mimes;
            self.pending_primary_mimes = .empty;
        }
    }

    fn onPrimarySourceSend(data: ?*anyopaque, _: *zwp.PrimarySelectionSourceV1, mime_z: [*:0]const u8, fd: i32) callconv(.c) void {
        defer _ = std.os.linux.close(fd);
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        const req_mime = std.mem.span(mime_z);
        for (self.primary_entries) |e| {
            if (std.mem.eql(u8, e.mime_type, req_mime)) {
                _ = std.os.linux.write(fd, e.data.ptr, e.data.len);
                return;
            }
        }
    }

    fn onPrimarySourceCancelled(data: ?*anyopaque, src: *zwp.PrimarySelectionSourceV1) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        if (self.primary_source == src) {
            src.destroy(&self.lib);
            self.primary_source = null;
        }
    }

    fn vtSetClipboardEntries(ptr: *anyopaque, target: types.ClipboardTarget, entries: []const types.ClipboardEntry) anyerror!void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(ptr));
        const cloned = try self.cloneEntries(entries);
        errdefer {
            for (cloned) |e| {
                self.allocator.free(e.mime_type);
                self.allocator.free(e.data);
            }
            self.allocator.free(cloned);
        }

        switch (target) {
            .clipboard => {
                self.freeOwnedEntries(&self.clipboard_entries);
                self.clipboard_entries = cloned;

                const ddm = self.data_device_manager orelse return;
                const dd = self.data_device orelse return;
                if (self.clipboard_source) |old| old.destroy(&self.lib);
                const src = ddm.createDataSource(&self.lib) orelse return error.WaylandObjectCreationFailed;
                src.addListener(&self.lib, &data_source_listener, self);
                for (entries) |e| src.offer(&self.lib, e.mime_type.ptr);
                dd.setSelection(&self.lib, src, self.last_serial);
                self.clipboard_source = src;
            },
            .primary => {
                self.freeOwnedEntries(&self.primary_entries);
                self.primary_entries = cloned;

                const psm = self.primary_selection_manager orelse return;
                const psd = self.primary_selection_device orelse return;
                if (self.primary_source) |old| old.destroy(&self.lib);
                const src = psm.createSource(&self.lib) orelse return error.WaylandObjectCreationFailed;
                src.addListener(&self.lib, &primary_source_listener, self);
                for (entries) |e| src.offer(&self.lib, e.mime_type.ptr);
                psd.setSelection(&self.lib, src, self.last_serial);
                self.primary_source = src;
            },
        }
        _ = self.lib.display_flush(@ptrCast(self.display));
    }

    fn vtGetClipboardData(ptr: *anyopaque, target: types.ClipboardTarget, mime_type: [:0]const u8, allocator: std.mem.Allocator) anyerror!?[]u8 {
        const self: *WaylandDisplay = @ptrCast(@alignCast(ptr));

        // Fast-path if we own the selection
        const owned = if (target == .clipboard and self.clipboard_source != null)
            self.clipboard_entries
        else if (target == .primary and self.primary_source != null)
            self.primary_entries
        else
            &.{};
        for (owned) |e| {
            if (std.mem.eql(u8, e.mime_type, mime_type)) {
                return try allocator.dupe(u8, e.data);
            }
        }

        var fds: [2]std.posix.fd_t = undefined;
        if (std.os.linux.errno(std.os.linux.pipe2(&fds, .{})) != .SUCCESS) return null;

        switch (target) {
            .clipboard => {
                const offer = self.clipboard_offer orelse {
                    _ = std.os.linux.close(fds[0]);
                    _ = std.os.linux.close(fds[1]);
                    return null;
                };
                offer.receive(&self.lib, mime_type.ptr, fds[1]);
            },
            .primary => {
                const offer = self.primary_offer orelse {
                    _ = std.os.linux.close(fds[0]);
                    _ = std.os.linux.close(fds[1]);
                    return null;
                };
                offer.receive(&self.lib, mime_type.ptr, fds[1]);
            },
        }
        _ = std.os.linux.close(fds[1]);
        _ = self.lib.display_flush(@ptrCast(self.display));

        var out = std.ArrayListUnmanaged(u8).empty;
        errdefer out.deinit(allocator);
        var buf: [4096]u8 = undefined;
        const wl_fd = self.lib.display_get_fd(@ptrCast(self.display));

        // Non-blocking drain alongside Wayland dispatch so >64 KiB payloads never deadlock
        while (true) {
            var poll_fds = [_]std.posix.pollfd{
                .{ .fd = fds[0], .events = std.posix.POLL.IN, .revents = 0 },
                .{ .fd = wl_fd, .events = std.posix.POLL.IN, .revents = 0 },
            };
            const n = std.posix.poll(&poll_fds, 500) catch break;
            if (n == 0) break;

            if ((poll_fds[1].revents & std.posix.POLL.IN) != 0) {
                _ = vtDispatch(ptr) catch break;
            }
            if ((poll_fds[0].revents & std.posix.POLL.IN) != 0) {
                const rc = std.os.linux.read(fds[0], &buf, buf.len);
                if (std.os.linux.errno(rc) != .SUCCESS or rc == 0) break;
                try out.appendSlice(allocator, buf[0..rc]);
            } else if ((poll_fds[0].revents & (std.posix.POLL.HUP | std.posix.POLL.ERR)) != 0) {
                break;
            }
        }
        _ = std.os.linux.close(fds[0]);
        if (out.items.len == 0) {
            out.deinit(allocator);
            return null;
        }
        return try out.toOwnedSlice(allocator);
    }

    fn vtGetClipboardMimeTypes(ptr: *anyopaque, target: types.ClipboardTarget, allocator: std.mem.Allocator) anyerror![][]u8 {
        const self: *WaylandDisplay = @ptrCast(@alignCast(ptr));
        var list = std.ArrayListUnmanaged([]u8).empty;
        errdefer {
            for (list.items) |s| allocator.free(s);
            list.deinit(allocator);
        }

        if (target == .clipboard and self.clipboard_source != null) {
            for (self.clipboard_entries) |e| try list.append(allocator, try allocator.dupe(u8, e.mime_type));
            return try list.toOwnedSlice(allocator);
        }
        if (target == .primary and self.primary_source != null) {
            for (self.primary_entries) |e| try list.append(allocator, try allocator.dupe(u8, e.mime_type));
            return try list.toOwnedSlice(allocator);
        }

        const mimes = if (target == .clipboard) self.clipboard_offer_mimes.items else self.primary_offer_mimes.items;
        for (mimes) |m| try list.append(allocator, try allocator.dupe(u8, m));
        return try list.toOwnedSlice(allocator);
    }

    fn onDndEnter(data: ?*anyopaque, _: *wl.DataDevice, serial: u32, surface: ?*wl.Surface, x: abi.wl_fixed_t, y: abi.wl_fixed_t, offer: ?*wl.DataOffer) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        if (self.dnd_offer) |old| old.destroy(&self.lib);
        self.dnd_offer = offer;
        self.dnd_focus_window = self.findWindowBySurface(surface);
        if (offer) |o| {
            o.accept(&self.lib, serial, if (self.dnd_has_uri_list) "text/uri-list" else null);
            o.setActions(&self.lib, wl.DataDeviceManager.DND_ACTION_COPY, wl.DataDeviceManager.DND_ACTION_COPY);
        }
        if (self.dnd_focus_window) |win| {
            self.events.push(.{ .drop_hovered = .{
                .window_id = win.window_id,
                .x = abi.fixedToDouble(x),
                .y = abi.fixedToDouble(y),
            } });
        }
    }

    fn onDndLeave(data: ?*anyopaque, _: *wl.DataDevice) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        if (self.dnd_focus_window) |win| {
            self.events.push(.{ .drop_left = win.window_id });
            self.dnd_focus_window = null;
        }
        if (self.dnd_offer) |o| {
            o.destroy(&self.lib);
            self.dnd_offer = null;
        }
        self.dnd_has_uri_list = false;
    }

    fn onDndMotion(data: ?*anyopaque, _: *wl.DataDevice, _: u32, x: abi.wl_fixed_t, y: abi.wl_fixed_t) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        if (self.dnd_focus_window) |win| {
            self.events.push(.{ .drop_hovered = .{
                .window_id = win.window_id,
                .x = abi.fixedToDouble(x),
                .y = abi.fixedToDouble(y),
            } });
        }
    }

    fn onDndDrop(data: ?*anyopaque, _: *wl.DataDevice) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        const win = self.dnd_focus_window orelse return;
        const offer = self.dnd_offer orelse return;
        defer {
            offer.finish(&self.lib);
            offer.destroy(&self.lib);
            self.dnd_offer = null;
            self.dnd_focus_window = null;
            self.dnd_has_uri_list = false;
        }
        if (!self.dnd_has_uri_list) return;

        var fds: [2]std.posix.fd_t = undefined;
        if (std.os.linux.errno(std.os.linux.pipe2(&fds, .{})) != .SUCCESS) return;
        offer.receive(&self.lib, "text/uri-list", fds[1]);
        _ = std.os.linux.close(fds[1]);
        _ = self.lib.display_flush(@ptrCast(self.display));

        var buf: [4096]u8 = undefined;
        const rc = std.os.linux.read(fds[0], &buf, buf.len);
        _ = std.os.linux.close(fds[0]);
        if (std.os.linux.errno(rc) != .SUCCESS or rc == 0) return;

        var it = std.mem.tokenizeAny(u8, buf[0..rc], "\r\n");
        while (it.next()) |line| {
            if (line.len == 0 or line[0] == '#') continue;
            const path = self.events.allocText(line);
            self.events.push(.{ .dropped_file = .{ .window_id = win.window_id, .path = path } });
        }
    }
};

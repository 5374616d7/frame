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

pub const WaylandDisplay = struct {
    allocator: std.mem.Allocator,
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
    decoration_manager: ?*zxdg.DecorationManagerV1 = null,
    relative_pointer_manager: ?*zwp.RelativePointerManagerV1 = null,
    relative_pointer: ?*zwp.RelativePointerV1 = null,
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
    last_pointer_x: f64 = 0,
    last_pointer_y: f64 = 0,
    last_serial: u32 = 0,
    closed: bool = false,

    pub const vtable = Display.VTable{
        .createWindow = vtCreateWindow,
        .nextEvent = vtNextEvent,
        .pollEvent = vtPollEvent,
        .fd = vtFd,
        .dispatch = vtDispatch,
        .flush = vtFlush,
        .deinit = vtDeinit,
    };

    pub fn asDisplay(self: *WaylandDisplay) Display {
        return .{
            .ptr = self,
            .vtable = &vtable,
        };
    }

    pub fn init(allocator: std.mem.Allocator, config: types.WaylandConfig) !*WaylandDisplay {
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

    pub fn roundtrip(self: *WaylandDisplay) void {
        _ = self.lib.display_roundtrip(@ptrCast(self.display));
    }

    pub fn removeWindow(self: *WaylandDisplay, win: *WaylandWindow) void {
        if (self.pointer_focus_window == win) self.pointer_focus_window = null;
        if (self.pointer_focus_csd == win) self.pointer_focus_csd = null;
        if (self.keyboard_focus_window == win) self.keyboard_focus_window = null;
        if (self.ime_focus_window == win) self.ime_focus_window = null;

        for (self.windows.items, 0..) |w, i| {
            if (w == win) {
                _ = self.windows.swapRemove(i);
                break;
            }
        }
    }

    fn cleanupPartial(self: *WaylandDisplay) void {
        if (self.text_input) |ti| ti.destroy(&self.lib);
        if (self.text_input_manager) |tim| tim.destroy(&self.lib);
        if (self.relative_pointer) |rp| rp.destroy(&self.lib);
        if (self.relative_pointer_manager) |rpm| rpm.destroy(&self.lib);
        if (self.decoration_manager) |dm| dm.destroy(&self.lib);
        if (self.activation) |act| act.destroy(&self.lib);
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

    fn vtNextEvent(ptr: *anyopaque) anyerror!?events.Event {
        const self: *WaylandDisplay = @ptrCast(@alignCast(ptr));
        const raw: *abi.wl_display_raw = @ptrCast(self.display);

        while (true) {
            if (self.events.pop()) |ev| return ev;
            if (self.closed) return null;

            while (self.lib.display_prepare_read(raw) != 0) {
                if (self.lib.display_dispatch_pending(raw) < 0) return error.WaylandDispatchFailed;
                if (self.events.pop()) |ev| return ev;
            }

            _ = self.lib.display_flush(raw);

            var fds = [_]std.posix.pollfd{.{
                .fd = self.lib.display_get_fd(raw),
                .events = std.posix.POLL.IN,
                .revents = 0,
            }};
            _ = std.posix.poll(&fds, -1) catch |err| {
                self.lib.display_cancel_read(raw);
                return err;
            };

            if ((fds[0].revents & std.posix.POLL.IN) != 0) {
                if (self.lib.display_read_events(raw) < 0) return error.WaylandReadFailed;
                if (self.lib.display_dispatch_pending(raw) < 0) return error.WaylandDispatchFailed;
            } else {
                self.lib.display_cancel_read(raw);
                if ((fds[0].revents & (std.posix.POLL.ERR | std.posix.POLL.HUP)) != 0) {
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
        return @intCast(dispatched);
    }

    fn vtFlush(ptr: *anyopaque) anyerror!void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(ptr));
        if (self.lib.display_flush(@ptrCast(self.display)) < 0) {
            return error.WaylandFlushFailed;
        }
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
        } else if (std.mem.eql(u8, iface, "zwp_relative_pointer_manager_v1")) {
            self.relative_pointer_manager = registry.bind(lib, name, zwp.RelativePointerManagerV1, 1);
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

    fn onSeatCapabilities(data: ?*anyopaque, seat: *wl.Seat, caps: u32) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        const lib = &self.lib;

        if ((caps & wl.Seat.CAPABILITY_POINTER) != 0 and self.pointer == null) {
            if (seat.getPointer(lib)) |p| {
                self.pointer = p;
                p.addListener(lib, &pointer_listener, self);
                if (self.relative_pointer_manager) |rpm| {
                    if (rpm.getRelativePointer(lib, p)) |rp| {
                        self.relative_pointer = rp;
                        rp.addListener(lib, &relative_pointer_listener, self);
                    }
                }
            }
        }
        if ((caps & wl.Seat.CAPABILITY_KEYBOARD) != 0 and self.keyboard == null) {
            if (seat.getKeyboard(lib)) |k| {
                self.keyboard = k;
                k.addListener(lib, &keyboard_listener, self);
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
                        win.xdg_toplevel.move(&self.lib, seat, serial);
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

    fn onKeyboardKey(
        data: ?*anyopaque,
        _: *wl.Keyboard,
        serial: u32,
        _: u32,
        key: u32,
        state: u32,
    ) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.last_serial = serial;
        const win = self.keyboard_focus_window orelse return;
        const pressed = (state == 1);
        const xkb_code = key + 8;
        const tr = self.xkb.translateKey(xkb_code, pressed);
        self.events.push(.{
            .key = .{
                .window_id = win.window_id,
                .scancode = key,
                .keysym = tr.keysym,
                .state = if (pressed) .pressed else .released,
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
    }

    fn onKeyboardRepeatInfo(_: ?*anyopaque, _: *wl.Keyboard, _: i32, _: i32) callconv(.c) void {}

    const text_input_listener = zwp.TextInputV3.Listener{
        .enter = onImeEnter,
        .leave = onImeLeave,
        .preedit_string = onImePreedit,
        .commit_string = onImeCommit,
        .delete_surrounding_text = onImeDeleteSurrounding,
        .done = onImeDone,
    };

    fn onImeEnter(data: ?*anyopaque, ti: *zwp.TextInputV3, surface: ?*wl.Surface) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        self.ime_focus_window = self.findWindowBySurface(surface);
        ti.enable(&self.lib);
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
        var ev = events.ImePreeditEvent{
            .window_id = win.window_id,
            .text_len = 0,
            .cursor_begin = cursor_begin,
            .cursor_end = cursor_end,
        };
        if (text_z) |tz| {
            ev.text_len = events.copyTextToBuf(256, &ev.text_buf, std.mem.span(tz));
        }
        self.events.push(.{ .ime_preedit = ev });
    }

    fn onImeCommit(data: ?*anyopaque, _: *zwp.TextInputV3, text_z: ?[*:0]const u8) callconv(.c) void {
        const self: *WaylandDisplay = @ptrCast(@alignCast(data));
        const win = self.ime_focus_window orelse return;
        var ev = events.ImeCommitEvent{
            .window_id = win.window_id,
            .text_len = 0,
        };
        if (text_z) |tz| {
            ev.text_len = events.copyTextToBuf(256, &ev.text_buf, std.mem.span(tz));
        }
        self.events.push(.{ .ime_commit = ev });
    }

    fn onImeDeleteSurrounding(_: ?*anyopaque, _: *zwp.TextInputV3, _: u32, _: u32) callconv(.c) void {}
    fn onImeDone(_: ?*anyopaque, _: *zwp.TextInputV3, _: u32) callconv(.c) void {}
};

const std = @import("std");
const types = @import("../../types.zig");
const events = @import("../../events.zig");
const Display = @import("../../display.zig").Display;
const Window = @import("../../window.zig").Window;
const xkb_mod = @import("../xkb.zig");

pub const xcb = @import("abi.zig");
pub const X11Window = @import("X11Window.zig").X11Window;

pub const X11Display = struct {
    allocator: std.mem.Allocator,
    lib: xcb.LibXcb,
    lib_xi: ?xcb.LibXcbXinput = null,
    lib_xkb_x11: ?xkb_mod.LibXkbX11 = null,

    // Layer 3 direct protocol handles
    connection: *xcb.connection_t,
    screen: *xcb.screen_t,
    screen_number: c_int,
    root: xcb.window_t,

    // Layer 3 raw event filter hook
    on_raw_event: ?types.X11RawEventHook = null,
    on_raw_event_ctx: ?*anyopaque = null,

    atom_wm_protocols: xcb.atom_t = 0,
    atom_wm_delete_window: xcb.atom_t = 0,
    atom_net_wm_name: xcb.atom_t = 0,
    atom_utf8_string: xcb.atom_t = 0,
    atom_motif_wm_hints: xcb.atom_t = 0,
    atom_net_active_window: xcb.atom_t = 0,
    atom_net_startup_id: xcb.atom_t = 0,

    xi_opcode: u8 = 0,
    xkb: xkb_mod.XkbContext,
    events: events.EventQueue,
    windows: std.ArrayListUnmanaged(*X11Window) = .empty,
    next_window_id: types.WindowId = 1,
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

    pub fn asDisplay(self: *X11Display) Display {
        return .{
            .ptr = self,
            .vtable = &vtable,
        };
    }

    pub fn init(allocator: std.mem.Allocator, config: types.X11Config) !*X11Display {
        var lib = try xcb.LibXcb.load();
        errdefer lib.unload();

        var screen_num: c_int = 0;
        const conn = lib.connect(null, &screen_num) orelse return error.X11ConnectFailed;
        errdefer lib.disconnect(conn);

        if (lib.connection_has_error(conn) != 0) {
            return error.X11ConnectFailed;
        }

        const setup = lib.get_setup(conn);
        var iter = lib.setup_roots_iterator(setup);
        var i: c_int = 0;
        while (i < screen_num and iter.rem > 0) : (i += 1) {
            lib.screen_next(&iter);
        }
        const screen = iter.data orelse return error.X11NoScreen;

        var eq = try events.EventQueue.init(allocator, 64);
        errdefer eq.deinit();

        const self = try allocator.create(X11Display);
        self.* = .{
            .allocator = allocator,
            .lib = lib,
            .connection = conn,
            .screen = screen,
            .screen_number = screen_num,
            .root = screen.root,
            .on_raw_event = config.on_raw_event,
            .on_raw_event_ctx = config.on_raw_event_ctx,
            .xkb = xkb_mod.XkbContext.init(),
            .events = eq,
        };

        self.atom_wm_protocols = self.internAtom("WM_PROTOCOLS");
        self.atom_wm_delete_window = self.internAtom("WM_DELETE_WINDOW");
        self.atom_net_wm_name = self.internAtom("_NET_WM_NAME");
        self.atom_utf8_string = self.internAtom("UTF8_STRING");
        self.atom_motif_wm_hints = self.internAtom("_MOTIF_WM_HINTS");
        self.atom_net_active_window = self.internAtom("_NET_ACTIVE_WINDOW");
        self.atom_net_startup_id = self.internAtom("_NET_STARTUP_ID");

        self.initXInput(screen.root);
        self.initXkbX11();

        return self;
    }

    pub fn deinit(self: *X11Display) void {
        while (self.windows.items.len > 0) {
            self.windows.items[self.windows.items.len - 1].deinit();
        }
        self.windows.deinit(self.allocator);
        self.xkb.deinit();
        if (self.lib_xkb_x11) |*xk| xk.unload();
        if (self.lib_xi) |*xi| xi.unload();
        self.lib.disconnect(self.connection);
        self.events.deinit();
        self.lib.unload();
        self.allocator.destroy(self);
    }

    pub fn setRawEventHook(
        self: *X11Display,
        ctx: ?*anyopaque,
        hook: ?types.X11RawEventHook,
    ) void {
        self.on_raw_event_ctx = ctx;
        self.on_raw_event = hook;
    }

    pub fn removeWindow(self: *X11Display, win: *X11Window) void {
        for (self.windows.items, 0..) |w, i| {
            if (w == win) {
                _ = self.windows.swapRemove(i);
                break;
            }
        }
    }

    fn internAtom(self: *X11Display, name: []const u8) xcb.atom_t {
        const cookie = self.lib.intern_atom(self.connection, 0, @intCast(name.len), name.ptr);
        const reply = self.lib.intern_atom_reply(self.connection, cookie, null) orelse return 0;
        defer self.lib.c_free(reply);
        return reply.atom;
    }

    fn initXInput(self: *X11Display, root: xcb.window_t) void {
        const ext_name = "XInputExtension";
        const cookie = self.lib.query_extension(self.connection, ext_name.len, ext_name.ptr);
        const reply = self.lib.query_extension_reply(self.connection, cookie, null) orelse return;
        defer self.lib.c_free(reply);

        if (reply.present == 0) return;
        self.xi_opcode = reply.major_opcode;

        if (xcb.LibXcbXinput.load()) |xi| {
            self.lib_xi = xi;
            const mask = xcb.xi_event_mask_t{
                .deviceid = xcb.XI_ALL_MASTER_DEVICES,
                .mask_len = 1,
                .mask = 1 << xcb.XI_RAW_MOTION,
            };
            _ = xi.xi_select_events(self.connection, root, 1, &mask);
            _ = self.lib.flush(self.connection);
        }
    }

    fn initXkbX11(self: *X11Display) void {
        const xkb_lib = &(self.xkb.lib orelse return);
        const ctx = self.xkb.ctx orelse return;
        var xkb_x11 = xkb_mod.LibXkbX11.load() catch return;
        if (xkb_x11.setup_xkb_extension(self.connection, 1, 0, 0, null, null, null, null) == 0) {
            xkb_x11.unload();
            return;
        }
        const dev_id = xkb_x11.get_core_keyboard_device_id(self.connection);
        if (dev_id >= 0) {
            if (xkb_x11.keymap_new_from_device(ctx, self.connection, dev_id, 0)) |km| {
                if (xkb_x11.state_new_from_device(km, self.connection, dev_id)) |st| {
                    self.xkb.keymap = km;
                    self.xkb.state = st;
                } else {
                    xkb_lib.keymap_unref(km);
                }
            }
        }
        self.lib_xkb_x11 = xkb_x11;
    }

    fn findWindow(self: *X11Display, win_xid: xcb.window_t) ?*X11Window {
        for (self.windows.items) |w| {
            if (w.window == win_xid) return w;
        }
        return null;
    }

    fn processXcbEvent(self: *X11Display, raw_ev: *xcb.generic_event_t) void {
        if (self.on_raw_event) |hook| {
            const hook_ctx = self.on_raw_event_ctx orelse @as(*anyopaque, @ptrCast(self));
            if (hook(hook_ctx, raw_ev)) return;
        }

        const ev_type = raw_ev.response_type & 0x7F;
        switch (ev_type) {
            xcb.KEY_PRESS, xcb.KEY_RELEASE => {
                const kev: *const xcb.key_press_event_t = @ptrCast(@alignCast(raw_ev));
                const win = self.findWindow(kev.event) orelse return;
                const pressed = (ev_type == xcb.KEY_PRESS);
                if (self.xkb.state) |st| {
                    if (self.xkb.lib) |*xlib| {
                        _ = xlib.state_update_key(st, kev.detail, if (pressed) xkb_mod.XKB_KEY_DOWN else xkb_mod.XKB_KEY_UP);
                    }
                }
                const tr = self.xkb.translateKey(kev.detail, pressed);
                self.events.push(.{
                    .key = .{
                        .window_id = win.window_id,
                        .scancode = kev.detail,
                        .keysym = tr.keysym,
                        .state = if (pressed) .pressed else .released,
                        .modifiers = self.xkb.modifiers(),
                        .utf8_len = tr.utf8_len,
                        .utf8_buf = tr.utf8_buf,
                    },
                });
            },
            xcb.BUTTON_PRESS, xcb.BUTTON_RELEASE => {
                const bev: *const xcb.button_press_event_t = @ptrCast(@alignCast(raw_ev));
                const win = self.findWindow(bev.event) orelse return;
                if (bev.detail >= 4 and bev.detail <= 7) {
                    if (ev_type == xcb.BUTTON_PRESS) {
                        var dx: f64 = 0;
                        var dy: f64 = 0;
                        switch (bev.detail) {
                            4 => dy = -15.0,
                            5 => dy = 15.0,
                            6 => dx = -15.0,
                            7 => dx = 15.0,
                            else => {},
                        }
                        self.events.push(.{
                            .pointer_scroll = .{
                                .window_id = win.window_id,
                                .dx = dx,
                                .dy = dy,
                            },
                        });
                    }
                    return;
                }
                const btn: events.MouseButton = switch (bev.detail) {
                    1 => .left,
                    2 => .middle,
                    3 => .right,
                    8 => .side,
                    9 => .extra,
                    else => @fromBackingInt(@intCast(@as(u32, bev.detail))),
                };
                self.events.push(.{
                    .pointer_button = .{
                        .window_id = win.window_id,
                        .button = btn,
                        .state = if (ev_type == xcb.BUTTON_PRESS) .pressed else .released,
                        .x = @floatFromInt(bev.event_x),
                        .y = @floatFromInt(bev.event_y),
                    },
                });
            },
            xcb.MOTION_NOTIFY => {
                const mev: *const xcb.motion_notify_event_t = @ptrCast(@alignCast(raw_ev));
                const win = self.findWindow(mev.event) orelse return;
                self.events.push(.{
                    .pointer_motion = .{
                        .window_id = win.window_id,
                        .x = @floatFromInt(mev.event_x),
                        .y = @floatFromInt(mev.event_y),
                    },
                });
            },
            xcb.ENTER_NOTIFY => {
                const eev: *const xcb.enter_notify_event_t = @ptrCast(@alignCast(raw_ev));
                const win = self.findWindow(eev.event) orelse return;
                self.events.push(.{
                    .pointer_enter = .{
                        .window_id = win.window_id,
                        .x = @floatFromInt(eev.event_x),
                        .y = @floatFromInt(eev.event_y),
                    },
                });
            },
            xcb.LEAVE_NOTIFY => {
                const lev: *const xcb.enter_notify_event_t = @ptrCast(@alignCast(raw_ev));
                const win = self.findWindow(lev.event) orelse return;
                self.events.push(.{ .pointer_leave = win.window_id });
            },
            xcb.FOCUS_IN, xcb.FOCUS_OUT => {
                const fev: *const xcb.focus_in_event_t = @ptrCast(@alignCast(raw_ev));
                const win = self.findWindow(fev.event) orelse return;
                self.events.push(.{
                    .focus_changed = .{
                        .window_id = win.window_id,
                        .focused = (ev_type == xcb.FOCUS_IN),
                    },
                });
            },
            xcb.EXPOSE => {
                const eev: *const xcb.expose_event_t = @ptrCast(@alignCast(raw_ev));
                if (eev.count == 0) {
                    if (self.findWindow(eev.window)) |win| {
                        self.events.push(.{ .redraw_requested = win.window_id });
                    }
                }
            },
            xcb.CONFIGURE_NOTIFY => {
                const cev: *const xcb.configure_notify_event_t = @ptrCast(@alignCast(raw_ev));
                const win = self.findWindow(cev.window) orelse return;
                if (cev.width != win.current_size.width or cev.height != win.current_size.height) {
                    win.current_size = .{ .width = cev.width, .height = cev.height };
                    self.events.push(.{
                        .resized = .{
                            .window_id = win.window_id,
                            .width = cev.width,
                            .height = cev.height,
                            .physical_width = cev.width,
                            .physical_height = cev.height,
                            .scale_factor = 1.0,
                        },
                    });
                }
            },
            xcb.CLIENT_MESSAGE => {
                const cme: *const xcb.client_message_event_t = @ptrCast(@alignCast(raw_ev));
                if (cme.type == self.atom_wm_protocols and cme.data.data32[0] == self.atom_wm_delete_window) {
                    if (self.findWindow(cme.window)) |win| {
                        self.events.push(.{ .close_requested = win.window_id });
                    }
                }
            },
            xcb.GE_GENERIC => {
                const ge: *const xcb.ge_generic_event_t = @ptrCast(@alignCast(raw_ev));
                if (self.xi_opcode != 0 and ge.extension == self.xi_opcode and ge.event_type == xcb.XI_RAW_MOTION) {
                    const rev: *const xcb.xi_raw_device_event_t = @ptrCast(@alignCast(raw_ev));
                    const base: [*]const u8 = @ptrCast(rev);
                    const mask_bytes: usize = @as(usize, rev.valuators_len) * 4;
                    const vals_offset = @sizeOf(xcb.xi_raw_device_event_t) + mask_bytes;
                    const mask_ptr: [*]const u32 = @ptrCast(@alignCast(base + @sizeOf(xcb.xi_raw_device_event_t)));
                    const vals_ptr: [*]const xcb.xi_fp3232_t = @ptrCast(@alignCast(base + vals_offset));
                    var dx: f64 = 0;
                    var dy: f64 = 0;
                    var val_idx: usize = 0;
                    if (rev.valuators_len > 0) {
                        if ((mask_ptr[0] & 1) != 0) {
                            dx = vals_ptr[val_idx].toDouble();
                            val_idx += 1;
                        }
                        if ((mask_ptr[0] & 2) != 0) {
                            dy = vals_ptr[val_idx].toDouble();
                        }
                    }
                    self.events.push(.{
                        .raw_pointer_delta = .{
                            .dx = dx,
                            .dy = dy,
                            .dx_unaccel = dx,
                            .dy_unaccel = dy,
                        },
                    });
                }
            },
            else => {},
        }
    }

    // VTable implementations //

    fn vtCreateWindow(ptr: *anyopaque, config: types.WindowConfig) anyerror!Window {
        const self: *X11Display = @ptrCast(@alignCast(ptr));
        const wid = self.next_window_id;
        self.next_window_id += 1;

        const win = try X11Window.init(self, wid, config);
        errdefer win.deinit();

        try self.windows.append(self.allocator, win);
        return win.asWindow();
    }

    fn vtNextEvent(ptr: *anyopaque) anyerror!?events.Event {
        const self: *X11Display = @ptrCast(@alignCast(ptr));
        while (true) {
            if (self.events.pop()) |ev| return ev;
            if (self.closed) return null;

            _ = try vtDispatch(ptr);
            if (self.events.pop()) |ev| return ev;
            if (self.lib.connection_has_error(self.connection) != 0) {
                self.closed = true;
                return null;
            }

            _ = self.lib.flush(self.connection);
            var fds = [_]std.posix.pollfd{.{
                .fd = self.lib.get_file_descriptor(self.connection),
                .events = std.posix.POLL.IN,
                .revents = 0,
            }};
            _ = try std.posix.poll(&fds, -1);
            if ((fds[0].revents & (std.posix.POLL.ERR | std.posix.POLL.HUP)) != 0) {
                self.closed = true;
                return null;
            }
        }
    }

    fn vtPollEvent(ptr: *anyopaque) ?events.Event {
        const self: *X11Display = @ptrCast(@alignCast(ptr));
        return self.events.pop();
    }

    fn vtFd(ptr: *anyopaque) std.posix.fd_t {
        const self: *X11Display = @ptrCast(@alignCast(ptr));
        return self.lib.get_file_descriptor(self.connection);
    }

    fn vtDispatch(ptr: *anyopaque) anyerror!usize {
        const self: *X11Display = @ptrCast(@alignCast(ptr));
        var count: usize = 0;
        while (self.lib.poll_for_event(self.connection)) |ev| {
            defer self.lib.c_free(ev);
            self.processXcbEvent(ev);
            count += 1;
        }
        return count;
    }

    fn vtFlush(ptr: *anyopaque) anyerror!void {
        const self: *X11Display = @ptrCast(@alignCast(ptr));
        if (self.lib.flush(self.connection) <= 0 and self.lib.connection_has_error(self.connection) != 0) {
            return error.X11FlushFailed;
        }
    }

    fn vtDeinit(ptr: *anyopaque) void {
        const self: *X11Display = @ptrCast(@alignCast(ptr));
        self.deinit();
    }
};

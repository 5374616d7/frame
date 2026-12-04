const std = @import("std");
const types = @import("../../types.zig");
const events = @import("../../events.zig");
const Display = @import("../../display.zig").Display;
const Window = @import("../../window.zig").Window;
const xkb_mod = @import("../xkb.zig");
const imdkit = @import("imdkit.zig");

pub const xcb = @import("abi.zig");
pub const X11Window = @import("X11Window.zig").X11Window;

const OwnedX11Entry = struct {
    atom: xcb.atom_t,
    mime_type: []u8,
    data: []u8,
};

pub const X11Display = struct {
    allocator: std.mem.Allocator,
    lib: xcb.LibXcb,
    lib_xi: ?xcb.LibXcbXinput = null,
    lib_xkb_x11: ?xkb_mod.LibXkbX11 = null,
    lib_imdkit: ?imdkit.LibImdkit = null,
    xim: ?*imdkit.xcb_xim_t = null,
    xim_open: bool = false,
    ime_focus_window: ?*X11Window = null,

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
    atom_net_wm_state: xcb.atom_t = 0,
    atom_net_wm_state_max_vert: xcb.atom_t = 0,
    atom_net_wm_state_max_horz: xcb.atom_t = 0,
    atom_net_wm_state_fullscreen: xcb.atom_t = 0,
    atom_net_wm_state_hidden: xcb.atom_t = 0,
    atom_net_wm_state_focused: xcb.atom_t = 0,
    atom_net_wm_state_modal: xcb.atom_t = 0,
    atom_net_wm_window_type: xcb.atom_t = 0,
    atom_net_wm_window_type_popup: xcb.atom_t = 0,
    atom_clipboard: xcb.atom_t = 0,
    atom_targets: xcb.atom_t = 0,
    atom_incr: xcb.atom_t = 0,
    atom_frame_clip: xcb.atom_t = 0,
    atom_xdnd_aware: xcb.atom_t = 0,
    atom_xdnd_enter: xcb.atom_t = 0,
    atom_xdnd_position: xcb.atom_t = 0,
    atom_xdnd_status: xcb.atom_t = 0,
    atom_xdnd_leave: xcb.atom_t = 0,
    atom_xdnd_drop: xcb.atom_t = 0,
    atom_xdnd_finished: xcb.atom_t = 0,
    atom_xdnd_selection: xcb.atom_t = 0,
    atom_uri_list: xcb.atom_t = 0,

    selection_window: xcb.window_t = 0,
    clipboard_entries: []OwnedX11Entry = &.{},
    primary_entries: []OwnedX11Entry = &.{},
    pending_selection_notify: ?xcb.selection_notify_event_t = null,
    pending_incr_notify: bool = false,
    xdnd_source: xcb.window_t = 0,
    xdnd_target_win: ?*X11Window = null,
    pending_release: ?xcb.key_press_event_t = null,
    scale_factor: f32 = 1.0,

    last_modifiers: events.Modifiers = .{},

    xi_opcode: u8 = 0,
    xkb: xkb_mod.XkbContext,
    events: events.EventQueue,
    windows: std.ArrayListUnmanaged(*X11Window) = .empty,
    next_window_id: types.WindowId = 1,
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
        self.atom_net_wm_state = self.internAtom("_NET_WM_STATE");
        self.atom_net_wm_state_max_vert = self.internAtom("_NET_WM_STATE_MAXIMIZED_VERT");
        self.atom_net_wm_state_max_horz = self.internAtom("_NET_WM_STATE_MAXIMIZED_HORZ");
        self.atom_net_wm_state_fullscreen = self.internAtom("_NET_WM_STATE_FULLSCREEN");
        self.atom_net_wm_state_hidden = self.internAtom("_NET_WM_STATE_HIDDEN");
        self.atom_net_wm_state_focused = self.internAtom("_NET_WM_STATE_FOCUSED");
        self.atom_net_wm_state_modal = self.internAtom("_NET_WM_STATE_MODAL");
        self.atom_net_wm_window_type = self.internAtom("_NET_WM_WINDOW_TYPE");
        self.atom_net_wm_window_type_popup = self.internAtom("_NET_WM_WINDOW_TYPE_POPUP_MENU");
        self.atom_clipboard = self.internAtom("CLIPBOARD");
        self.atom_targets = self.internAtom("TARGETS");
        self.atom_incr = self.internAtom("INCR");
        self.atom_frame_clip = self.internAtom("FRAME_CLIP");
        self.atom_xdnd_aware = self.internAtom("XdndAware");
        self.atom_xdnd_enter = self.internAtom("XdndEnter");
        self.atom_xdnd_position = self.internAtom("XdndPosition");
        self.atom_xdnd_status = self.internAtom("XdndStatus");
        self.atom_xdnd_leave = self.internAtom("XdndLeave");
        self.atom_xdnd_drop = self.internAtom("XdndDrop");
        self.atom_xdnd_finished = self.internAtom("XdndFinished");
        self.atom_xdnd_selection = self.internAtom("XdndSelection");
        self.atom_uri_list = self.internAtom("text/uri-list");

        self.selection_window = lib.generate_id(conn);
        const event_mask: u32 = xcb.EVENT_MASK_PROPERTY_CHANGE;
        _ = lib.create_window(
            conn,
            screen.root_depth,
            self.selection_window,
            screen.root,
            0,
            0,
            1,
            1,
            0,
            xcb.WINDOW_CLASS_INPUT_OUTPUT,
            screen.root_visual,
            xcb.CW_EVENT_MASK,
            &event_mask,
        );

        self.detectDpi();
        self.initXInput(screen.root);
        self.initXkbX11();
        self.initImdkit();

        return self;
    }

    pub fn deinit(self: *X11Display) void {
        while (self.windows.items.len > 0) {
            self.windows.items[self.windows.items.len - 1].deinit();
        }
        self.windows.deinit(self.allocator);
        self.freeOwnedEntries(&self.clipboard_entries);
        self.freeOwnedEntries(&self.primary_entries);
        if (self.xim) |im| {
            if (self.lib_imdkit) |*ik| {
                if (self.xim_open) ik.close(im);
                ik.destroy(im);
            }
        }
        if (self.lib_imdkit) |*ik| ik.unload();
        if (self.selection_window != 0) _ = self.lib.destroy_window(self.connection, self.selection_window);
        self.xkb.deinit();
        if (self.lib_xkb_x11) |*xk| xk.unload();
        if (self.lib_xi) |*xi| xi.unload();
        self.lib.disconnect(self.connection);
        self.events.deinit();
        self.lib.unload();
        self.allocator.destroy(self);
    }

    /// Installs or replaces the raw XCB event filter hook at runtime.
    pub fn setRawEventHook(
        self: *X11Display,
        ctx: ?*anyopaque,
        hook: ?types.X11RawEventHook,
    ) void {
        self.on_raw_event_ctx = ctx;
        self.on_raw_event = hook;
    }

    pub fn removeWindow(self: *X11Display, win: *X11Window) void {
        if (self.ime_focus_window == win) self.ime_focus_window = null;
        for (self.windows.items, 0..) |w, i| {
            if (w == win) {
                _ = self.windows.swapRemove(i);
                break;
            }
        }
    }

    pub fn createIcForWindow(self: *X11Display, win: *X11Window) void {
        const ik = &(self.lib_imdkit orelse return);
        const im = self.xim orelse return;
        if (!self.xim_open or win.xic != 0) return;
        const style: u32 = imdkit.XIM_PREEDIT_CALLBACKS | imdkit.XIM_STATUS_NOTHING;
        _ = ik.create_ic(
            im,
            onXimCreateIc,
            win,
            "inputStyle\x00".ptr,
            &style,
            "clientWindow\x00".ptr,
            &win.window,
            "focusWindow\x00".ptr,
            &win.window,
            @as(?*anyopaque, null),
        );
    }

    pub fn destroyIcForWindow(self: *X11Display, win: *X11Window) void {
        if (win.xic == 0) return;
        const ik = &(self.lib_imdkit orelse return);
        const im = self.xim orelse return;
        if (self.xim_open) _ = ik.destroy_ic(im, win.xic, null, null);
        win.xic = 0;
    }

    fn initImdkit(self: *X11Display) void {
        var ik = imdkit.LibImdkit.load() orelse return;
        const im = ik.create(self.connection, self.screen_number, null) orelse {
            ik.unload();
            return;
        };
        ik.set_use_utf8_string(im, true);
        ik.set_im_callback(im, &xim_callbacks, self);
        self.lib_imdkit = ik;
        self.xim = im;
        _ = ik.open(im, onXimOpen, true, self);
    }

    const xim_callbacks = imdkit.xcb_xim_im_callback{
        .forward_event = onXimForwardEvent,
        .commit_string = onXimCommitString,
        .preedit_draw = onXimPreeditDraw,
        .preedit_done = onXimPreeditDone,
        .disconnected = onXimDisconnected,
    };

    fn onXimOpen(im: ?*imdkit.xcb_xim_t, user_data: ?*anyopaque) callconv(.c) void {
        const self: *X11Display = @ptrCast(@alignCast(user_data));
        _ = im;
        self.xim_open = true;
        for (self.windows.items) |w| {
            self.createIcForWindow(w);
        }
    }

    fn onXimCreateIc(_: ?*imdkit.xcb_xim_t, ic: imdkit.xcb_xic_t, user_data: ?*anyopaque) callconv(.c) void {
        const win: *X11Window = @ptrCast(@alignCast(user_data));
        win.xic = ic;
    }

    fn onXimDisconnected(_: ?*imdkit.xcb_xim_t, user_data: ?*anyopaque) callconv(.c) void {
        const self: *X11Display = @ptrCast(@alignCast(user_data));
        self.xim_open = false;
    }

    fn onXimForwardEvent(_: ?*imdkit.xcb_xim_t, _: imdkit.xcb_xic_t, kev: *xcb.key_press_event_t, user_data: ?*anyopaque) callconv(.c) void {
        const self: *X11Display = @ptrCast(@alignCast(user_data));
        self.handleKeyEvent(kev, false);
    }

    fn onXimCommitString(
        _: ?*imdkit.xcb_xim_t,
        _: imdkit.xcb_xic_t,
        _: u32,
        str_opt: ?[*]const u8,
        length: u32,
        _: ?*u32,
        _: usize,
        user_data: ?*anyopaque,
    ) callconv(.c) void {
        const self: *X11Display = @ptrCast(@alignCast(user_data));
        const win = self.ime_focus_window orelse return;
        const raw = if (str_opt) |s| s[0..length] else "";
        const text = self.events.allocText(raw);
        self.events.push(.{ .ime_commit = .{ .window_id = win.window_id, .text = text } });
    }

    fn onXimPreeditDraw(
        _: ?*imdkit.xcb_xim_t,
        _: imdkit.xcb_xic_t,
        frame: *imdkit.xcb_im_preedit_draw_fr_t,
        user_data: ?*anyopaque,
    ) callconv(.c) void {
        const self: *X11Display = @ptrCast(@alignCast(user_data));
        const win = self.ime_focus_window orelse return;
        const raw = if (frame.preedit_string) |s| s[0..frame.length_of_preedit_string] else "";
        const text = self.events.allocText(raw);
        self.events.push(.{ .ime_preedit = .{
            .window_id = win.window_id,
            .text = text,
            .cursor_begin = @intCast(frame.caret),
            .cursor_end = @intCast(frame.caret),
        } });
    }

    fn onXimPreeditDone(_: ?*imdkit.xcb_xim_t, _: imdkit.xcb_xic_t, user_data: ?*anyopaque) callconv(.c) void {
        const self: *X11Display = @ptrCast(@alignCast(user_data));
        const win = self.ime_focus_window orelse return;
        self.events.push(.{ .ime_preedit = .{
            .window_id = win.window_id,
            .text = "",
            .cursor_begin = 0,
            .cursor_end = 0,
        } });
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
                .mask = (1 << xcb.XI_RAW_MOTION) |
                    (1 << xcb.XI_TOUCH_BEGIN) |
                    (1 << xcb.XI_TOUCH_UPDATE) |
                    (1 << xcb.XI_TOUCH_END),
            };
            _ = xi.xi_select_events(self.connection, root, 1, &mask);
            _ = self.lib.flush(self.connection);
        }
    }

    fn detectDpi(self: *X11Display) void {
        const cookie = self.lib.get_property(self.connection, 0, self.root, xcb.ATOM_RESOURCE_MANAGER, xcb.ATOM_STRING, 0, 16384);
        const reply = self.lib.get_property_reply(self.connection, cookie, null) orelse return;
        defer self.lib.c_free(reply);

        const len_bytes: usize = @intCast(@max(self.lib.get_property_value_length(reply), 0));
        const val_ptr = self.lib.get_property_value(reply) orelse return;
        const text: []const u8 = @as([*]const u8, @ptrCast(val_ptr))[0..len_bytes];

        var lines = std.mem.tokenizeAny(u8, text, "\n\r");
        while (lines.next()) |line| {
            if (std.mem.startsWith(u8, line, "Xft.dpi:")) {
                const rest = std.mem.trim(u8, line["Xft.dpi:".len..], " \t");
                if (std.fmt.parseFloat(f32, rest)) |dpi| {
                    if (dpi > 0) self.scale_factor = dpi / 96.0;
                } else |_| {}
                break;
            }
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

    fn updateWindowState(self: *X11Display, win: *X11Window) void {
        const cookie = self.lib.get_property(self.connection, 0, win.window, self.atom_net_wm_state, xcb.ATOM_ATOM, 0, 32);
        const reply = self.lib.get_property_reply(self.connection, cookie, null) orelse return;
        defer self.lib.c_free(reply);

        const len_bytes: usize = @intCast(@max(self.lib.get_property_value_length(reply), 0));
        const val_ptr = self.lib.get_property_value(reply) orelse return;
        const atoms: [*]const xcb.atom_t = @ptrCast(@alignCast(val_ptr));
        const count = len_bytes / @sizeOf(xcb.atom_t);

        var max_v = false;
        var max_h = false;
        var next_state = events.WindowStateChangedEvent{ .window_id = win.window_id };
        for (atoms[0..count]) |a| {
            if (a == self.atom_net_wm_state_max_vert) max_v = true;
            if (a == self.atom_net_wm_state_max_horz) max_h = true;
            if (a == self.atom_net_wm_state_fullscreen) next_state.fullscreen = true;
            if (a == self.atom_net_wm_state_hidden) next_state.minimized = true;
            if (a == self.atom_net_wm_state_focused) next_state.activated = true;
        }
        next_state.maximized = max_v and max_h;

        if (next_state.maximized != win.window_state.maximized or
            next_state.fullscreen != win.window_state.fullscreen or
            next_state.minimized != win.window_state.minimized or
            next_state.activated != win.window_state.activated)
        {
            win.window_state = next_state;
            self.events.push(.{ .window_state_changed = next_state });
        }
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
        if (self.xim_open) {
            if (self.xim) |im| {
                if (self.lib_imdkit) |*ik| {
                    if (ik.filter_event(im, raw_ev)) return;
                }
            }
        }

        const ev_type = raw_ev.response_type & 0x7F;
        switch (ev_type) {
            xcb.KEY_PRESS => {
                const kev: *const xcb.key_press_event_t = @ptrCast(@alignCast(raw_ev));
                var is_repeat = false;
                if (self.pending_release) |pr| {
                    if (pr.detail == kev.detail and pr.time == kev.time and pr.event == kev.event) {
                        is_repeat = true;
                        self.pending_release = null;
                    } else {
                        self.flushPendingRelease();
                    }
                }
                self.handleKeyEvent(kev, is_repeat);
            },
            xcb.KEY_RELEASE => {
                self.flushPendingRelease();
                const kev: *const xcb.key_press_event_t = @ptrCast(@alignCast(raw_ev));
                self.pending_release = kev.*;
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
                const focused = (ev_type == xcb.FOCUS_IN);
                if (self.xim_open and win.xic != 0) {
                    if (self.xim) |im| {
                        if (self.lib_imdkit) |*ik| {
                            if (focused) {
                                self.ime_focus_window = win;
                                _ = ik.set_ic_focus(im, win.xic);
                            } else {
                                if (self.ime_focus_window == win) self.ime_focus_window = null;
                                _ = ik.unset_ic_focus(im, win.xic);
                            }
                        }
                    }
                }
                self.events.push(.{
                    .focus_changed = .{
                        .window_id = win.window_id,
                        .focused = focused,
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
                if (cev.x != win.pos_x or cev.y != win.pos_y) {
                    win.pos_x = cev.x;
                    win.pos_y = cev.y;
                    self.events.push(.{ .window_moved = .{
                        .window_id = win.window_id,
                        .x = cev.x,
                        .y = cev.y,
                    } });
                }
                if (cev.width != win.current_size.width or cev.height != win.current_size.height) {
                    win.current_size = .{ .width = cev.width, .height = cev.height };
                    const phys_w: u32 = @max(1, @as(u32, @intFromFloat(@round(@as(f32, @floatFromInt(cev.width)) * self.scale_factor))));
                    const phys_h: u32 = @max(1, @as(u32, @intFromFloat(@round(@as(f32, @floatFromInt(cev.height)) * self.scale_factor))));
                    self.events.push(.{
                        .resized = .{
                            .window_id = win.window_id,
                            .width = cev.width,
                            .height = cev.height,
                            .physical_width = phys_w,
                            .physical_height = phys_h,
                            .scale_factor = self.scale_factor,
                        },
                    });
                }
            },
            xcb.PROPERTY_NOTIFY => {
                const pev: *const xcb.property_notify_event_t = @ptrCast(@alignCast(raw_ev));
                if (pev.window == self.selection_window and pev.atom == self.atom_frame_clip and pev.state == xcb.PROPERTY_NEW_VALUE) {
                    self.pending_incr_notify = true;
                } else if (pev.atom == self.atom_net_wm_state) {
                    if (self.findWindow(pev.window)) |win| {
                        self.updateWindowState(win);
                    }
                }
            },
            xcb.SELECTION_REQUEST => {
                const sreq: *const xcb.selection_request_event_t = @ptrCast(@alignCast(raw_ev));
                self.handleSelectionRequest(sreq);
            },
            xcb.SELECTION_NOTIFY => {
                const snot: *const xcb.selection_notify_event_t = @ptrCast(@alignCast(raw_ev));
                if (snot.selection == self.atom_xdnd_selection) {
                    self.handleXdndSelectionNotify(snot);
                } else {
                    self.pending_selection_notify = snot.*;
                }
            },
            xcb.CLIENT_MESSAGE => {
                const cme: *const xcb.client_message_event_t = @ptrCast(@alignCast(raw_ev));
                if (cme.type == self.atom_wm_protocols and cme.data.data32[0] == self.atom_wm_delete_window) {
                    if (self.findWindow(cme.window)) |win| {
                        self.events.push(.{ .close_requested = win.window_id });
                    }
                } else if (cme.type == self.atom_xdnd_enter) {
                    self.xdnd_source = cme.data.data32[0];
                    self.xdnd_target_win = self.findWindow(cme.window);
                } else if (cme.type == self.atom_xdnd_position) {
                    if (self.findWindow(cme.window)) |win| {
                        self.xdnd_target_win = win;
                        const coords = cme.data.data32[2];
                        const rx: i32 = @as(i16, @truncate(@as(i32, @bitCast(coords >> 16))));
                        const ry: i32 = @as(i16, @truncate(@as(i32, @bitCast(coords & 0xFFFF))));
                        self.events.push(.{ .drop_hovered = .{
                            .window_id = win.window_id,
                            .x = @floatFromInt(rx - win.pos_x),
                            .y = @floatFromInt(ry - win.pos_y),
                        } });
                        var status = xcb.client_message_event_t{
                            .response_type = xcb.CLIENT_MESSAGE,
                            .format = 32,
                            .sequence = 0,
                            .window = self.xdnd_source,
                            .type = self.atom_xdnd_status,
                            .data = .{ .data32 = .{ win.window, 1, 0, 0, cme.data.data32[4] } },
                        };
                        _ = self.lib.send_event(self.connection, 0, self.xdnd_source, 0, &status);
                        _ = self.lib.flush(self.connection);
                    }
                } else if (cme.type == self.atom_xdnd_leave) {
                    if (self.xdnd_target_win) |win| {
                        self.events.push(.{ .drop_left = win.window_id });
                    }
                    self.xdnd_target_win = null;
                    self.xdnd_source = 0;
                } else if (cme.type == self.atom_xdnd_drop) {
                    if (self.xdnd_target_win) |win| {
                        _ = self.lib.convert_selection(
                            self.connection,
                            win.window,
                            self.atom_xdnd_selection,
                            self.atom_uri_list,
                            self.atom_xdnd_selection,
                            cme.data.data32[2],
                        );
                        _ = self.lib.flush(self.connection);
                    }
                }
            },
            xcb.GE_GENERIC => {
                const ge: *const xcb.ge_generic_event_t = @ptrCast(@alignCast(raw_ev));
                if (self.xi_opcode != 0 and ge.extension == self.xi_opcode) {
                    if (ge.event_type == xcb.XI_RAW_MOTION) {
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
                    } else if (ge.event_type == xcb.XI_TOUCH_BEGIN or
                        ge.event_type == xcb.XI_TOUCH_UPDATE or
                        ge.event_type == xcb.XI_TOUCH_END)
                    {
                        const tev: *const xcb.xi_device_event_t = @ptrCast(@alignCast(raw_ev));
                        if (self.findWindow(tev.event)) |win| {
                            const x = @as(f64, @floatFromInt(tev.event_x)) / 65536.0;
                            const y = @as(f64, @floatFromInt(tev.event_y)) / 65536.0;
                            const payload = events.TouchEvent{
                                .window_id = win.window_id,
                                .id = @intCast(tev.detail),
                                .x = x,
                                .y = y,
                            };
                            switch (ge.event_type) {
                                xcb.XI_TOUCH_BEGIN => self.events.push(.{ .touch_down = payload }),
                                xcb.XI_TOUCH_UPDATE => self.events.push(.{ .touch_motion = payload }),
                                xcb.XI_TOUCH_END => self.events.push(.{ .touch_up = payload }),
                                else => {},
                            }
                        }
                    }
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

    fn vtCreatePopup(ptr: *anyopaque, config: types.PopupConfig) anyerror!Window {
        const self: *X11Display = @ptrCast(@alignCast(ptr));
        const wid = self.next_window_id;
        self.next_window_id += 1;

        const win = try X11Window.initPopup(self, wid, config);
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
        self.flushPendingRelease();
        return count;
    }

    fn vtFlush(ptr: *anyopaque) anyerror!void {
        const self: *X11Display = @ptrCast(@alignCast(ptr));
        if (self.lib.flush(self.connection) <= 0 and self.lib.connection_has_error(self.connection) != 0) {
            return error.X11FlushFailed;
        }
    }

    fn vtPreparePoll(ptr: *anyopaque) anyerror!bool {
        const self: *X11Display = @ptrCast(@alignCast(ptr));
        if (!self.events.isEmpty()) return false;
        if (try vtDispatch(ptr) > 0 and !self.events.isEmpty()) return false;
        _ = self.lib.flush(self.connection);
        return true;
    }

    fn vtFinishPoll(ptr: *anyopaque, readable: bool) anyerror!usize {
        if (!readable) return 0;
        return vtDispatch(ptr);
    }

    fn flushPendingRelease(self: *X11Display) void {
        if (self.pending_release) |pr| {
            self.pending_release = null;
            self.handleKeyEvent(&pr, false);
        }
    }

    fn handleKeyEvent(self: *X11Display, kev: *const xcb.key_press_event_t, is_repeat: bool) void {
        const win = self.findWindow(kev.event) orelse return;
        const pressed = ((kev.response_type & 0x7F) == xcb.KEY_PRESS);
        if (self.xkb.state) |st| {
            if (self.xkb.lib) |*xlib| {
                _ = xlib.state_update_key(st, kev.detail, if (pressed) xkb_mod.XKB_KEY_DOWN else xkb_mod.XKB_KEY_UP);
            }
        }
        const tr = self.xkb.translateKey(kev.detail, pressed);
        const mods = self.xkb.modifiers();
        if (@as(u8, @bitCast(mods)) != @as(u8, @bitCast(self.last_modifiers))) {
            self.last_modifiers = mods;
            self.events.push(.{ .modifiers_changed = .{
                .window_id = win.window_id,
                .modifiers = mods,
            } });
        }
        self.events.push(.{
            .key = .{
                .window_id = win.window_id,
                .scancode = kev.detail,
                .keysym = tr.keysym,
                .key = events.Key.fromKeysym(tr.keysym),
                .state = if (is_repeat) .repeat else if (pressed) .pressed else .released,
                .modifiers = mods,
                .utf8_len = tr.utf8_len,
                .utf8_buf = tr.utf8_buf,
            },
        });
    }

    fn freeOwnedEntries(self: *X11Display, entries: *[]OwnedX11Entry) void {
        for (entries.*) |e| {
            self.allocator.free(e.mime_type);
            self.allocator.free(e.data);
        }
        if (entries.len > 0) self.allocator.free(entries.*);
        entries.* = &.{};
    }

    fn cloneEntries(self: *X11Display, entries: []const types.ClipboardEntry) ![]OwnedX11Entry {
        const out = try self.allocator.alloc(OwnedX11Entry, entries.len);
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
            out[i] = .{
                .atom = self.internAtom(e.mime_type),
                .mime_type = m,
                .data = d,
            };
            built += 1;
        }
        return out;
    }

    fn handleSelectionRequest(self: *X11Display, req: *const xcb.selection_request_event_t) void {
        const prop = if (req.property != 0) req.property else req.target;
        var out_prop: xcb.atom_t = 0;

        const is_primary = (req.selection == xcb.ATOM_PRIMARY);
        const entries = if (is_primary) self.primary_entries else self.clipboard_entries;

        if (entries.len > 0) {
            if (req.target == self.atom_targets) {
                var target_atoms = self.allocator.alloc(xcb.atom_t, entries.len + 1) catch return;
                defer self.allocator.free(target_atoms);
                target_atoms[0] = self.atom_targets;
                for (entries, 0..) |e, i| target_atoms[i + 1] = e.atom;
                _ = self.lib.change_property(self.connection, xcb.PROP_MODE_REPLACE, req.requestor, prop, xcb.ATOM_ATOM, 32, @intCast(target_atoms.len), target_atoms.ptr);
                out_prop = prop;
            } else {
                for (entries) |e| {
                    if (req.target == e.atom) {
                        _ = self.lib.change_property(self.connection, xcb.PROP_MODE_REPLACE, req.requestor, prop, e.atom, 8, @intCast(e.data.len), e.data.ptr);
                        out_prop = prop;
                        break;
                    }
                }
            }
        }

        var notify = xcb.selection_notify_event_t{
            .response_type = xcb.SELECTION_NOTIFY,
            .pad0 = 0,
            .sequence = 0,
            .time = req.time,
            .requestor = req.requestor,
            .selection = req.selection,
            .target = req.target,
            .property = out_prop,
        };
        _ = self.lib.send_event(self.connection, 0, req.requestor, 0, &notify);
        _ = self.lib.flush(self.connection);
    }

    fn handleXdndSelectionNotify(self: *X11Display, snot: *const xcb.selection_notify_event_t) void {
        const win = self.xdnd_target_win orelse return;
        defer {
            if (self.xdnd_source != 0) {
                var fin = xcb.client_message_event_t{
                    .response_type = xcb.CLIENT_MESSAGE,
                    .format = 32,
                    .sequence = 0,
                    .window = self.xdnd_source,
                    .type = self.atom_xdnd_finished,
                    .data = .{ .data32 = .{ win.window, 1, 0, 0, 0 } },
                };
                _ = self.lib.send_event(self.connection, 0, self.xdnd_source, 0, &fin);
                _ = self.lib.flush(self.connection);
            }
            self.xdnd_source = 0;
            self.xdnd_target_win = null;
        }
        if (snot.property == 0) return;

        const cookie = self.lib.get_property(self.connection, 1, win.window, snot.property, xcb.ATOM_STRING, 0, 16384);
        const reply = self.lib.get_property_reply(self.connection, cookie, null) orelse return;
        defer self.lib.c_free(reply);

        const len_bytes: usize = @intCast(@max(self.lib.get_property_value_length(reply), 0));
        const val_ptr = self.lib.get_property_value(reply) orelse return;
        const raw: []const u8 = @as([*]const u8, @ptrCast(val_ptr))[0..len_bytes];

        var it = std.mem.tokenizeAny(u8, raw, "\r\n");
        while (it.next()) |line| {
            if (line.len == 0 or line[0] == '#') continue;
            const path = self.events.allocText(line);
            self.events.push(.{ .dropped_file = .{ .window_id = win.window_id, .path = path } });
        }
    }

    fn vtSetClipboardEntries(ptr: *anyopaque, target: types.ClipboardTarget, entries: []const types.ClipboardEntry) anyerror!void {
        const self: *X11Display = @ptrCast(@alignCast(ptr));
        const cloned = try self.cloneEntries(entries);
        const sel_atom: xcb.atom_t = switch (target) {
            .clipboard => self.atom_clipboard,
            .primary => xcb.ATOM_PRIMARY,
        };

        switch (target) {
            .clipboard => {
                self.freeOwnedEntries(&self.clipboard_entries);
                self.clipboard_entries = cloned;
            },
            .primary => {
                self.freeOwnedEntries(&self.primary_entries);
                self.primary_entries = cloned;
            },
        }
        _ = self.lib.set_selection_owner(self.connection, self.selection_window, sel_atom, 0);
        _ = self.lib.flush(self.connection);
    }

    fn waitSelectionNotify(self: *X11Display, ptr: *anyopaque, sel_atom: xcb.atom_t, target_atom: xcb.atom_t) ?xcb.selection_notify_event_t {
        self.pending_selection_notify = null;
        _ = self.lib.convert_selection(self.connection, self.selection_window, sel_atom, target_atom, self.atom_frame_clip, 0);
        _ = self.lib.flush(self.connection);

        var attempts: usize = 0;
        while (attempts < 25 and self.pending_selection_notify == null) : (attempts += 1) {
            _ = vtDispatch(ptr) catch break;
            if (self.pending_selection_notify != null) break;
            var fds = [_]std.posix.pollfd{.{
                .fd = self.lib.get_file_descriptor(self.connection),
                .events = std.posix.POLL.IN,
                .revents = 0,
            }};
            _ = std.posix.poll(&fds, 10) catch break;
        }
        return self.pending_selection_notify;
    }

    fn vtGetClipboardData(ptr: *anyopaque, target: types.ClipboardTarget, mime_type: [:0]const u8, allocator: std.mem.Allocator) anyerror!?[]u8 {
        const self: *X11Display = @ptrCast(@alignCast(ptr));
        const mime_atom = self.internAtom(mime_type);
        const sel_atom: xcb.atom_t = switch (target) {
            .clipboard => self.atom_clipboard,
            .primary => xcb.ATOM_PRIMARY,
        };

        // Fast-path if we are currently the owner
        const owned = if (target == .clipboard) self.clipboard_entries else self.primary_entries;
        for (owned) |e| {
            if (e.atom == mime_atom) return try allocator.dupe(u8, e.data);
        }

        const snot = self.waitSelectionNotify(ptr, sel_atom, mime_atom) orelse return null;
        if (snot.property == 0) return null;

        const cookie = self.lib.get_property(self.connection, 1, self.selection_window, snot.property, 0, 0, 1024 * 1024);
        const reply = self.lib.get_property_reply(self.connection, cookie, null) orelse return null;
        defer self.lib.c_free(reply);

        if (reply.type_ == self.atom_incr) {
            var out = std.ArrayListUnmanaged(u8).empty;
            errdefer out.deinit(allocator);
            while (true) {
                self.pending_incr_notify = false;
                var attempts: usize = 0;
                while (attempts < 50 and !self.pending_incr_notify) : (attempts += 1) {
                    _ = vtDispatch(ptr) catch break;
                    if (self.pending_incr_notify) break;
                    var fds = [_]std.posix.pollfd{.{
                        .fd = self.lib.get_file_descriptor(self.connection),
                        .events = std.posix.POLL.IN,
                        .revents = 0,
                    }};
                    _ = std.posix.poll(&fds, 10) catch break;
                }
                if (!self.pending_incr_notify) break;

                const c2 = self.lib.get_property(self.connection, 1, self.selection_window, self.atom_frame_clip, 0, 0, 1024 * 1024);
                const r2 = self.lib.get_property_reply(self.connection, c2, null) orelse break;
                defer self.lib.c_free(r2);

                const chunk_len: usize = @intCast(@max(self.lib.get_property_value_length(r2), 0));
                if (chunk_len == 0) break;
                const vp = self.lib.get_property_value(r2) orelse break;
                try out.appendSlice(allocator, @as([*]const u8, @ptrCast(vp))[0..chunk_len]);
            }
            if (out.items.len == 0) {
                out.deinit(allocator);
                return null;
            }
            return try out.toOwnedSlice(allocator);
        }

        const len_bytes: usize = @intCast(@max(self.lib.get_property_value_length(reply), 0));
        if (len_bytes == 0) return null;
        const val_ptr = self.lib.get_property_value(reply) orelse return null;
        const bytes: []const u8 = @as([*]const u8, @ptrCast(val_ptr))[0..len_bytes];
        return try allocator.dupe(u8, bytes);
    }

    fn vtGetClipboardMimeTypes(ptr: *anyopaque, target: types.ClipboardTarget, allocator: std.mem.Allocator) anyerror![][]u8 {
        const self: *X11Display = @ptrCast(@alignCast(ptr));
        var list = std.ArrayListUnmanaged([]u8).empty;
        errdefer {
            for (list.items) |s| allocator.free(s);
            list.deinit(allocator);
        }

        const owned = if (target == .clipboard) self.clipboard_entries else self.primary_entries;
        if (owned.len > 0) {
            for (owned) |e| try list.append(allocator, try allocator.dupe(u8, e.mime_type));
            return try list.toOwnedSlice(allocator);
        }

        const sel_atom: xcb.atom_t = switch (target) {
            .clipboard => self.atom_clipboard,
            .primary => xcb.ATOM_PRIMARY,
        };
        const snot = self.waitSelectionNotify(ptr, sel_atom, self.atom_targets) orelse return try list.toOwnedSlice(allocator);
        if (snot.property == 0) return try list.toOwnedSlice(allocator);

        const cookie = self.lib.get_property(self.connection, 1, self.selection_window, snot.property, xcb.ATOM_ATOM, 0, 1024);
        const reply = self.lib.get_property_reply(self.connection, cookie, null) orelse return try list.toOwnedSlice(allocator);
        defer self.lib.c_free(reply);

        const len_bytes: usize = @intCast(@max(self.lib.get_property_value_length(reply), 0));
        const val_ptr = self.lib.get_property_value(reply) orelse return try list.toOwnedSlice(allocator);
        const atoms: [*]const xcb.atom_t = @ptrCast(@alignCast(val_ptr));
        const count = len_bytes / @sizeOf(xcb.atom_t);

        for (atoms[0..count]) |atom| {
            if (atom == self.atom_targets) continue;
            const nc = self.lib.get_atom_name(self.connection, atom);
            const nr = self.lib.get_atom_name_reply(self.connection, nc, null) orelse continue;
            defer self.lib.c_free(nr);
            const nlen: usize = @intCast(@max(self.lib.get_atom_name_name_length(nr), 0));
            const nptr = self.lib.get_atom_name_name(nr);
            try list.append(allocator, try allocator.dupe(u8, nptr[0..nlen]));
        }
        return try list.toOwnedSlice(allocator);
    }

    fn vtDeinit(ptr: *anyopaque) void {
        const self: *X11Display = @ptrCast(@alignCast(ptr));
        self.deinit();
    }
};

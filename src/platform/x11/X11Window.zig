const std = @import("std");
const types = @import("../../types.zig");
const Window = @import("../../window.zig").Window;
const xcb = @import("abi.zig");

const X11Display = @import("X11Display.zig").X11Display;

const MotifWmHints = extern struct {
    flags: u32 = 2, // MWM_HINTS_DECORATIONS
    functions: u32 = 0,
    decorations: u32 = 0,
    input_mode: i32 = 0,
    status: u32 = 0,
};

const WmSizeHints = extern struct {
    flags: u32 = 0,
    x: i32 = 0,
    y: i32 = 0,
    width: i32 = 0,
    height: i32 = 0,
    min_width: i32 = 0,
    min_height: i32 = 0,
    max_width: i32 = 0,
    max_height: i32 = 0,
    width_inc: i32 = 0,
    height_inc: i32 = 0,
    min_aspect_num: i32 = 0,
    min_aspect_den: i32 = 0,
    max_aspect_num: i32 = 0,
    max_aspect_den: i32 = 0,
    base_width: i32 = 0,
    base_height: i32 = 0,
    win_gravity: u32 = 0,
};

pub const X11Window = struct {
    allocator: std.mem.Allocator,
    display: *X11Display,
    window_id: types.WindowId,

    // Layer 3 direct protocol handles
    window: xcb.window_t,
    visual_id: xcb.visualid_t,
    colormap: xcb.colormap_t,
    owns_colormap: bool = false,

    current_size: types.Size,
    min_size: ?types.Size = null,
    max_size: ?types.Size = null,
    resizable: bool = true,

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

    pub fn asWindow(self: *X11Window) Window {
        return .{
            .ptr = self,
            .vtable = &vtable,
        };
    }

    pub fn init(display: *X11Display, window_id: types.WindowId, config: types.WindowConfig) !*X11Window {
        const lib = &display.lib;
        const conn = display.connection;

        var depth: u8 = display.screen.root_depth;
        var visual: xcb.visualid_t = display.screen.root_visual;
        var cmap: xcb.colormap_t = display.screen.default_colormap;
        var owns_cmap = false;

        if (config.transparent) {
            if (findArgb32Visual(lib, display.screen)) |argb_vis| {
                depth = 32;
                visual = argb_vis;
                cmap = lib.generate_id(conn);
                _ = lib.create_colormap(conn, 0, cmap, display.root, visual);
                owns_cmap = true;
            }
        }

        const win_xid = lib.generate_id(conn);
        const event_mask: u32 = xcb.EVENT_MASK_KEY_PRESS |
            xcb.EVENT_MASK_KEY_RELEASE |
            xcb.EVENT_MASK_BUTTON_PRESS |
            xcb.EVENT_MASK_BUTTON_RELEASE |
            xcb.EVENT_MASK_ENTER_WINDOW |
            xcb.EVENT_MASK_LEAVE_WINDOW |
            xcb.EVENT_MASK_POINTER_MOTION |
            xcb.EVENT_MASK_EXPOSURE |
            xcb.EVENT_MASK_STRUCTURE_NOTIFY |
            xcb.EVENT_MASK_FOCUS_CHANGE;

        const value_mask: u32 = xcb.CW_BACK_PIXEL | xcb.CW_BORDER_PIXEL | xcb.CW_EVENT_MASK | xcb.CW_COLORMAP;
        const value_list = [_]u32{
            if (owns_cmap) 0 else display.screen.black_pixel,
            0,
            event_mask,
            cmap,
        };

        _ = lib.create_window(
            conn,
            depth,
            win_xid,
            display.root,
            0,
            0,
            @intCast(@min(config.size.width, 0xFFFF)),
            @intCast(@min(config.size.height, 0xFFFF)),
            0,
            xcb.WINDOW_CLASS_INPUT_OUTPUT,
            visual,
            value_mask,
            &value_list,
        );

        const self = try display.allocator.create(X11Window);
        self.* = .{
            .allocator = display.allocator,
            .display = display,
            .window_id = window_id,
            .window = win_xid,
            .visual_id = visual,
            .colormap = cmap,
            .owns_colormap = owns_cmap,
            .current_size = config.size,
            .min_size = config.min_size,
            .max_size = config.max_size,
            .resizable = config.resizable,
        };

        // Enable WM_DELETE_WINDOW
        _ = lib.change_property(
            conn,
            xcb.PROP_MODE_REPLACE,
            win_xid,
            display.atom_wm_protocols,
            xcb.ATOM_ATOM,
            32,
            1,
            &display.atom_wm_delete_window,
        );

        self.applyTitle(config.title);
        if (config.app_id) |app_id| {
            self.applyClass(app_id);
        }
        if (config.decorations == .none) {
            const hints = MotifWmHints{ .flags = 2, .decorations = 0 };
            _ = lib.change_property(
                conn,
                xcb.PROP_MODE_REPLACE,
                win_xid,
                display.atom_motif_wm_hints,
                display.atom_motif_wm_hints,
                32,
                @sizeOf(MotifWmHints) / 4,
                &hints,
            );
        }
        self.applySizeHints();

        if (config.parent) |parent_win| {
            if (parent_win.as(X11Window)) |pw| {
                _ = lib.change_property(
                    conn,
                    xcb.PROP_MODE_REPLACE,
                    win_xid,
                    xcb.ATOM_WM_TRANSIENT_FOR,
                    xcb.ATOM_WINDOW,
                    32,
                    1,
                    &pw.window,
                );
            }
        }

        if (config.activation_token) |token| {
            _ = lib.change_property(
                conn,
                xcb.PROP_MODE_REPLACE,
                win_xid,
                display.atom_net_startup_id,
                display.atom_utf8_string,
                8,
                @intCast(token.len),
                token.ptr,
            );
        }

        _ = lib.map_window(conn, win_xid);
        _ = lib.flush(conn);

        return self;
    }

    pub fn deinit(self: *X11Window) void {
        const lib = &self.display.lib;
        self.display.removeWindow(self);
        _ = lib.destroy_window(self.display.connection, self.window);
        if (self.owns_colormap) {
            _ = lib.free_colormap(self.display.connection, self.colormap);
        }
        _ = lib.flush(self.display.connection);
        self.allocator.destroy(self);
    }

    fn applyTitle(self: *X11Window, title: [:0]const u8) void {
        const lib = &self.display.lib;
        const conn = self.display.connection;
        _ = lib.change_property(conn, xcb.PROP_MODE_REPLACE, self.window, xcb.ATOM_WM_NAME, xcb.ATOM_STRING, 8, @intCast(title.len), title.ptr);
        _ = lib.change_property(conn, xcb.PROP_MODE_REPLACE, self.window, self.display.atom_net_wm_name, self.display.atom_utf8_string, 8, @intCast(title.len), title.ptr);
    }

    fn applyClass(self: *X11Window, app_id: [:0]const u8) void {
        var buf: [256]u8 = undefined;
        const n = @min(app_id.len, 120);
        @memcpy(buf[0..n], app_id[0..n]);
        buf[n] = 0;
        @memcpy(buf[n + 1 .. n + 1 + n], app_id[0..n]);
        buf[n + 1 + n] = 0;
        const total: u32 = @intCast((n + 1) * 2);
        _ = self.display.lib.change_property(
            self.display.connection,
            xcb.PROP_MODE_REPLACE,
            self.window,
            xcb.ATOM_WM_CLASS,
            xcb.ATOM_STRING,
            8,
            total,
            &buf,
        );
    }

    fn applySizeHints(self: *X11Window) void {
        var hints = WmSizeHints{};
        if (!self.resizable) {
            hints.flags = 16 | 32; // PMinSize | PMaxSize
            hints.min_width = @intCast(self.current_size.width);
            hints.min_height = @intCast(self.current_size.height);
            hints.max_width = @intCast(self.current_size.width);
            hints.max_height = @intCast(self.current_size.height);
        } else {
            if (self.min_size) |mn| {
                hints.flags |= 16;
                hints.min_width = @intCast(mn.width);
                hints.min_height = @intCast(mn.height);
            }
            if (self.max_size) |mx| {
                hints.flags |= 32;
                hints.max_width = @intCast(mx.width);
                hints.max_height = @intCast(mx.height);
            }
        }
        _ = self.display.lib.change_property(
            self.display.connection,
            xcb.PROP_MODE_REPLACE,
            self.window,
            xcb.ATOM_WM_NORMAL_HINTS,
            xcb.ATOM_WM_NORMAL_HINTS,
            32,
            @sizeOf(WmSizeHints) / 4,
            &hints,
        );
    }

    fn findArgb32Visual(lib: *const xcb.LibXcb, screen: *xcb.screen_t) ?xcb.visualid_t {
        var depth_iter = lib.screen_allowed_depths_iterator(screen);
        while (depth_iter.rem > 0) : (lib.depth_next(&depth_iter)) {
            const d = depth_iter.data orelse continue;
            if (d.depth == 32) {
                var vis_iter = lib.depth_visuals_iterator(d);
                while (vis_iter.rem > 0) : (lib.visualtype_next(&vis_iter)) {
                    const v = vis_iter.data orelse continue;
                    if (v.class == 4) return v.visual_id; // TrueColor
                }
            }
        }
        return null;
    }

    // VTable implementations //

    fn vtId(ptr: *anyopaque) types.WindowId {
        const self: *X11Window = @ptrCast(@alignCast(ptr));
        return self.window_id;
    }

    fn vtRawHandle(ptr: *anyopaque) types.RawWindowHandle {
        const self: *X11Window = @ptrCast(@alignCast(ptr));
        return .{
            .x11 = .{
                .connection = self.display.connection,
                .screen_number = self.display.screen_number,
                .window = self.window,
                .visual_id = self.visual_id,
            },
        };
    }

    fn vtSize(ptr: *anyopaque) types.Size {
        const self: *X11Window = @ptrCast(@alignCast(ptr));
        return self.current_size;
    }

    fn vtRequestRedraw(ptr: *anyopaque) void {
        const self: *X11Window = @ptrCast(@alignCast(ptr));
        self.display.events.push(.{ .redraw_requested = self.window_id });
    }

    fn vtSetTitle(ptr: *anyopaque, title: [:0]const u8) void {
        const self: *X11Window = @ptrCast(@alignCast(ptr));
        self.applyTitle(title);
        _ = self.display.lib.flush(self.display.connection);
    }

    fn vtSetMinSize(ptr: *anyopaque, min: ?types.Size) void {
        const self: *X11Window = @ptrCast(@alignCast(ptr));
        self.min_size = min;
        self.applySizeHints();
        _ = self.display.lib.flush(self.display.connection);
    }

    fn vtSetMaxSize(ptr: *anyopaque, max: ?types.Size) void {
        const self: *X11Window = @ptrCast(@alignCast(ptr));
        self.max_size = max;
        self.applySizeHints();
        _ = self.display.lib.flush(self.display.connection);
    }

    fn vtSetResizable(ptr: *anyopaque, resizable: bool) void {
        const self: *X11Window = @ptrCast(@alignCast(ptr));
        self.resizable = resizable;
        self.applySizeHints();
        _ = self.display.lib.flush(self.display.connection);
    }

    fn vtSetParent(ptr: *anyopaque, parent: ?Window) void {
        const self: *X11Window = @ptrCast(@alignCast(ptr));
        const p_win: xcb.window_t = if (parent) |p| blk: {
            if (p.as(X11Window)) |pw| break :blk pw.window;
            break :blk 0;
        } else 0;
        _ = self.display.lib.change_property(
            self.display.connection,
            xcb.PROP_MODE_REPLACE,
            self.window,
            xcb.ATOM_WM_TRANSIENT_FOR,
            xcb.ATOM_WINDOW,
            32,
            1,
            &p_win,
        );
        _ = self.display.lib.flush(self.display.connection);
    }

    fn vtActivate(ptr: *anyopaque, _: [:0]const u8) void {
        const self: *X11Window = @ptrCast(@alignCast(ptr));
        var msg = xcb.client_message_event_t{
            .response_type = xcb.CLIENT_MESSAGE,
            .format = 32,
            .sequence = 0,
            .window = self.window,
            .type = self.display.atom_net_active_window,
            .data = .{ .data32 = .{ 1, 0, 0, 0, 0 } },
        };
        _ = self.display.lib.send_event(self.display.connection, 0, self.display.root, 0x00180000, &msg);
        _ = self.display.lib.flush(self.display.connection);
    }

    fn vtDeinit(ptr: *anyopaque) void {
        const self: *X11Window = @ptrCast(@alignCast(ptr));
        self.deinit();
    }
};

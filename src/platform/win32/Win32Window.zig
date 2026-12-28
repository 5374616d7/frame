const std = @import("std");
const types = @import("../../types.zig");
const events = @import("../../events.zig");
const Window = @import("../../window.zig").Window;
const abi = @import("abi.zig");
const keys = @import("keys.zig");

const Win32Display = @import("Win32Display.zig").Win32Display;

pub const Win32Window = struct {
    allocator: std.mem.Allocator,
    display: *Win32Display,
    window_id: types.WindowId,

    // Layer 3 direct native handles
    hwnd: abi.HWND = undefined,
    hinstance: abi.HINSTANCE,

    current_size: types.Size,
    physical_size: types.Size,
    scale_factor: f32 = 1.0,
    window_state: events.WindowStateChangedEvent,

    decorations: types.DecorationMode = .prefer_server,
    min_size: ?types.Size = null,
    max_size: ?types.Size = null,
    resizable: bool = true,
    cursor_icon: types.CursorIcon = .default,
    cursor_visible: bool = true,
    hcursor: ?abi.HCURSOR = null,
    cursor_grab: types.CursorGrabMode = .none,
    pointer_inside: bool = false,
    idle_inhibited: bool = false,
    allow_tearing: bool = false,
    window_geometry: ?types.Rect = null,

    fullscreen: bool = false,
    saved_placement: abi.WINDOWPLACEMENT = .{},
    saved_style: isize = 0,
    saved_ex_style: isize = 0,

    is_popup: bool = false,
    owner_hwnd: ?abi.HWND = null,
    modal: bool = false,
    tablet_in_proximity: bool = false,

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

    pub fn asWindow(self: *Win32Window) Window {
        return .{
            .ptr = self,
            .vtable = &vtable,
        };
    }

    pub fn init(display: *Win32Display, window_id: types.WindowId, config: types.WindowConfig) !*Win32Window {
        const self = try display.allocator.create(Win32Window);
        errdefer display.allocator.destroy(self);

        var style: abi.DWORD = switch (config.decorations) {
            .prefer_server, .force_client => abi.WS_OVERLAPPEDWINDOW,
            .none => abi.WS_POPUP,
        };
        if (!config.resizable and config.decorations != .none) {
            style &= ~(abi.WS_THICKFRAME | abi.WS_MAXIMIZEBOX);
        }
        const ex_style: abi.DWORD = abi.WS_EX_APPWINDOW;

        var owner: ?abi.HWND = null;
        if (config.parent) |p| {
            if (p.as(Win32Window)) |pw| owner = pw.hwnd;
        }

        self.* = .{
            .allocator = display.allocator,
            .display = display,
            .window_id = window_id,
            .hinstance = display.hinstance,
            .current_size = config.size,
            .physical_size = config.size,
            .window_state = .{ .window_id = window_id },
            .decorations = config.decorations,
            .min_size = config.min_size,
            .max_size = config.max_size,
            .resizable = config.resizable,
            .hcursor = abi.LoadCursorW(null, cursorResource(.default)),
            .allow_tearing = config.allow_tearing,
            .owner_hwnd = owner,
            .modal = config.modal and owner != null,
        };

        const title_w = try abi.utf8ToUtf16Z(display.allocator, config.title);
        defer display.allocator.free(title_w);

        var rect = abi.RECT{
            .left = 0,
            .top = 0,
            .right = @intCast(config.size.width),
            .bottom = @intCast(config.size.height),
        };
        if (config.decorations == .prefer_server) {
            _ = abi.AdjustWindowRectEx(&rect, style, 0, ex_style);
        }

        const hwnd = abi.CreateWindowExW(
            ex_style,
            display.class_name.ptr,
            title_w.ptr,
            style,
            abi.CW_USEDEFAULT,
            abi.CW_USEDEFAULT,
            rect.right - rect.left,
            rect.bottom - rect.top,
            owner,
            null,
            display.hinstance,
            self,
        ) orelse return error.Win32CreateWindowFailed;
        self.hwnd = hwnd;
        errdefer _ = abi.DestroyWindow(hwnd);

        // Adjust outer window size using the actual monitor DPI.
        const dpi = display.queryDpiForWindow(hwnd);
        self.scale_factor = @as(f32, @floatFromInt(dpi)) / 96.0;
        const phys_w: i32 = @intFromFloat(@round(@as(f32, @floatFromInt(config.size.width)) * self.scale_factor));
        const phys_h: i32 = @intFromFloat(@round(@as(f32, @floatFromInt(config.size.height)) * self.scale_factor));
        self.physical_size = .{
            .width = @intCast(@max(phys_w, 1)),
            .height = @intCast(@max(phys_h, 1)),
        };

        if (config.decorations == .force_client or dpi != 96) {
            var dpi_rect = abi.RECT{ .left = 0, .top = 0, .right = phys_w, .bottom = phys_h };
            if (config.decorations == .prefer_server) {
                if (display.api.AdjustWindowRectExForDpi) |adjDpi| {
                    _ = adjDpi(&dpi_rect, style, 0, ex_style, dpi);
                } else {
                    _ = abi.AdjustWindowRectEx(&dpi_rect, style, 0, ex_style);
                }
            }
            _ = abi.SetWindowPos(
                hwnd,
                null,
                0,
                0,
                dpi_rect.right - dpi_rect.left,
                dpi_rect.bottom - dpi_rect.top,
                abi.SWP_NOMOVE | abi.SWP_NOZORDER | abi.SWP_FRAMECHANGED,
            );
        }

        if (config.transparent) {
            if (display.api.DwmExtendFrameIntoClientArea) |extend| {
                const margins = abi.MARGINS{
                    .cxLeftWidth = -1,
                    .cxRightWidth = -1,
                    .cyTopHeight = -1,
                    .cyBottomHeight = -1,
                };
                _ = extend(hwnd, &margins);
            }
        }

        abi.DragAcceptFiles(hwnd, 1);

        if (self.modal) {
            if (owner) |oh| _ = abi.EnableWindow(oh, 0);
        }

        if (config.inhibit_idle) {
            self.setIdleInhibited(true);
        }

        if (config.fullscreen) {
            self.setFullscreen(true);
        }

        _ = abi.ShowWindow(hwnd, abi.SW_SHOW);

        return self;
    }

    pub fn initPopup(display: *Win32Display, window_id: types.WindowId, config: types.PopupConfig) !*Win32Window {
        const parent_win = config.parent.as(Win32Window) orelse return error.InvalidParentWindow;

        const self = try display.allocator.create(Win32Window);
        errdefer display.allocator.destroy(self);

        var pt = abi.POINT{ .x = config.x, .y = config.y };
        _ = abi.ClientToScreen(parent_win.hwnd, &pt);

        const dpi = display.queryDpiForWindow(parent_win.hwnd);
        const scale = @as(f32, @floatFromInt(dpi)) / 96.0;
        const phys_w: i32 = @intFromFloat(@round(@as(f32, @floatFromInt(config.size.width)) * scale));
        const phys_h: i32 = @intFromFloat(@round(@as(f32, @floatFromInt(config.size.height)) * scale));

        const style: abi.DWORD = abi.WS_POPUP;
        var ex_style: abi.DWORD = abi.WS_EX_TOOLWINDOW;
        if (!config.grab) ex_style |= abi.WS_EX_NOACTIVATE;

        self.* = .{
            .allocator = display.allocator,
            .display = display,
            .window_id = window_id,
            .hinstance = display.hinstance,
            .current_size = config.size,
            .physical_size = .{
                .width = @intCast(@max(phys_w, 1)),
                .height = @intCast(@max(phys_h, 1)),
            },
            .scale_factor = scale,
            .window_state = .{ .window_id = window_id },
            .decorations = .none,
            .resizable = false,
            .hcursor = abi.LoadCursorW(null, cursorResource(.default)),
            .is_popup = true,
            .owner_hwnd = parent_win.hwnd,
        };

        const hwnd = abi.CreateWindowExW(
            ex_style,
            display.class_name.ptr,
            std.unicode.utf8ToUtf16LeStringLiteral(""),
            style,
            pt.x,
            pt.y,
            phys_w,
            phys_h,
            parent_win.hwnd,
            null,
            display.hinstance,
            self,
        ) orelse return error.Win32CreateWindowFailed;
        self.hwnd = hwnd;

        if (config.transparent) {
            if (display.api.DwmExtendFrameIntoClientArea) |extend| {
                const margins = abi.MARGINS{
                    .cxLeftWidth = -1,
                    .cxRightWidth = -1,
                    .cyTopHeight = -1,
                    .cyBottomHeight = -1,
                };
                _ = extend(hwnd, &margins);
            }
        }

        _ = abi.ShowWindow(hwnd, if (config.grab) abi.SW_SHOW else abi.SW_SHOWNOACTIVATE);
        return self;
    }

    pub fn deinit(self: *Win32Window) void {
        if (self.idle_inhibited) {
            self.display.updateIdleInhibit(false);
            self.idle_inhibited = false;
        }
        if (self.cursor_grab != .none) {
            _ = abi.ClipCursor(null);
            self.cursor_grab = .none;
        }
        if (self.modal) {
            if (self.owner_hwnd) |oh| _ = abi.EnableWindow(oh, 1);
            self.modal = false;
        }
        self.display.removeWindow(self);
        _ = abi.DestroyWindow(self.hwnd);
        self.allocator.destroy(self);
    }

    fn setIdleInhibited(self: *Win32Window, inhibited: bool) void {
        if (self.idle_inhibited == inhibited) return;
        self.idle_inhibited = inhibited;
        self.display.updateIdleInhibit(inhibited);
    }

    fn setFullscreen(self: *Win32Window, fullscreen: bool) void {
        if (self.fullscreen == fullscreen) return;
        self.fullscreen = fullscreen;

        if (fullscreen) {
            self.saved_style = abi.GetWindowLongPtrW(self.hwnd, abi.GWL_STYLE);
            self.saved_ex_style = abi.GetWindowLongPtrW(self.hwnd, abi.GWL_EXSTYLE);
            self.saved_placement = .{ .length = @sizeOf(abi.WINDOWPLACEMENT) };
            _ = abi.GetWindowPlacement(self.hwnd, &self.saved_placement);

            const hmon = abi.MonitorFromWindow(self.hwnd, abi.MONITOR_DEFAULTTONEAREST) orelse return;
            var mi = abi.MONITORINFO{ .cbSize = @sizeOf(abi.MONITORINFO) };
            if (abi.GetMonitorInfoW(hmon, &mi) == 0) return;

            const fs_style = self.saved_style & ~@as(isize, @intCast(abi.WS_OVERLAPPEDWINDOW));
            _ = abi.SetWindowLongPtrW(self.hwnd, abi.GWL_STYLE, fs_style);
            _ = abi.SetWindowPos(
                self.hwnd,
                abi.HWND_TOP,
                mi.rcMonitor.left,
                mi.rcMonitor.top,
                mi.rcMonitor.right - mi.rcMonitor.left,
                mi.rcMonitor.bottom - mi.rcMonitor.top,
                abi.SWP_FRAMECHANGED | abi.SWP_NOOWNERZORDER,
            );
        } else {
            _ = abi.SetWindowLongPtrW(self.hwnd, abi.GWL_STYLE, self.saved_style);
            _ = abi.SetWindowLongPtrW(self.hwnd, abi.GWL_EXSTYLE, self.saved_ex_style);
            _ = abi.SetWindowPlacement(self.hwnd, &self.saved_placement);
            _ = abi.SetWindowPos(
                self.hwnd,
                null,
                0,
                0,
                0,
                0,
                abi.SWP_NOMOVE | abi.SWP_NOSIZE | abi.SWP_NOZORDER | abi.SWP_NOOWNERZORDER | abi.SWP_FRAMECHANGED,
            );
        }

        self.window_state.fullscreen = fullscreen;
        self.display.events.push(.{ .window_state_changed = self.window_state });
    }

    fn updateClipCursor(self: *Win32Window) void {
        if (self.cursor_grab == .none) {
            _ = abi.ClipCursor(null);
            return;
        }
        var rc: abi.RECT = .{};
        if (abi.GetClientRect(self.hwnd, &rc) == 0) return;
        var tl = abi.POINT{ .x = rc.left, .y = rc.top };
        var br = abi.POINT{ .x = rc.right, .y = rc.bottom };
        _ = abi.ClientToScreen(self.hwnd, &tl);
        _ = abi.ClientToScreen(self.hwnd, &br);
        const screen_rc = abi.RECT{ .left = tl.x, .top = tl.y, .right = br.x, .bottom = br.y };
        _ = abi.ClipCursor(&screen_rc);
    }

    fn recenterCursor(self: *Win32Window) void {
        var rc: abi.RECT = .{};
        if (abi.GetClientRect(self.hwnd, &rc) == 0) return;
        var center = abi.POINT{
            .x = @divTrunc(rc.right - rc.left, 2),
            .y = @divTrunc(rc.bottom - rc.top, 2),
        };
        _ = abi.ClientToScreen(self.hwnd, &center);
        _ = abi.SetCursorPos(center.x, center.y);
    }

    fn cursorResource(icon: types.CursorIcon) [*:0]align(1) const abi.WCHAR {
        return switch (icon) {
            .default => abi.IDC_ARROW,
            .pointer => abi.IDC_HAND,
            .text => abi.IDC_IBEAM,
            .crosshair => abi.IDC_CROSS,
            .grab, .grabbing, .move => abi.IDC_SIZEALL,
            .not_allowed => abi.IDC_NO,
            .wait => abi.IDC_WAIT,
            .progress => abi.IDC_APPSTARTING,
            .resize_n, .resize_s => abi.IDC_SIZENS,
            .resize_e, .resize_w => abi.IDC_SIZEWE,
            .resize_ne, .resize_sw => abi.IDC_SIZENESW,
            .resize_nw, .resize_se => abi.IDC_SIZENWSE,
        };
    }

    fn toLogical(self: *const Win32Window, phys: i32) f64 {
        return @as(f64, @floatFromInt(phys)) / @as(f64, self.scale_factor);
    }

    pub fn handleMessage(self: *Win32Window, msg: abi.UINT, wparam: abi.WPARAM, lparam: abi.LPARAM) ?abi.LRESULT {
        switch (msg) {
            abi.WM_CLOSE => {
                self.display.events.push(.{ .close_requested = self.window_id });
                return 0;
            },
            abi.WM_PAINT => {
                var ps: abi.PAINTSTRUCT = .{};
                _ = abi.BeginPaint(self.hwnd, &ps);
                _ = abi.EndPaint(self.hwnd, &ps);
                self.display.events.push(.{ .redraw_requested = self.window_id });
                return 0;
            },
            abi.WM_SIZE => {
                const pw: u32 = abi.loWord(@bitCast(lparam));
                const ph: u32 = abi.hiWord(@bitCast(lparam));
                self.physical_size = .{ .width = pw, .height = ph };
                const lw: u32 = if (pw == 0) 0 else @intFromFloat(@round(@as(f32, @floatFromInt(pw)) / self.scale_factor));
                const lh: u32 = if (ph == 0) 0 else @intFromFloat(@round(@as(f32, @floatFromInt(ph)) / self.scale_factor));
                self.current_size = .{ .width = lw, .height = lh };

                var state_changed = false;
                const new_min = wparam == abi.SIZE_MINIMIZED;
                const new_max = wparam == abi.SIZE_MAXIMIZED;
                if (self.window_state.minimized != new_min or self.window_state.maximized != new_max) {
                    self.window_state.minimized = new_min;
                    self.window_state.maximized = new_max;
                    state_changed = true;
                }
                if (state_changed) {
                    self.display.events.push(.{ .window_state_changed = self.window_state });
                }
                self.display.events.push(.{ .resized = .{
                    .window_id = self.window_id,
                    .width = lw,
                    .height = lh,
                    .physical_width = pw,
                    .physical_height = ph,
                    .scale_factor = self.scale_factor,
                } });
                if (self.cursor_grab != .none) self.updateClipCursor();
                return 0;
            },
            abi.WM_MOVE => {
                self.display.events.push(.{ .window_moved = .{
                    .window_id = self.window_id,
                    .x = abi.getXLParam(lparam),
                    .y = abi.getYLParam(lparam),
                } });
                if (self.cursor_grab != .none) self.updateClipCursor();
                return 0;
            },
            abi.WM_DPICHANGED => {
                const new_dpi: u32 = abi.loWord(wparam);
                self.scale_factor = @as(f32, @floatFromInt(new_dpi)) / 96.0;
                const suggested: *const abi.RECT = @ptrFromInt(@as(usize, @bitCast(lparam)));
                _ = abi.SetWindowPos(
                    self.hwnd,
                    null,
                    suggested.left,
                    suggested.top,
                    suggested.right - suggested.left,
                    suggested.bottom - suggested.top,
                    abi.SWP_NOZORDER | abi.SWP_NOACTIVATE,
                );
                self.display.events.push(.{ .scale_factor_changed = .{
                    .window_id = self.window_id,
                    .scale_factor = self.scale_factor,
                    .physical_width = self.physical_size.width,
                    .physical_height = self.physical_size.height,
                } });
                return 0;
            },
            abi.WM_GETMINMAXINFO => {
                if (self.min_size == null and self.max_size == null) return null;
                const mmi: *abi.MINMAXINFO = @ptrFromInt(@as(usize, @bitCast(lparam)));
                const style: abi.DWORD = @truncate(@as(usize, @bitCast(abi.GetWindowLongPtrW(self.hwnd, abi.GWL_STYLE))));
                const ex_style: abi.DWORD = @truncate(@as(usize, @bitCast(abi.GetWindowLongPtrW(self.hwnd, abi.GWL_EXSTYLE))));
                const dpi = self.display.queryDpiForWindow(self.hwnd);

                var border = abi.RECT{};
                if (self.decorations == .prefer_server) {
                    if (self.display.api.AdjustWindowRectExForDpi) |adjDpi| {
                        _ = adjDpi(&border, style, 0, ex_style, dpi);
                    } else {
                        _ = abi.AdjustWindowRectEx(&border, style, 0, ex_style);
                    }
                }
                const bw = border.right - border.left;
                const bh = border.bottom - border.top;

                if (self.min_size) |ms| {
                    mmi.ptMinTrackSize.x = @as(i32, @intFromFloat(@round(@as(f32, @floatFromInt(ms.width)) * self.scale_factor))) + bw;
                    mmi.ptMinTrackSize.y = @as(i32, @intFromFloat(@round(@as(f32, @floatFromInt(ms.height)) * self.scale_factor))) + bh;
                }
                if (self.max_size) |ms| {
                    mmi.ptMaxTrackSize.x = @as(i32, @intFromFloat(@round(@as(f32, @floatFromInt(ms.width)) * self.scale_factor))) + bw;
                    mmi.ptMaxTrackSize.y = @as(i32, @intFromFloat(@round(@as(f32, @floatFromInt(ms.height)) * self.scale_factor))) + bh;
                }
                return 0;
            },
            abi.WM_NCCALCSIZE => {
                if (self.decorations == .force_client and !self.fullscreen and wparam != 0) {
                    if (abi.IsZoomed(self.hwnd) != 0) {
                        const params: *abi.NCCALCSIZE_PARAMS = @ptrFromInt(@as(usize, @bitCast(lparam)));
                        if (abi.MonitorFromWindow(self.hwnd, abi.MONITOR_DEFAULTTONEAREST)) |hmon| {
                            var mi = abi.MONITORINFO{ .cbSize = @sizeOf(abi.MONITORINFO) };
                            if (abi.GetMonitorInfoW(hmon, &mi) != 0) {
                                params.rgrc[0] = mi.rcWork;
                            }
                        }
                    }
                    return 0;
                }
                return null;
            },
            abi.WM_ACTIVATE => {
                const activated = abi.loWord(wparam) != abi.WA_INACTIVE;
                self.window_state.activated = activated;
                self.display.events.push(.{ .window_state_changed = self.window_state });
                return 0;
            },
            abi.WM_SETFOCUS => {
                self.display.events.push(.{ .focus_changed = .{
                    .window_id = self.window_id,
                    .focused = true,
                } });
                if (self.cursor_grab != .none) self.updateClipCursor();
                return 0;
            },
            abi.WM_KILLFOCUS => {
                if (self.cursor_grab != .none) {
                    _ = abi.ClipCursor(null);
                }
                self.display.events.push(.{ .focus_changed = .{
                    .window_id = self.window_id,
                    .focused = false,
                } });
                return 0;
            },
            abi.WM_KEYDOWN, abi.WM_SYSKEYDOWN, abi.WM_KEYUP, abi.WM_SYSKEYUP => {
                const pressed = (msg == abi.WM_KEYDOWN or msg == abi.WM_SYSKEYDOWN);
                const lp_u: usize = @bitCast(lparam);
                const scancode: u32 = @truncate((lp_u >> 16) & 0xFF);
                const extended = (lp_u & (1 << 24)) != 0;
                const was_down = (lp_u & (1 << 30)) != 0;
                const is_repeat = pressed and was_down;

                const vk: u32 = @truncate(wparam);
                const mapped = keys.mapVirtualKey(vk, scancode, extended);
                const mods = keys.queryModifiers();
                if (@as(u8, @bitCast(mods)) != @as(u8, @bitCast(self.display.last_modifiers))) {
                    self.display.last_modifiers = mods;
                    self.display.events.push(.{ .modifiers_changed = .{
                        .window_id = self.window_id,
                        .modifiers = mods,
                    } });
                }

                const text = keys.translateUtf8(vk, scancode, pressed);
                self.display.events.push(.{ .key = .{
                    .window_id = self.window_id,
                    .scancode = scancode,
                    .keysym = mapped.keysym,
                    .key = mapped.key,
                    .state = if (is_repeat) .repeat else if (pressed) .pressed else .released,
                    .modifiers = mods,
                    .utf8_len = text.len,
                    .utf8_buf = text.buf,
                } });
                return if (msg == abi.WM_SYSKEYDOWN or msg == abi.WM_SYSKEYUP) null else 0;
            },
            abi.WM_MOUSEMOVE => {
                const x = self.toLogical(abi.getXLParam(lparam));
                const y = self.toLogical(abi.getYLParam(lparam));
                if (!self.pointer_inside) {
                    self.pointer_inside = true;
                    var tme = abi.TRACKMOUSEEVENT{
                        .dwFlags = abi.TME_LEAVE,
                        .hwndTrack = self.hwnd,
                    };
                    _ = abi.TrackMouseEvent(&tme);
                    self.display.events.push(.{ .pointer_enter = .{
                        .window_id = self.window_id,
                        .x = x,
                        .y = y,
                    } });
                }
                self.display.events.push(.{ .pointer_motion = .{
                    .window_id = self.window_id,
                    .x = x,
                    .y = y,
                } });
                if (self.cursor_grab == .locked) {
                    self.recenterCursor();
                }
                return 0;
            },
            abi.WM_MOUSELEAVE => {
                self.pointer_inside = false;
                self.display.events.push(.{ .pointer_leave = self.window_id });
                return 0;
            },
            abi.WM_LBUTTONDOWN, abi.WM_LBUTTONUP => {
                return self.handleMouseButton(.left, msg == abi.WM_LBUTTONDOWN, lparam);
            },
            abi.WM_RBUTTONDOWN, abi.WM_RBUTTONUP => {
                return self.handleMouseButton(.right, msg == abi.WM_RBUTTONDOWN, lparam);
            },
            abi.WM_MBUTTONDOWN, abi.WM_MBUTTONUP => {
                return self.handleMouseButton(.middle, msg == abi.WM_MBUTTONDOWN, lparam);
            },
            abi.WM_XBUTTONDOWN, abi.WM_XBUTTONUP => {
                const xbtn = abi.getXButtonWParam(wparam);
                const btn: events.MouseButton = if (xbtn == abi.XBUTTON1) .side else .extra;
                return self.handleMouseButton(btn, msg == abi.WM_XBUTTONDOWN, lparam);
            },
            abi.WM_MOUSEWHEEL => {
                const delta = @as(f64, @floatFromInt(abi.getWheelDeltaWParam(wparam))) / 120.0;
                self.display.events.push(.{ .pointer_scroll = .{
                    .window_id = self.window_id,
                    .dx = 0,
                    .dy = delta,
                } });
                return 0;
            },
            abi.WM_MOUSEHWHEEL => {
                const delta = @as(f64, @floatFromInt(abi.getWheelDeltaWParam(wparam))) / 120.0;
                self.display.events.push(.{ .pointer_scroll = .{
                    .window_id = self.window_id,
                    .dx = delta,
                    .dy = 0,
                } });
                return 0;
            },
            abi.WM_SETCURSOR => {
                if (abi.loWord(@bitCast(lparam)) == abi.HTCLIENT) {
                    const effective = if (self.cursor_visible and self.cursor_grab != .locked) self.hcursor else null;
                    _ = abi.SetCursor(effective);
                    return 1;
                }
                return null;
            },
            abi.WM_POINTERDOWN, abi.WM_POINTERUPDATE, abi.WM_POINTERUP, abi.WM_POINTERCAPTURECHANGED, abi.WM_POINTERENTER, abi.WM_POINTERLEAVE => {
                return self.handlePointerMessage(msg, wparam);
            },
            abi.WM_DROPFILES => {
                self.handleDropFiles(wparam);
                return 0;
            },
            abi.WM_IME_STARTCOMPOSITION => return null,
            abi.WM_IME_COMPOSITION => {
                self.handleImeComposition(lparam);
                return null;
            },
            abi.WM_IME_ENDCOMPOSITION => {
                self.display.events.push(.{ .ime_preedit = .{
                    .window_id = self.window_id,
                    .text = "",
                    .cursor_begin = 0,
                    .cursor_end = 0,
                } });
                return null;
            },
            else => return null,
        }
    }

    fn handleMouseButton(self: *Win32Window, button: events.MouseButton, pressed: bool, lparam: abi.LPARAM) abi.LRESULT {
        if (pressed) {
            _ = abi.SetCapture(self.hwnd);
        } else {
            _ = abi.ReleaseCapture();
        }
        self.display.events.push(.{ .pointer_button = .{
            .window_id = self.window_id,
            .button = button,
            .state = if (pressed) .pressed else .released,
            .x = self.toLogical(abi.getXLParam(lparam)),
            .y = self.toLogical(abi.getYLParam(lparam)),
        } });
        return 0;
    }

    fn handlePointerMessage(self: *Win32Window, msg: abi.UINT, wparam: abi.WPARAM) ?abi.LRESULT {
        const getInfo = self.display.api.GetPointerInfo orelse return null;
        const pid = abi.getPointerIdWParam(wparam);
        var info: abi.POINTER_INFO = .{};
        if (getInfo(pid, &info) == 0) return null;

        var pt = info.ptPixelLocation;
        _ = abi.ScreenToClient(self.hwnd, &pt);
        const x = self.toLogical(pt.x);
        const y = self.toLogical(pt.y);

        switch (info.pointerType) {
            abi.PT_TOUCH => {
                const canceled = (info.pointerFlags & abi.POINTER_FLAG_CANCELED) != 0;
                if (msg == abi.WM_POINTERCAPTURECHANGED or canceled) {
                    self.display.events.push(.{ .touch_cancel = self.window_id });
                    return 0;
                }
                switch (msg) {
                    abi.WM_POINTERDOWN => self.display.events.push(.{ .touch_down = .{
                        .window_id = self.window_id,
                        .id = @intCast(pid),
                        .x = x,
                        .y = y,
                    } }),
                    abi.WM_POINTERUPDATE => self.display.events.push(.{ .touch_motion = .{
                        .window_id = self.window_id,
                        .id = @intCast(pid),
                        .x = x,
                        .y = y,
                    } }),
                    abi.WM_POINTERUP => self.display.events.push(.{ .touch_up = .{
                        .window_id = self.window_id,
                        .id = @intCast(pid),
                        .x = x,
                        .y = y,
                    } }),
                    else => return null,
                }
                return 0;
            },
            abi.PT_PEN => {
                var pressure: f32 = 0;
                var tilt_x: f32 = 0;
                var tilt_y: f32 = 0;
                var barrel = false;
                if (self.display.api.GetPointerPenInfo) |getPen| {
                    var pen: abi.POINTER_PEN_INFO = .{};
                    if (getPen(pid, &pen) != 0) {
                        if ((pen.penMask & abi.PEN_MASK_PRESSURE) != 0) {
                            pressure = @as(f32, @floatFromInt(pen.pressure)) / 1024.0;
                        }
                        if ((pen.penMask & abi.PEN_MASK_TILT_X) != 0) {
                            tilt_x = @floatFromInt(pen.tiltX);
                        }
                        if ((pen.penMask & abi.PEN_MASK_TILT_Y) != 0) {
                            tilt_y = @floatFromInt(pen.tiltY);
                        }
                        barrel = (pen.penFlags & abi.PEN_FLAG_BARREL) != 0;
                    }
                }
                switch (msg) {
                    abi.WM_POINTERENTER => {
                        if (!self.tablet_in_proximity) {
                            self.tablet_in_proximity = true;
                            self.display.events.push(.{ .tablet_proximity = .{
                                .window_id = self.window_id,
                                .in_proximity = true,
                            } });
                        }
                    },
                    abi.WM_POINTERLEAVE => {
                        if (self.tablet_in_proximity) {
                            self.tablet_in_proximity = false;
                            self.display.events.push(.{ .tablet_proximity = .{
                                .window_id = self.window_id,
                                .in_proximity = false,
                            } });
                        }
                    },
                    abi.WM_POINTERDOWN => {
                        self.display.events.push(.{ .tablet_motion = .{
                            .window_id = self.window_id,
                            .x = x,
                            .y = y,
                            .pressure = pressure,
                            .tilt_x = tilt_x,
                            .tilt_y = tilt_y,
                        } });
                        self.display.events.push(.{ .tablet_button = .{
                            .window_id = self.window_id,
                            .button = if (barrel) 1 else 0,
                            .state = .pressed,
                        } });
                    },
                    abi.WM_POINTERUP => {
                        self.display.events.push(.{ .tablet_button = .{
                            .window_id = self.window_id,
                            .button = if (barrel) 1 else 0,
                            .state = .released,
                        } });
                    },
                    abi.WM_POINTERUPDATE => {
                        self.display.events.push(.{ .tablet_motion = .{
                            .window_id = self.window_id,
                            .x = x,
                            .y = y,
                            .pressure = pressure,
                            .tilt_x = tilt_x,
                            .tilt_y = tilt_y,
                        } });
                    },
                    else => return null,
                }
                return 0;
            },
            else => return null,
        }
    }

    fn handleDropFiles(self: *Win32Window, wparam: abi.WPARAM) void {
        const hdrop: abi.HDROP = @ptrFromInt(wparam);
        defer abi.DragFinish(hdrop);

        const count = abi.DragQueryFileW(hdrop, 0xFFFFFFFF, null, 0);
        var i: abi.UINT = 0;
        while (i < count) : (i += 1) {
            const len = abi.DragQueryFileW(hdrop, i, null, 0);
            if (len == 0) continue;
            const wbuf = self.allocator.alloc(u16, len + 1) catch continue;
            defer self.allocator.free(wbuf);
            const copied = abi.DragQueryFileW(hdrop, i, wbuf.ptr, len + 1);
            if (copied == 0) continue;
            const utf8 = abi.utf16ToUtf8(self.allocator, wbuf[0..copied]) catch continue;
            defer self.allocator.free(utf8);
            const path = self.display.events.allocText(utf8);
            self.display.events.push(.{ .dropped_file = .{
                .window_id = self.window_id,
                .path = path,
            } });
        }
    }

    fn handleImeComposition(self: *Win32Window, lparam: abi.LPARAM) void {
        const flags: abi.DWORD = @truncate(@as(usize, @bitCast(lparam)));
        const himc = abi.ImmGetContext(self.hwnd) orelse return;
        defer _ = abi.ImmReleaseContext(self.hwnd, himc);

        if ((flags & abi.GCS_RESULTSTR) != 0) {
            if (self.readImeString(himc, abi.GCS_RESULTSTR)) |text| {
                defer self.allocator.free(text);
                const s = self.display.events.allocText(text);
                self.display.events.push(.{ .ime_commit = .{
                    .window_id = self.window_id,
                    .text = s,
                } });
            }
        }
        if ((flags & abi.GCS_COMPSTR) != 0) {
            const cursor = abi.ImmGetCompositionStringW(himc, abi.GCS_CURSORPOS, null, 0);
            if (self.readImeString(himc, abi.GCS_COMPSTR)) |text| {
                defer self.allocator.free(text);
                const s = self.display.events.allocText(text);
                const pos: i32 = if (cursor >= 0) @intCast(cursor) else 0;
                self.display.events.push(.{ .ime_preedit = .{
                    .window_id = self.window_id,
                    .text = s,
                    .cursor_begin = pos,
                    .cursor_end = pos,
                } });
            }
        }
    }

    fn readImeString(self: *Win32Window, himc: abi.HIMC, index: abi.DWORD) ?[]u8 {
        const byte_len = abi.ImmGetCompositionStringW(himc, index, null, 0);
        if (byte_len <= 0) return null;
        const unit_count: usize = @intCast(@divTrunc(byte_len, 2));
        const wbuf = self.allocator.alloc(u16, unit_count) catch return null;
        defer self.allocator.free(wbuf);
        const got = abi.ImmGetCompositionStringW(himc, index, wbuf.ptr, @intCast(byte_len));
        if (got <= 0) return null;
        const got_units: usize = @intCast(@divTrunc(got, 2));
        return abi.utf16ToUtf8(self.allocator, wbuf[0..got_units]) catch null;
    }

    // Window.VTable callbacks
    fn vtId(ptr: *anyopaque) types.WindowId {
        const self: *Win32Window = @ptrCast(@alignCast(ptr));
        return self.window_id;
    }

    fn vtRawHandle(ptr: *anyopaque) types.RawWindowHandle {
        const self: *Win32Window = @ptrCast(@alignCast(ptr));
        return .{ .win32 = .{
            .hwnd = self.hwnd,
            .hinstance = self.hinstance,
        } };
    }

    fn vtSize(ptr: *anyopaque) types.Size {
        const self: *Win32Window = @ptrCast(@alignCast(ptr));
        return self.current_size;
    }

    fn vtTiledEdges(_: *anyopaque) types.TiledEdges {
        return types.TiledEdges.NONE;
    }

    fn vtRequestRedraw(ptr: *anyopaque) void {
        const self: *Win32Window = @ptrCast(@alignCast(ptr));
        _ = abi.InvalidateRect(self.hwnd, null, 0);
    }

    fn vtSetTitle(ptr: *anyopaque, title: [:0]const u8) void {
        const self: *Win32Window = @ptrCast(@alignCast(ptr));
        const title_w = abi.utf8ToUtf16Z(self.allocator, title) catch return;
        defer self.allocator.free(title_w);
        _ = abi.SetWindowTextW(self.hwnd, title_w.ptr);
    }

    fn vtSetMinSize(ptr: *anyopaque, min: ?types.Size) void {
        const self: *Win32Window = @ptrCast(@alignCast(ptr));
        self.min_size = min;
    }

    fn vtSetMaxSize(ptr: *anyopaque, max: ?types.Size) void {
        const self: *Win32Window = @ptrCast(@alignCast(ptr));
        self.max_size = max;
    }

    fn vtSetResizable(ptr: *anyopaque, resizable: bool) void {
        const self: *Win32Window = @ptrCast(@alignCast(ptr));
        self.resizable = resizable;
        if (self.decorations == .none or self.fullscreen) return;
        var style = abi.GetWindowLongPtrW(self.hwnd, abi.GWL_STYLE);
        const mask: isize = @intCast(abi.WS_THICKFRAME | abi.WS_MAXIMIZEBOX);
        if (resizable) {
            style |= mask;
        } else {
            style &= ~mask;
        }
        _ = abi.SetWindowLongPtrW(self.hwnd, abi.GWL_STYLE, style);
        _ = abi.SetWindowPos(self.hwnd, null, 0, 0, 0, 0, abi.SWP_NOMOVE | abi.SWP_NOSIZE | abi.SWP_NOZORDER | abi.SWP_FRAMECHANGED);
    }

    fn vtSetParent(ptr: *anyopaque, parent: ?Window) void {
        const self: *Win32Window = @ptrCast(@alignCast(ptr));
        var owner: isize = 0;
        if (parent) |p| {
            if (p.as(Win32Window)) |pw| {
                self.owner_hwnd = pw.hwnd;
                owner = @intCast(@intFromPtr(pw.hwnd));
            }
        } else {
            self.owner_hwnd = null;
        }
        _ = abi.SetWindowLongPtrW(self.hwnd, abi.GWLP_HWNDPARENT, owner);
    }

    fn vtActivate(ptr: *anyopaque, _: [:0]const u8) void {
        const self: *Win32Window = @ptrCast(@alignCast(ptr));
        _ = abi.SetForegroundWindow(self.hwnd);
        _ = abi.BringWindowToTop(self.hwnd);
    }

    fn vtSetCursorIcon(ptr: *anyopaque, icon: types.CursorIcon) void {
        const self: *Win32Window = @ptrCast(@alignCast(ptr));
        self.cursor_icon = icon;
        self.hcursor = abi.LoadCursorW(null, cursorResource(icon));
        if (self.pointer_inside and self.cursor_visible and self.cursor_grab != .locked) {
            _ = abi.SetCursor(self.hcursor);
        }
    }

    fn vtSetCursorVisible(ptr: *anyopaque, visible: bool) void {
        const self: *Win32Window = @ptrCast(@alignCast(ptr));
        self.cursor_visible = visible;
        if (self.pointer_inside) {
            _ = abi.SetCursor(if (visible and self.cursor_grab != .locked) self.hcursor else null);
        }
    }

    fn vtSetCursorGrab(ptr: *anyopaque, mode: types.CursorGrabMode) void {
        const self: *Win32Window = @ptrCast(@alignCast(ptr));
        self.cursor_grab = mode;
        self.updateClipCursor();
        if (mode == .locked) {
            _ = abi.SetCursor(null);
            self.recenterCursor();
        } else if (self.pointer_inside and self.cursor_visible) {
            _ = abi.SetCursor(self.hcursor);
        }
    }

    fn vtSetIdleInhibited(ptr: *anyopaque, inhibited: bool) void {
        const self: *Win32Window = @ptrCast(@alignCast(ptr));
        self.setIdleInhibited(inhibited);
    }

    fn vtSetShortcutsInhibited(_: *anyopaque, _: bool) void {}

    fn vtSetAllowTearing(ptr: *anyopaque, allow: bool) void {
        const self: *Win32Window = @ptrCast(@alignCast(ptr));
        self.allow_tearing = allow;
    }

    fn vtSetWindowGeometry(ptr: *anyopaque, rect: ?types.Rect) void {
        const self: *Win32Window = @ptrCast(@alignCast(ptr));
        self.window_geometry = rect;
    }

    fn vtSetImeCursorArea(ptr: *anyopaque, rect: types.Rect) void {
        const self: *Win32Window = @ptrCast(@alignCast(ptr));
        const himc = abi.ImmGetContext(self.hwnd) orelse return;
        defer _ = abi.ImmReleaseContext(self.hwnd, himc);

        const x: i32 = @intFromFloat(@round(@as(f32, @floatFromInt(rect.x)) * self.scale_factor));
        const y: i32 = @intFromFloat(@round(@as(f32, @floatFromInt(rect.y)) * self.scale_factor));
        const w: i32 = @intFromFloat(@round(@as(f32, @floatFromInt(rect.width)) * self.scale_factor));
        const h: i32 = @intFromFloat(@round(@as(f32, @floatFromInt(rect.height)) * self.scale_factor));

        const comp = abi.COMPOSITIONFORM{
            .dwStyle = abi.CFS_POINT,
            .ptCurrentPos = .{ .x = x, .y = y },
        };
        _ = abi.ImmSetCompositionWindow(himc, &comp);

        const cand = abi.CANDIDATEFORM{
            .dwIndex = 0,
            .dwStyle = abi.CFS_EXCLUDE,
            .ptCurrentPos = .{ .x = x, .y = y + h },
            .rcArea = .{ .left = x, .top = y, .right = x + w, .bottom = y + h },
        };
        _ = abi.ImmSetCandidateWindow(himc, &cand);
    }

    fn vtSetFullscreen(ptr: *anyopaque, fullscreen: bool) void {
        const self: *Win32Window = @ptrCast(@alignCast(ptr));
        self.setFullscreen(fullscreen);
    }

    fn vtIsFullscreen(ptr: *anyopaque) bool {
        const self: *Win32Window = @ptrCast(@alignCast(ptr));
        return self.fullscreen;
    }

    fn vtDeinit(ptr: *anyopaque) void {
        const self: *Win32Window = @ptrCast(@alignCast(ptr));
        self.deinit();
    }
};

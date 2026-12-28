const std = @import("std");
const types = @import("../../types.zig");
const events = @import("../../events.zig");
const Display = @import("../../display.zig").Display;
const Window = @import("../../window.zig").Window;

pub const abi = @import("abi.zig");
pub const keys = @import("keys.zig");
pub const Win32Window = @import("Win32Window.zig").Win32Window;

const OwnedClipEntry = struct {
    mime_type: []u8,
    data: []u8,
};

extern "user32" fn GetClipboardSequenceNumber() callconv(.winapi) abi.DWORD;

pub const Win32Display = struct {
    allocator: std.mem.Allocator,
    api: abi.OptionalApi,

    // Layer 3 native handles
    hinstance: abi.HINSTANCE,
    class_atom: abi.ATOM,
    class_name: [:0]u16,
    helper_class_atom: abi.ATOM,
    helper_class_name: [:0]u16,
    helper_hwnd: abi.HWND,

    // Layer 3 raw WndProc message filter
    on_raw_event: ?types.Win32RawEventHook = null,
    on_raw_event_ctx: ?*anyopaque = null,

    events: events.EventQueue,
    windows: std.ArrayListUnmanaged(*Win32Window) = .empty,
    next_window_id: types.WindowId = 1,

    idle_inhibit_count: usize = 0,
    last_modifiers: events.Modifiers = .{},
    clipboard_entries: []OwnedClipEntry = &.{},
    clipboard_seq: abi.DWORD = 0,
    has_owned_clipboard: bool = false,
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

    pub fn asDisplay(self: *Win32Display) Display {
        return .{
            .ptr = self,
            .vtable = &vtable,
        };
    }

    pub fn init(allocator: std.mem.Allocator, config: types.Win32Config) !*Win32Display {
        var api = abi.OptionalApi.load();
        errdefer api.unload();

        if (api.SetProcessDpiAwarenessContext) |setDpi| {
            _ = setDpi(abi.DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        }

        const hinstance = abi.GetModuleHandleW(null) orelse return error.Win32ModuleHandleFailed;

        var eq = try events.EventQueue.init(allocator, 64);
        errdefer eq.deinit();

        const self = try allocator.create(Win32Display);
        errdefer allocator.destroy(self);

        var name_buf: [64]u8 = undefined;
        const class_utf8 = std.fmt.bufPrint(&name_buf, "frame_win32_{x}", .{@intFromPtr(self)}) catch "frame_win32";
        const class_name = try abi.utf8ToUtf16Z(allocator, class_utf8);
        errdefer allocator.free(class_name);

        var helper_buf: [64]u8 = undefined;
        const helper_utf8 = std.fmt.bufPrint(&helper_buf, "frame_win32_helper_{x}", .{@intFromPtr(self)}) catch "frame_win32_helper";
        const helper_class_name = try abi.utf8ToUtf16Z(allocator, helper_utf8);
        errdefer allocator.free(helper_class_name);

        const wc = abi.WNDCLASSEXW{
            .style = abi.CS_HREDRAW | abi.CS_VREDRAW | abi.CS_OWNDC,
            .lpfnWndProc = wndProc,
            .hInstance = hinstance,
            .hCursor = abi.LoadCursorW(null, abi.IDC_ARROW),
            .hbrBackground = @ptrFromInt(abi.COLOR_WINDOW + 1),
            .lpszClassName = class_name.ptr,
        };
        const class_atom = abi.RegisterClassExW(&wc);
        if (class_atom == 0) return error.Win32RegisterClassFailed;
        errdefer _ = abi.UnregisterClassW(class_name.ptr, hinstance);

        const hwc = abi.WNDCLASSEXW{
            .lpfnWndProc = helperWndProc,
            .hInstance = hinstance,
            .lpszClassName = helper_class_name.ptr,
        };
        const helper_class_atom = abi.RegisterClassExW(&hwc);
        if (helper_class_atom == 0) return error.Win32RegisterClassFailed;
        errdefer _ = abi.UnregisterClassW(helper_class_name.ptr, hinstance);

        self.* = .{
            .allocator = allocator,
            .api = api,
            .hinstance = hinstance,
            .class_atom = class_atom,
            .class_name = class_name,
            .helper_class_atom = helper_class_atom,
            .helper_class_name = helper_class_name,
            .helper_hwnd = undefined,
            .on_raw_event = config.on_raw_event,
            .on_raw_event_ctx = config.on_raw_event_ctx,
            .events = eq,
            .last_modifiers = keys.queryModifiers(),
        };

        const helper_hwnd = abi.CreateWindowExW(
            0,
            helper_class_name.ptr,
            std.unicode.utf8ToUtf16LeStringLiteral(""),
            0,
            0,
            0,
            0,
            0,
            abi.HWND_MESSAGE,
            null,
            hinstance,
            self,
        ) orelse return error.Win32HelperWindowFailed;
        self.helper_hwnd = helper_hwnd;

        // Register raw mouse input so WM_INPUT delivers unaccelerated deltas.
        const rid = [_]abi.RAWINPUTDEVICE{.{
            .usUsagePage = abi.HID_USAGE_PAGE_GENERIC,
            .usUsage = abi.HID_USAGE_GENERIC_MOUSE,
            .dwFlags = abi.RIDEV_INPUTSINK,
            .hwndTarget = helper_hwnd,
        }};
        _ = abi.RegisterRawInputDevices(&rid, rid.len, @sizeOf(abi.RAWINPUTDEVICE));

        return self;
    }

    pub fn deinit(self: *Win32Display) void {
        while (self.windows.items.len > 0) {
            self.windows.items[self.windows.items.len - 1].deinit();
        }
        self.windows.deinit(self.allocator);

        if (self.idle_inhibit_count > 0) {
            _ = abi.SetThreadExecutionState(abi.ES_CONTINUOUS);
            self.idle_inhibit_count = 0;
        }

        const rid = [_]abi.RAWINPUTDEVICE{.{
            .usUsagePage = abi.HID_USAGE_PAGE_GENERIC,
            .usUsage = abi.HID_USAGE_GENERIC_MOUSE,
            .dwFlags = abi.RIDEV_REMOVE,
            .hwndTarget = null,
        }};
        _ = abi.RegisterRawInputDevices(&rid, rid.len, @sizeOf(abi.RAWINPUTDEVICE));

        self.freeOwnedClipboard();
        _ = abi.DestroyWindow(self.helper_hwnd);
        _ = abi.UnregisterClassW(self.helper_class_name.ptr, self.hinstance);
        _ = abi.UnregisterClassW(self.class_name.ptr, self.hinstance);
        self.allocator.free(self.helper_class_name);
        self.allocator.free(self.class_name);
        self.api.unload();
        self.events.deinit();
        self.allocator.destroy(self);
    }

    /// Installs or replaces the raw Win32 WndProc filter hook at runtime.
    pub fn setRawEventHook(
        self: *Win32Display,
        ctx: ?*anyopaque,
        hook: ?types.Win32RawEventHook,
    ) void {
        self.on_raw_event_ctx = ctx;
        self.on_raw_event = hook;
    }

    pub fn removeWindow(self: *Win32Display, win: *Win32Window) void {
        for (self.windows.items, 0..) |w, i| {
            if (w == win) {
                _ = self.windows.swapRemove(i);
                break;
            }
        }
    }

    pub fn updateIdleInhibit(self: *Win32Display, inhibited: bool) void {
        if (inhibited) {
            self.idle_inhibit_count += 1;
            if (self.idle_inhibit_count == 1) {
                _ = abi.SetThreadExecutionState(abi.ES_CONTINUOUS | abi.ES_DISPLAY_REQUIRED | abi.ES_SYSTEM_REQUIRED);
            }
        } else if (self.idle_inhibit_count > 0) {
            self.idle_inhibit_count -= 1;
            if (self.idle_inhibit_count == 0) {
                _ = abi.SetThreadExecutionState(abi.ES_CONTINUOUS);
            }
        }
    }

    pub fn queryDpiForWindow(self: *Win32Display, hwnd: abi.HWND) u32 {
        if (self.api.GetDpiForWindow) |getDpi| {
            const dpi = getDpi(hwnd);
            if (dpi > 0) return dpi;
        }
        return 96;
    }

    fn helperWndProc(hwnd: abi.HWND, msg: abi.UINT, wparam: abi.WPARAM, lparam: abi.LPARAM) callconv(.winapi) abi.LRESULT {
        if (msg == abi.WM_NCCREATE) {
            const cs: *const abi.CREATESTRUCTW = @ptrFromInt(@as(usize, @bitCast(lparam)));
            if (cs.lpCreateParams) |p| {
                _ = abi.SetWindowLongPtrW(hwnd, abi.GWLP_USERDATA, @intCast(@intFromPtr(p)));
            }
            return 1;
        }

        const raw_ptr = abi.GetWindowLongPtrW(hwnd, abi.GWLP_USERDATA);
        if (raw_ptr != 0) {
            const self: *Win32Display = @ptrFromInt(@as(usize, @bitCast(raw_ptr)));
            if (self.on_raw_event) |hook| {
                if (self.on_raw_event_ctx) |ctx| {
                    if (hook(ctx, hwnd, msg, wparam, lparam)) |res| return res;
                }
            }
            if (msg == abi.WM_INPUT) {
                self.handleRawInput(lparam);
                return 0;
            }
        }

        return abi.DefWindowProcW(hwnd, msg, wparam, lparam);
    }

    fn wndProc(hwnd: abi.HWND, msg: abi.UINT, wparam: abi.WPARAM, lparam: abi.LPARAM) callconv(.winapi) abi.LRESULT {
        if (msg == abi.WM_NCCREATE) {
            const cs: *const abi.CREATESTRUCTW = @ptrFromInt(@as(usize, @bitCast(lparam)));
            if (cs.lpCreateParams) |p| {
                const win: *Win32Window = @ptrCast(@alignCast(p));
                win.hwnd = hwnd;
                win.scale_factor = @as(f32, @floatFromInt(win.display.queryDpiForWindow(hwnd))) / 96.0;
                _ = abi.SetWindowLongPtrW(hwnd, abi.GWLP_USERDATA, @intCast(@intFromPtr(win)));
                if (win.display.api.EnableNonClientDpiScaling) |enableNc| {
                    _ = enableNc(hwnd);
                }
            }
            return abi.DefWindowProcW(hwnd, msg, wparam, lparam);
        }

        const raw_ptr = abi.GetWindowLongPtrW(hwnd, abi.GWLP_USERDATA);
        if (raw_ptr != 0) {
            const win: *Win32Window = @ptrFromInt(@as(usize, @bitCast(raw_ptr)));
            if (win.display.on_raw_event) |hook| {
                if (win.display.on_raw_event_ctx) |ctx| {
                    if (hook(ctx, hwnd, msg, wparam, lparam)) |res| return res;
                }
            }
            if (msg == abi.WM_INPUT) {
                win.display.handleRawInput(lparam);
                return 0;
            }
            if (win.handleMessage(msg, wparam, lparam)) |res| {
                return res;
            }
        }

        return abi.DefWindowProcW(hwnd, msg, wparam, lparam);
    }

    fn handleRawInput(self: *Win32Display, lparam: abi.LPARAM) void {
        const hraw: abi.HRAWINPUT = @ptrFromInt(@as(usize, @bitCast(lparam)));
        var buf: [@sizeOf(abi.RAWINPUT)]u8 align(@alignOf(abi.RAWINPUT)) = undefined;
        var size: abi.UINT = buf.len;
        const written = abi.GetRawInputData(
            hraw,
            abi.RID_INPUT,
            &buf,
            &size,
            @sizeOf(abi.RAWINPUTHEADER),
        );
        if (written == std.math.maxInt(abi.UINT) or written < @sizeOf(abi.RAWINPUTHEADER)) return;

        const raw: *const abi.RAWINPUT = @ptrCast(@alignCast(&buf));
        if (raw.header.dwType != abi.RIM_TYPEMOUSE) return;
        const mouse = raw.data.mouse;
        if ((mouse.usFlags & 0x01) == abi.MOUSE_MOVE_RELATIVE) {
            if (mouse.lLastX != 0 or mouse.lLastY != 0) {
                const dx: f64 = @floatFromInt(mouse.lLastX);
                const dy: f64 = @floatFromInt(mouse.lLastY);
                self.events.push(.{
                    .raw_pointer_delta = .{
                        .dx = dx,
                        .dy = dy,
                        .dx_unaccel = dx,
                        .dy_unaccel = dy,
                    },
                });
            }
        }
    }

    fn freeOwnedClipboard(self: *Win32Display) void {
        for (self.clipboard_entries) |e| {
            self.allocator.free(e.mime_type);
            self.allocator.free(e.data);
        }
        if (self.clipboard_entries.len > 0) self.allocator.free(self.clipboard_entries);
        self.clipboard_entries = &.{};
        self.has_owned_clipboard = false;
    }

    fn isTextMime(mime: []const u8) bool {
        return std.mem.eql(u8, mime, "text/plain;charset=utf-8") or
            std.mem.eql(u8, mime, "text/plain") or
            std.mem.eql(u8, mime, "UTF8_STRING");
    }

    fn vtCreateWindow(ptr: *anyopaque, config: types.WindowConfig) anyerror!Window {
        const self: *Win32Display = @ptrCast(@alignCast(ptr));
        const wid = self.next_window_id;
        self.next_window_id += 1;

        const win = try Win32Window.init(self, wid, config);
        errdefer win.deinit();

        try self.windows.append(self.allocator, win);
        return win.asWindow();
    }

    fn vtCreatePopup(ptr: *anyopaque, config: types.PopupConfig) anyerror!Window {
        const self: *Win32Display = @ptrCast(@alignCast(ptr));
        const wid = self.next_window_id;
        self.next_window_id += 1;

        const win = try Win32Window.initPopup(self, wid, config);
        errdefer win.deinit();

        try self.windows.append(self.allocator, win);
        return win.asWindow();
    }

    fn vtNextEvent(ptr: *anyopaque) anyerror!?events.Event {
        const self: *Win32Display = @ptrCast(@alignCast(ptr));
        while (true) {
            if (self.events.pop()) |ev| return ev;
            if (self.closed) return null;

            var msg: abi.MSG = .{};
            const ret = abi.GetMessageW(&msg, null, 0, 0);
            if (ret <= 0) {
                self.closed = true;
                return null;
            }
            _ = abi.TranslateMessage(&msg);
            _ = abi.DispatchMessageW(&msg);
        }
    }

    fn vtPollEvent(ptr: *anyopaque) ?events.Event {
        const self: *Win32Display = @ptrCast(@alignCast(ptr));
        return self.events.pop();
    }

    fn vtFd(_: *anyopaque) std.posix.fd_t {
        return abi.INVALID_HANDLE_VALUE;
    }

    fn vtDispatch(ptr: *anyopaque) anyerror!usize {
        const self: *Win32Display = @ptrCast(@alignCast(ptr));
        var count: usize = 0;
        var msg: abi.MSG = .{};
        while (abi.PeekMessageW(&msg, null, 0, 0, abi.PM_REMOVE) != 0) {
            if (msg.message == abi.WM_QUIT) {
                self.closed = true;
                break;
            }
            _ = abi.TranslateMessage(&msg);
            _ = abi.DispatchMessageW(&msg);
            count += 1;
        }
        return count;
    }

    fn vtFlush(_: *anyopaque) anyerror!void {
        _ = abi.GdiFlush();
    }

    fn vtPreparePoll(ptr: *anyopaque) anyerror!bool {
        const self: *Win32Display = @ptrCast(@alignCast(ptr));
        if (!self.events.isEmpty()) return false;
        var msg: abi.MSG = .{};
        if (abi.PeekMessageW(&msg, null, 0, 0, abi.PM_NOREMOVE) != 0) return false;
        return true;
    }

    fn vtFinishPoll(ptr: *anyopaque, readable: bool) anyerror!usize {
        if (!readable) return 0;
        return vtDispatch(ptr);
    }

    fn vtSetClipboardEntries(ptr: *anyopaque, target: types.ClipboardTarget, entries: []const types.ClipboardEntry) anyerror!void {
        const self: *Win32Display = @ptrCast(@alignCast(ptr));
        if (target == .primary) return;

        if (abi.OpenClipboard(self.helper_hwnd) == 0) return error.ClipboardOpenFailed;
        defer _ = abi.CloseClipboard();

        if (abi.EmptyClipboard() == 0) return error.ClipboardEmptyFailed;

        var wrote_unicode_text = false;
        for (entries) |entry| {
            // Set standard CF_UNICODETEXT for native Windows interop on text MIMEs.
            if (!wrote_unicode_text and isTextMime(entry.mime_type)) {
                const wtext = try abi.utf8ToUtf16Z(self.allocator, entry.data);
                defer self.allocator.free(wtext);

                const byte_len = (wtext.len + 1) * @sizeOf(u16);
                const hmem = abi.GlobalAlloc(abi.GMEM_MOVEABLE, byte_len) orelse return error.OutOfMemory;
                const dst = abi.GlobalLock(hmem) orelse {
                    _ = abi.GlobalFree(hmem);
                    return error.ClipboardLockFailed;
                };
                const dst_bytes: [*]u8 = @ptrCast(dst);
                const src_bytes: [*]const u8 = @ptrCast(wtext.ptr);
                @memcpy(dst_bytes[0..byte_len], src_bytes[0..byte_len]);
                _ = abi.GlobalUnlock(hmem);

                if (abi.SetClipboardData(abi.CF_UNICODETEXT, hmem) == null) {
                    _ = abi.GlobalFree(hmem);
                    return error.ClipboardSetFailed;
                }
                wrote_unicode_text = true;
            }

            // Register exact MIME format for lossless multi-MIME round-trips.
            const wmime = try abi.utf8ToUtf16Z(self.allocator, entry.mime_type);
            defer self.allocator.free(wmime);
            const fmt = abi.RegisterClipboardFormatW(wmime.ptr);
            if (fmt != 0) {
                const alloc_len = @max(entry.data.len, 1);
                const hmem = abi.GlobalAlloc(abi.GMEM_MOVEABLE, alloc_len) orelse return error.OutOfMemory;
                const dst = abi.GlobalLock(hmem) orelse {
                    _ = abi.GlobalFree(hmem);
                    return error.ClipboardLockFailed;
                };
                const dst_bytes: [*]u8 = @ptrCast(dst);
                if (entry.data.len > 0) {
                    @memcpy(dst_bytes[0..entry.data.len], entry.data);
                } else {
                    dst_bytes[0] = 0;
                }
                _ = abi.GlobalUnlock(hmem);

                if (abi.SetClipboardData(fmt, hmem) == null) {
                    _ = abi.GlobalFree(hmem);
                }
            }
        }

        // Cache exact lengths/payloads keyed by clipboard sequence number so
        // GlobalAlloc size rounding never adds trailing bytes on round-trip.
        self.freeOwnedClipboard();
        const owned = try self.allocator.alloc(OwnedClipEntry, entries.len);
        var built: usize = 0;
        errdefer {
            for (owned[0..built]) |e| {
                self.allocator.free(e.mime_type);
                self.allocator.free(e.data);
            }
            self.allocator.free(owned);
        }
        for (entries, 0..) |entry, i| {
            const m = try self.allocator.dupe(u8, entry.mime_type);
            errdefer self.allocator.free(m);
            const d = try self.allocator.dupe(u8, entry.data);
            owned[i] = .{ .mime_type = m, .data = d };
            built += 1;
        }
        self.clipboard_entries = owned;
        self.clipboard_seq = GetClipboardSequenceNumber();
        self.has_owned_clipboard = true;
    }

    fn vtGetClipboardData(ptr: *anyopaque, target: types.ClipboardTarget, mime_type: [:0]const u8, allocator: std.mem.Allocator) anyerror!?[]u8 {
        const self: *Win32Display = @ptrCast(@alignCast(ptr));
        if (target == .primary) return null;

        // Fast exact-length path if we still own the current clipboard generation.
        if (self.has_owned_clipboard and GetClipboardSequenceNumber() == self.clipboard_seq) {
            for (self.clipboard_entries) |e| {
                if (std.mem.eql(u8, e.mime_type, mime_type)) {
                    return try allocator.dupe(u8, e.data);
                }
            }
            if (isTextMime(mime_type)) {
                for (self.clipboard_entries) |e| {
                    if (isTextMime(e.mime_type)) {
                        return try allocator.dupe(u8, e.data);
                    }
                }
            }
        }

        if (abi.OpenClipboard(self.helper_hwnd) == 0) return null;
        defer _ = abi.CloseClipboard();

        if (isTextMime(mime_type)) {
            if (abi.GetClipboardData(abi.CF_UNICODETEXT)) |hmem| {
                const locked = abi.GlobalLock(hmem) orelse return null;
                defer _ = abi.GlobalUnlock(hmem);
                const byte_size = abi.GlobalSize(hmem);
                const max_units = byte_size / @sizeOf(u16);
                const wptr: [*]const u16 = @ptrCast(@alignCast(locked));
                const slice = wptr[0..max_units];
                const end = std.mem.indexOfScalar(u16, slice, 0) orelse slice.len;
                return try abi.utf16ToUtf8(allocator, slice[0..end]);
            }
        }

        const wmime = try abi.utf8ToUtf16Z(allocator, mime_type);
        defer allocator.free(wmime);
        const fmt = abi.RegisterClipboardFormatW(wmime.ptr);
        if (fmt == 0) return null;

        const hmem = abi.GetClipboardData(fmt) orelse return null;
        const locked = abi.GlobalLock(hmem) orelse return null;
        defer _ = abi.GlobalUnlock(hmem);
        const byte_size = abi.GlobalSize(hmem);
        const src: [*]const u8 = @ptrCast(locked);
        return try allocator.dupe(u8, src[0..byte_size]);
    }

    fn vtGetClipboardMimeTypes(ptr: *anyopaque, target: types.ClipboardTarget, allocator: std.mem.Allocator) anyerror![][]u8 {
        const self: *Win32Display = @ptrCast(@alignCast(ptr));
        if (target == .primary) return try allocator.alloc([]u8, 0);

        if (abi.OpenClipboard(self.helper_hwnd) == 0) return try allocator.alloc([]u8, 0);
        defer _ = abi.CloseClipboard();

        var list: std.ArrayListUnmanaged([]u8) = .empty;
        errdefer {
            for (list.items) |s| allocator.free(s);
            list.deinit(allocator);
        }

        var fmt: abi.UINT = 0;
        var name_wbuf: [256]u16 = undefined;
        while (true) {
            fmt = abi.EnumClipboardFormats(fmt);
            if (fmt == 0) break;

            if (fmt == abi.CF_UNICODETEXT) {
                try appendUniqueMime(allocator, &list, "text/plain;charset=utf-8");
                continue;
            }

            const n = abi.GetClipboardFormatNameW(fmt, &name_wbuf, name_wbuf.len);
            if (n > 0) {
                const name = abi.utf16ToUtf8(allocator, name_wbuf[0..@intCast(n)]) catch continue;
                var exists = false;
                for (list.items) |existing| {
                    if (std.mem.eql(u8, existing, name)) {
                        exists = true;
                        break;
                    }
                }
                if (exists) {
                    allocator.free(name);
                } else {
                    try list.append(allocator, name);
                }
            }
        }

        return try list.toOwnedSlice(allocator);
    }

    fn appendUniqueMime(allocator: std.mem.Allocator, list: *std.ArrayListUnmanaged([]u8), mime: []const u8) !void {
        for (list.items) |existing| {
            if (std.mem.eql(u8, existing, mime)) return;
        }
        try list.append(allocator, try allocator.dupe(u8, mime));
    }

    fn vtDeinit(ptr: *anyopaque) void {
        const self: *Win32Display = @ptrCast(@alignCast(ptr));
        self.deinit();
    }
};

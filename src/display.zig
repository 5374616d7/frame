const std = @import("std");
const builtin = @import("builtin");
const types = @import("types.zig");
const events = @import("events.zig");
const Window = @import("window.zig").Window;

const is_windows = builtin.os.tag == .windows;
const WaylandDisplay = if (!is_windows) @import("platform/wayland/WaylandDisplay.zig").WaylandDisplay else void;
const X11Display = if (!is_windows) @import("platform/x11/X11Display.zig").X11Display else void;
const Win32Display = if (is_windows) @import("platform/win32/Win32Display.zig").Win32Display else void;

/// Value-type display connection handle backed by a minimal backend VTable.
///
/// Use Layer 1 (`init`, `createWindow`, `nextEvent`), Layer 2 (`fd`, `dispatch`,
/// `flush`, `pollEvent`), or Layer 3 (`as(WaylandDisplay)` / `as(X11Display)` / `as(Win32Display)`).
pub const Display = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    /// Minimal backend VTable covering only the cross-platform common denominator.
    pub const VTable = struct {
        createWindow: *const fn (ptr: *anyopaque, config: types.WindowConfig) anyerror!Window,
        createPopup: *const fn (ptr: *anyopaque, config: types.PopupConfig) anyerror!Window,
        nextEvent: *const fn (ptr: *anyopaque) anyerror!?events.Event,
        pollEvent: *const fn (ptr: *anyopaque) ?events.Event,
        fd: *const fn (ptr: *anyopaque) std.posix.fd_t,
        dispatch: *const fn (ptr: *anyopaque) anyerror!usize,
        flush: *const fn (ptr: *anyopaque) anyerror!void,
        preparePoll: *const fn (ptr: *anyopaque) anyerror!bool,
        finishPoll: *const fn (ptr: *anyopaque, readable: bool) anyerror!usize,
        setClipboardEntries: *const fn (ptr: *anyopaque, target: types.ClipboardTarget, entries: []const types.ClipboardEntry) anyerror!void,
        getClipboardData: *const fn (ptr: *anyopaque, target: types.ClipboardTarget, mime_type: [:0]const u8, allocator: std.mem.Allocator) anyerror!?[]u8,
        getClipboardMimeTypes: *const fn (ptr: *anyopaque, target: types.ClipboardTarget, allocator: std.mem.Allocator) anyerror![][]u8,
        deinit: *const fn (ptr: *anyopaque) void,
    };

    /// Connects to the display server specified by `config.backend`.
    pub fn init(allocator: std.mem.Allocator, config: types.DisplayConfig) !Display {
        if (comptime is_windows) {
            return switch (config.backend) {
                .auto, .win32 => (try Win32Display.init(allocator, config.win32)).asDisplay(),
                .wayland, .x11 => error.UnsupportedBackend,
            };
        } else {
            const io = config.io orelse std.Io.Threaded.global_single_threaded.io();
            return switch (config.backend) {
                .wayland => (try WaylandDisplay.init(allocator, io, config.wayland)).asDisplay(),
                .x11 => (try X11Display.init(allocator, config.x11)).asDisplay(),
                .win32 => error.UnsupportedBackend,
                .auto => {
                    if (WaylandDisplay.init(allocator, io, config.wayland)) |wl_disp| {
                        return wl_disp.asDisplay();
                    } else |_| {
                        return (try X11Display.init(allocator, config.x11)).asDisplay();
                    }
                },
            };
        }
    }

    /// Closes the display connection and destroys any remaining windows.
    pub fn deinit(self: Display) void {
        self.vtable.deinit(self.ptr);
    }

    /// Creates a new window with the given configuration.
    pub fn createWindow(self: Display, config: types.WindowConfig) !Window {
        return self.vtable.createWindow(self.ptr, config);
    }

    /// Creates a popup surface anchored relative to `config.parent`.
    pub fn createPopup(self: Display, config: types.PopupConfig) !Window {
        return self.vtable.createPopup(self.ptr, config);
    }

    /// Blocks until the next event is available, or returns `null` if the display closed.
    pub fn nextEvent(self: Display) !?events.Event {
        return self.vtable.nextEvent(self.ptr);
    }

    /// Pops a queued event without reading from or blocking on the display socket.
    pub fn pollEvent(self: Display) ?events.Event {
        return self.vtable.pollEvent(self.ptr);
    }

    /// Returns the pollable display file descriptor for external `poll`/`epoll`/`io_uring` loops.
    pub fn fd(self: Display) std.posix.fd_t {
        return self.vtable.fd(self.ptr);
    }

    /// Reads and dispatches pending protocol events without blocking.
    pub fn dispatch(self: Display) !usize {
        return self.vtable.dispatch(self.ptr);
    }

    /// Flushes buffered outgoing requests to the display server.
    pub fn flush(self: Display) !void {
        return self.vtable.flush(self.ptr);
    }

    /// Prepares the display for an external `poll`/`epoll`/`io_uring` wait on `fd()`.
    ///
    /// Returns `true` if the caller should sleep on `fd()` and then call `finishPoll(readable)`.
    /// Returns `false` if events are already queued in `pollEvent()` (no poll wait needed).
    pub fn preparePoll(self: Display) !bool {
        return self.vtable.preparePoll(self.ptr);
    }

    /// Completes a poll cycle started by `preparePoll()`.
    ///
    /// Pass `readable = true` when `fd()` signaled `POLLIN`, or `false` on timeout/interrupt
    /// (which safely cancels the Wayland read lock).
    pub fn finishPoll(self: Display, readable: bool) !usize {
        return self.vtable.finishPoll(self.ptr, readable);
    }

    /// Advertises one or more MIME-typed payloads on the clipboard or primary selection.
    pub fn setClipboardEntries(self: Display, target: types.ClipboardTarget, entries: []const types.ClipboardEntry) !void {
        return self.vtable.setClipboardEntries(self.ptr, target, entries);
    }

    /// Sets clipboard or primary-selection contents for a single MIME type.
    pub fn setClipboardData(self: Display, target: types.ClipboardTarget, mime_type: [:0]const u8, data: []const u8) !void {
        const entries = [_]types.ClipboardEntry{.{ .mime_type = mime_type, .data = data }};
        return self.setClipboardEntries(target, &entries);
    }

    /// Reads clipboard or primary-selection contents for a specific MIME type.
    /// Caller owns the returned slice if non-null.
    pub fn getClipboardData(self: Display, target: types.ClipboardTarget, mime_type: [:0]const u8, allocator: std.mem.Allocator) !?[]u8 {
        return self.vtable.getClipboardData(self.ptr, target, mime_type, allocator);
    }

    /// Lists MIME types currently offered by the clipboard or primary selection owner.
    /// Caller owns each string and the outer slice.
    pub fn getClipboardMimeTypes(self: Display, target: types.ClipboardTarget, allocator: std.mem.Allocator) ![][]u8 {
        return self.vtable.getClipboardMimeTypes(self.ptr, target, allocator);
    }

    /// Convenience helper: sets UTF-8 text on the clipboard or primary selection.
    pub fn setClipboardText(self: Display, target: types.ClipboardTarget, text: []const u8) !void {
        return self.setClipboardData(target, "text/plain;charset=utf-8", text);
    }

    /// Convenience helper: reads UTF-8 text from the clipboard or primary selection.
    pub fn getClipboardText(self: Display, target: types.ClipboardTarget, allocator: std.mem.Allocator) !?[]u8 {
        if (try self.getClipboardData(target, "text/plain;charset=utf-8", allocator)) |d| return d;
        if (try self.getClipboardData(target, "UTF8_STRING", allocator)) |d| return d;
        return self.getClipboardData(target, "text/plain", allocator);
    }

    /// Layer 3 zero-cost typed downcast to a concrete backend display (e.g. `WaylandDisplay`, `X11Display`).
    pub fn as(self: Display, comptime T: type) ?*T {
        if (self.vtable != &T.vtable) return null;
        return @ptrCast(@alignCast(self.ptr));
    }
};

const std = @import("std");
const types = @import("types.zig");

pub const WindowId = types.WindowId;

pub const KeyState = enum {
    pressed,
    released,
    repeat,
};

pub const ButtonState = enum {
    pressed,
    released,
};

pub const MouseButton = enum(u32) {
    left = 0x110,
    right = 0x111,
    middle = 0x112,
    side = 0x113,
    extra = 0x114,
    _,
};

pub const Modifiers = packed struct(u8) {
    shift: bool = false,
    ctrl: bool = false,
    alt: bool = false,
    super: bool = false,
    caps_lock: bool = false,
    num_lock: bool = false,
    _pad: u2 = 0,
};

pub const KeyEvent = struct {
    window_id: WindowId,
    scancode: u32,
    keysym: u32,
    state: KeyState,
    modifiers: Modifiers = .{},
    utf8_len: u8 = 0,
    utf8_buf: [16]u8 = @splat(0),

    pub fn utf8(self: *const KeyEvent) []const u8 {
        return self.utf8_buf[0..self.utf8_len];
    }
};

pub const ResizedEvent = struct {
    window_id: WindowId,
    width: u32,
    height: u32,
    physical_width: u32,
    physical_height: u32,
    scale_factor: f32,
};

pub const FocusChangedEvent = struct {
    window_id: WindowId,
    focused: bool,
};

pub const PointerMotionEvent = struct {
    window_id: WindowId,
    x: f64,
    y: f64,
};

pub const RawPointerDeltaEvent = struct {
    dx: f64,
    dy: f64,
    dx_unaccel: f64,
    dy_unaccel: f64,
};

pub const PointerButtonEvent = struct {
    window_id: WindowId,
    button: MouseButton,
    state: ButtonState,
    x: f64,
    y: f64,
};

pub const PointerScrollEvent = struct {
    window_id: WindowId,
    dx: f64,
    dy: f64,
};

pub const PointerEnterEvent = struct {
    window_id: WindowId,
    x: f64,
    y: f64,
};

pub const ImePreeditEvent = struct {
    window_id: WindowId,
    text_len: u16,
    text_buf: [256]u8 = @splat(0),
    cursor_begin: i32,
    cursor_end: i32,

    pub fn text(self: *const ImePreeditEvent) []const u8 {
        return self.text_buf[0..self.text_len];
    }
};

pub const ImeCommitEvent = struct {
    window_id: WindowId,
    text_len: u16,
    text_buf: [256]u8 = @splat(0),

    pub fn text(self: *const ImeCommitEvent) []const u8 {
        return self.text_buf[0..self.text_len];
    }
};

pub const Event = union(enum) {
    close_requested: WindowId,
    resized: ResizedEvent,
    redraw_requested: WindowId,
    focus_changed: FocusChangedEvent,
    key: KeyEvent,
    pointer_motion: PointerMotionEvent,
    raw_pointer_delta: RawPointerDeltaEvent,
    pointer_button: PointerButtonEvent,
    pointer_scroll: PointerScrollEvent,
    pointer_enter: PointerEnterEvent,
    pointer_leave: WindowId,
    ime_preedit: ImePreeditEvent,
    ime_commit: ImeCommitEvent,
};

pub fn copyTextToBuf(comptime N: usize, dst: *[N]u8, src: []const u8) u16 {
    const len: usize = @min(src.len, N);
    @memcpy(dst[0..len], src[0..len]);
    return @intCast(len);
}

/// Fixed-capacity ring buffer for queued events with dynamic growth fallback.
pub const EventQueue = struct {
    allocator: std.mem.Allocator,
    buf: []Event,
    head: usize = 0,
    count: usize = 0,

    pub fn init(allocator: std.mem.Allocator, initial_capacity: usize) !EventQueue {
        const cap = @max(initial_capacity, 16);
        const buf = try allocator.alloc(Event, cap);
        return .{
            .allocator = allocator,
            .buf = buf,
        };
    }

    pub fn deinit(self: *EventQueue) void {
        self.allocator.free(self.buf);
        self.* = undefined;
    }

    pub fn push(self: *EventQueue, ev: Event) void {
        if (self.count == self.buf.len) {
            self.grow() catch return;
        }
        const tail = (self.head + self.count) % self.buf.len;
        self.buf[tail] = ev;
        self.count += 1;
    }

    pub fn pop(self: *EventQueue) ?Event {
        if (self.count == 0) return null;
        const ev = self.buf[self.head];
        self.head = (self.head + 1) % self.buf.len;
        self.count -= 1;
        return ev;
    }

    pub fn isEmpty(self: *const EventQueue) bool {
        return self.count == 0;
    }

    fn grow(self: *EventQueue) !void {
        const new_cap = self.buf.len * 2;
        const new_buf = try self.allocator.alloc(Event, new_cap);
        const first_len = @min(self.count, self.buf.len - self.head);
        @memcpy(new_buf[0..first_len], self.buf[self.head .. self.head + first_len]);
        const rest = self.count - first_len;
        if (rest > 0) {
            @memcpy(new_buf[first_len .. first_len + rest], self.buf[0..rest]);
        }
        self.allocator.free(self.buf);
        self.buf = new_buf;
        self.head = 0;
    }
};

test "EventQueue push, pop, wraparound and grow" {
    var q = try EventQueue.init(std.testing.allocator, 4);
    defer q.deinit();

    var i: u64 = 0;
    while (i < 10) : (i += 1) {
        q.push(.{ .close_requested = i });
    }
    try std.testing.expectEqual(@as(usize, 10), q.count);

    i = 0;
    while (i < 5) : (i += 1) {
        const ev = q.pop().?;
        try std.testing.expectEqual(i, ev.close_requested);
    }

    i = 10;
    while (i < 20) : (i += 1) {
        q.push(.{ .redraw_requested = i });
    }

    var expected: u64 = 5;
    while (q.pop()) |ev| {
        switch (ev) {
            .close_requested => |id| try std.testing.expectEqual(expected, id),
            .redraw_requested => |id| try std.testing.expectEqual(expected, id),
            else => unreachable,
        }
        expected += 1;
    }
    try std.testing.expectEqual(@as(u64, 20), expected);
    try std.testing.expect(q.isEmpty());
}

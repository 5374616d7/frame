const std = @import("std");
const types = @import("types.zig");

pub const WindowId = types.WindowId;

/// Keyboard key transition state.
pub const KeyState = enum {
    pressed,
    released,
    repeat,
};

/// Pointer / tablet button transition state.
pub const ButtonState = enum {
    pressed,
    released,
};

/// Touchpad gesture lifecycle phase.
pub const GesturePhase = enum {
    begin,
    update,
    end,
    cancelled,
};

/// Pointer button code (Linux input event codes).
pub const MouseButton = enum(u32) {
    left = 0x110,
    right = 0x111,
    middle = 0x112,
    side = 0x113,
    extra = 0x114,
    _,
};

/// Logical keyboard key translated from the XKB keysym.
pub const Key = enum(u16) {
    unknown = 0,

    // Letters
    a,
    b,
    c,
    d,
    e,
    f,
    g,
    h,
    i,
    j,
    k,
    l,
    m,
    n,
    o,
    p,
    q,
    r,
    s,
    t,
    u,
    v,
    w,
    x,
    y,
    z,

    // Digits
    digit_0,
    digit_1,
    digit_2,
    digit_3,
    digit_4,
    digit_5,
    digit_6,
    digit_7,
    digit_8,
    digit_9,

    // Function keys
    f1,
    f2,
    f3,
    f4,
    f5,
    f6,
    f7,
    f8,
    f9,
    f10,
    f11,
    f12,

    // Navigation & editing
    escape,
    enter,
    tab,
    backspace,
    space,
    insert,
    delete,
    home,
    end,
    page_up,
    page_down,
    up,
    down,
    left,
    right,

    // Modifiers & locks
    left_shift,
    right_shift,
    left_ctrl,
    right_ctrl,
    left_alt,
    right_alt,
    left_super,
    right_super,
    caps_lock,
    num_lock,
    scroll_lock,

    // Punctuation
    minus,
    equal,
    left_bracket,
    right_bracket,
    backslash,
    semicolon,
    apostrophe,
    grave,
    comma,
    period,
    slash,

    // Numpad
    kp_0,
    kp_1,
    kp_2,
    kp_3,
    kp_4,
    kp_5,
    kp_6,
    kp_7,
    kp_8,
    kp_9,
    kp_enter,
    kp_plus,
    kp_minus,
    kp_multiply,
    kp_divide,
    kp_decimal,

    pub fn fromKeysym(sym: u32) Key {
        if (sym >= 'a' and sym <= 'z') {
            return @fromBackingInt(@intCast(@backingInt(Key.a) + (sym - 'a')));
        }
        if (sym >= 'A' and sym <= 'Z') {
            return @fromBackingInt(@intCast(@backingInt(Key.a) + (sym - 'A')));
        }
        if (sym >= '0' and sym <= '9') {
            return @fromBackingInt(@intCast(@backingInt(Key.digit_0) + (sym - '0')));
        }
        if (sym >= 0xffbe and sym <= 0xffc9) {
            return @fromBackingInt(@intCast(@backingInt(Key.f1) + (sym - 0xffbe)));
        }
        if (sym >= 0xffb0 and sym <= 0xffb9) {
            return @fromBackingInt(@intCast(@backingInt(Key.kp_0) + (sym - 0xffb0)));
        }
        return switch (sym) {
            0xff1b => .escape,
            0xff0d => .enter,
            0xff09 => .tab,
            0xff08 => .backspace,
            0x0020 => .space,
            0xff63 => .insert,
            0xffff => .delete,
            0xff50 => .home,
            0xff57 => .end,
            0xff55 => .page_up,
            0xff56 => .page_down,
            0xff51 => .left,
            0xff52 => .up,
            0xff53 => .right,
            0xff54 => .down,
            0xffe1 => .left_shift,
            0xffe2 => .right_shift,
            0xffe3 => .left_ctrl,
            0xffe4 => .right_ctrl,
            0xffe9 => .left_alt,
            0xffea, 0xfe03 => .right_alt,
            0xffeb => .left_super,
            0xffec => .right_super,
            0xffe5 => .caps_lock,
            0xff7f => .num_lock,
            0xff14 => .scroll_lock,
            '-' => .minus,
            '=' => .equal,
            '[' => .left_bracket,
            ']' => .right_bracket,
            '\\' => .backslash,
            ';' => .semicolon,
            '\'' => .apostrophe,
            '`' => .grave,
            ',' => .comma,
            '.' => .period,
            '/' => .slash,
            0xff8d => .kp_enter,
            0xffab => .kp_plus,
            0xffad => .kp_minus,
            0xffaa => .kp_multiply,
            0xffaf => .kp_divide,
            0xffae => .kp_decimal,
            else => .unknown,
        };
    }
};

/// Active keyboard modifier state.
pub const Modifiers = packed struct(u8) {
    shift: bool = false,
    ctrl: bool = false,
    alt: bool = false,
    super: bool = false,
    caps_lock: bool = false,
    num_lock: bool = false,
    _pad: u2 = 0,
};

/// Keyboard key event with translated `Key`, XKB keysym, and UTF-8 text.
pub const KeyEvent = struct {
    window_id: WindowId,
    /// Hardware scancode (evdev keycode on Wayland, X11 keycode on X11).
    scancode: u32,
    /// Translated XKB keysym.
    keysym: u32,
    /// Layout-aware translated key enum.
    key: Key = .unknown,
    state: KeyState,
    modifiers: Modifiers = .{},
    utf8_len: u8 = 0,
    utf8_buf: [8]u8 = @splat(0),

    /// Returns the UTF-8 text produced by this key press, if any.
    pub fn utf8(self: *const KeyEvent) []const u8 {
        return self.utf8_buf[0..self.utf8_len];
    }
};

/// Standalone keyboard modifier change event.
pub const ModifiersChangedEvent = struct {
    window_id: WindowId,
    modifiers: Modifiers,
};

/// Window size/scale update event.
pub const ResizedEvent = struct {
    window_id: WindowId,
    width: u32,
    height: u32,
    physical_width: u32,
    physical_height: u32,
    scale_factor: f32,
};

/// Window scale factor change event (`wp_fractional_scale_v1` / `preferred_buffer_scale`).
pub const ScaleFactorChangedEvent = struct {
    window_id: WindowId,
    scale_factor: f32,
    physical_width: u32,
    physical_height: u32,
};

/// Window position change event (X11 only; Wayland does not expose global coordinates).
pub const WindowMovedEvent = struct {
    window_id: WindowId,
    x: i32,
    y: i32,
};

/// Window maximized/fullscreen/minimized/activated state update.
pub const WindowStateChangedEvent = struct {
    window_id: WindowId,
    maximized: bool = false,
    fullscreen: bool = false,
    minimized: bool = false,
    activated: bool = false,
};

/// Window per-edge tiling state change event (`xdg_toplevel` configure states).
pub const TiledEvent = struct {
    window_id: WindowId,
    edges: types.TiledEdges,
};

/// Keyboard focus gain/loss event.
pub const FocusChangedEvent = struct {
    window_id: WindowId,
    focused: bool,
};

/// Sub-pixel logical pointer motion event.
pub const PointerMotionEvent = struct {
    window_id: WindowId,
    x: f64,
    y: f64,
};

/// Unaccelerated relative pointer motion (`zwp_relative_pointer_v1` / XInput2 `XI_RawMotion`).
pub const RawPointerDeltaEvent = struct {
    dx: f64,
    dy: f64,
    dx_unaccel: f64,
    dy_unaccel: f64,
};

/// Pointer button press/release event.
pub const PointerButtonEvent = struct {
    window_id: WindowId,
    button: MouseButton,
    state: ButtonState,
    x: f64,
    y: f64,
};

/// Pointer scroll/axis event.
pub const PointerScrollEvent = struct {
    window_id: WindowId,
    dx: f64,
    dy: f64,
};

/// Pointer entered window surface.
pub const PointerEnterEvent = struct {
    window_id: WindowId,
    x: f64,
    y: f64,
};

/// Touch contact down/up/motion event.
pub const TouchEvent = struct {
    window_id: WindowId,
    id: i32,
    x: f64,
    y: f64,
};

/// Touchpad pinch gesture event.
pub const GesturePinchEvent = struct {
    window_id: WindowId,
    phase: GesturePhase,
    fingers: u32,
    dx: f32,
    dy: f32,
    scale: f32,
    rotation: f32,
};

/// Touchpad swipe gesture event.
pub const GestureSwipeEvent = struct {
    window_id: WindowId,
    phase: GesturePhase,
    fingers: u32,
    dx: f32,
    dy: f32,
};

/// Stylus/tablet proximity event.
pub const TabletProximityEvent = struct {
    window_id: WindowId,
    in_proximity: bool,
};

/// Stylus/tablet motion event.
pub const TabletMotionEvent = struct {
    window_id: WindowId,
    x: f64,
    y: f64,
    pressure: f32,
    tilt_x: f32,
    tilt_y: f32,
};

/// Stylus/tablet button event.
pub const TabletButtonEvent = struct {
    window_id: WindowId,
    button: u32,
    state: ButtonState,
};

/// Drag-and-drop hover position event.
pub const DropHoveredEvent = struct {
    window_id: WindowId,
    x: f64,
    y: f64,
};

/// Drag-and-drop file/URI drop event.
/// `path` is backed by the display's scratch buffer and valid until the next event cycle.
pub const DroppedFileEvent = struct {
    window_id: WindowId,
    path: []const u8,
};

/// IME composition preedit string update.
/// `text` is backed by the display's scratch buffer and valid until the next event cycle.
pub const ImePreeditEvent = struct {
    window_id: WindowId,
    text: []const u8,
    cursor_begin: i32,
    cursor_end: i32,
};

/// IME committed text event.
/// `text` is backed by the display's scratch buffer and valid until the next event cycle.
pub const ImeCommitEvent = struct {
    window_id: WindowId,
    text: []const u8,
};

/// Unified window and input event stream.
pub const Event = union(enum) {
    close_requested: WindowId,
    resized: ResizedEvent,
    scale_factor_changed: ScaleFactorChangedEvent,
    window_moved: WindowMovedEvent,
    window_state_changed: WindowStateChangedEvent,
    tiled: TiledEvent,
    redraw_requested: WindowId,
    focus_changed: FocusChangedEvent,
    key: KeyEvent,
    modifiers_changed: ModifiersChangedEvent,
    pointer_motion: PointerMotionEvent,
    raw_pointer_delta: RawPointerDeltaEvent,
    pointer_button: PointerButtonEvent,
    pointer_scroll: PointerScrollEvent,
    pointer_enter: PointerEnterEvent,
    pointer_leave: WindowId,
    touch_down: TouchEvent,
    touch_up: TouchEvent,
    touch_motion: TouchEvent,
    touch_cancel: WindowId,
    gesture_pinch: GesturePinchEvent,
    gesture_swipe: GestureSwipeEvent,
    tablet_proximity: TabletProximityEvent,
    tablet_motion: TabletMotionEvent,
    tablet_button: TabletButtonEvent,
    drop_hovered: DropHoveredEvent,
    drop_left: WindowId,
    dropped_file: DroppedFileEvent,
    ime_preedit: ImePreeditEvent,
    ime_commit: ImeCommitEvent,

    pub fn format(
        self: @This(),
        writer: *std.Io.Writer,
    ) std.Io.Writer.Error!void {
        switch (self) {
            .close_requested => |id| try writer.print("Event.close_requested(win={d})", .{id}),
            .resized => |r| try writer.print("Event.resized(win={d}, {d}x{d}, phys={d}x{d}, scale={d:.2})", .{
                r.window_id, r.width, r.height, r.physical_width, r.physical_height, r.scale_factor,
            }),
            .scale_factor_changed => |s| try writer.print("Event.scale_factor_changed(win={d}, scale={d:.2}, phys={d}x{d})", .{
                s.window_id, s.scale_factor, s.physical_width, s.physical_height,
            }),
            .window_moved => |m| try writer.print("Event.window_moved(win={d}, x={d}, y={d})", .{ m.window_id, m.x, m.y }),
            .window_state_changed => |st| try writer.print("Event.window_state_changed(win={d}, max={}, full={}, min={}, act={})", .{
                st.window_id, st.maximized, st.fullscreen, st.minimized, st.activated,
            }),
            .tiled => |t| try writer.print("Event.tiled(win={d}, top={}, right={}, bottom={}, left={})", .{
                t.window_id, t.edges.top, t.edges.right, t.edges.bottom, t.edges.left,
            }),
            .redraw_requested => |id| try writer.print("Event.redraw_requested(win={d})", .{id}),
            .focus_changed => |f| try writer.print("Event.focus_changed(win={d}, focused={})", .{ f.window_id, f.focused }),
            .key => |k| try writer.print("Event.key(win={d}, key={s}, code={d}, sym=0x{x}, state={s}, utf8=\"{s}\")", .{
                k.window_id, @tagName(k.key), k.scancode, k.keysym, @tagName(k.state), k.utf8(),
            }),
            .modifiers_changed => |m| try writer.print("Event.modifiers_changed(win={d}, shift={}, ctrl={}, alt={}, super={})", .{
                m.window_id, m.modifiers.shift, m.modifiers.ctrl, m.modifiers.alt, m.modifiers.super,
            }),
            .pointer_motion => |p| try writer.print("Event.pointer_motion(win={d}, x={d:.1}, y={d:.1})", .{ p.window_id, p.x, p.y }),
            .raw_pointer_delta => |d| try writer.print("Event.raw_pointer_delta(dx={d:.2}, dy={d:.2})", .{ d.dx, d.dy }),
            .pointer_button => |b| try writer.print("Event.pointer_button(win={d}, btn={d}, state={s})", .{
                b.window_id, @backingInt(b.button), @tagName(b.state),
            }),
            .pointer_scroll => |s| try writer.print("Event.pointer_scroll(win={d}, dx={d:.2}, dy={d:.2})", .{ s.window_id, s.dx, s.dy }),
            .pointer_enter => |p| try writer.print("Event.pointer_enter(win={d}, x={d:.1}, y={d:.1})", .{ p.window_id, p.x, p.y }),
            .pointer_leave => |id| try writer.print("Event.pointer_leave(win={d})", .{id}),
            .touch_down => |t| try writer.print("Event.touch_down(win={d}, id={d}, x={d:.1}, y={d:.1})", .{ t.window_id, t.id, t.x, t.y }),
            .touch_up => |t| try writer.print("Event.touch_up(win={d}, id={d})", .{ t.window_id, t.id }),
            .touch_motion => |t| try writer.print("Event.touch_motion(win={d}, id={d}, x={d:.1}, y={d:.1})", .{ t.window_id, t.id, t.x, t.y }),
            .touch_cancel => |id| try writer.print("Event.touch_cancel(win={d})", .{id}),
            .gesture_pinch => |g| try writer.print("Event.gesture_pinch(win={d}, phase={s}, scale={d:.2})", .{
                g.window_id, @tagName(g.phase), g.scale,
            }),
            .gesture_swipe => |g| try writer.print("Event.gesture_swipe(win={d}, phase={s}, dx={d:.2}, dy={d:.2})", .{
                g.window_id, @tagName(g.phase), g.dx, g.dy,
            }),
            .tablet_proximity => |t| try writer.print("Event.tablet_proximity(win={d}, in={})", .{ t.window_id, t.in_proximity }),
            .tablet_motion => |t| try writer.print("Event.tablet_motion(win={d}, x={d:.1}, y={d:.1}, p={d:.2})", .{
                t.window_id, t.x, t.y, t.pressure,
            }),
            .tablet_button => |t| try writer.print("Event.tablet_button(win={d}, btn={d}, state={s})", .{
                t.window_id, t.button, @tagName(t.state),
            }),
            .drop_hovered => |d| try writer.print("Event.drop_hovered(win={d}, x={d:.1}, y={d:.1})", .{ d.window_id, d.x, d.y }),
            .drop_left => |id| try writer.print("Event.drop_left(win={d})", .{id}),
            .dropped_file => |d| try writer.print("Event.dropped_file(win={d}, path=\"{s}\")", .{ d.window_id, d.path }),
            .ime_preedit => |i| try writer.print("Event.ime_preedit(win={d}, text=\"{s}\")", .{ i.window_id, i.text }),
            .ime_commit => |i| try writer.print("Event.ime_commit(win={d}, text=\"{s}\")", .{ i.window_id, i.text }),
        }
    }
};

/// Ring buffer for queued events with an owned scratch buffer for variable-length slices.
pub const EventQueue = struct {
    allocator: std.mem.Allocator,
    buf: []Event,
    head: usize = 0,
    count: usize = 0,
    text_buf: []u8,
    text_head: usize = 0,

    pub fn init(allocator: std.mem.Allocator, initial_capacity: usize) !EventQueue {
        const cap = @max(initial_capacity, 16);
        const buf = try allocator.alloc(Event, cap);
        errdefer allocator.free(buf);
        const text_buf = try allocator.alloc(u8, 4096);
        return .{
            .allocator = allocator,
            .buf = buf,
            .text_buf = text_buf,
        };
    }

    pub fn deinit(self: *EventQueue) void {
        self.allocator.free(self.text_buf);
        self.allocator.free(self.buf);
        self.* = undefined;
    }

    /// Copies `src` into the scratch buffer. Valid until the queue drains.
    pub fn allocText(self: *EventQueue, src: []const u8) []const u8 {
        if (src.len == 0) return "";
        if (self.text_head + src.len > self.text_buf.len) {
            if (self.count == 0) {
                self.text_head = 0;
            }
            if (self.text_head + src.len > self.text_buf.len) {
                const new_cap = @max(self.text_buf.len * 2, self.text_head + src.len);
                const new_buf = self.allocator.realloc(self.text_buf, new_cap) catch {
                    const avail = self.text_buf.len - self.text_head;
                    const n = @min(src.len, avail);
                    @memcpy(self.text_buf[self.text_head .. self.text_head + n], src[0..n]);
                    const slice = self.text_buf[self.text_head .. self.text_head + n];
                    self.text_head += n;
                    return slice;
                };
                self.text_buf = new_buf;
            }
        }
        const dst = self.text_buf[self.text_head .. self.text_head + src.len];
        @memcpy(dst, src);
        self.text_head += src.len;
        return dst;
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
        if (self.count == 0) {
            self.text_head = 0;
            return null;
        }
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

test "Event size stays compact (<= 48 bytes)" {
    try std.testing.expect(@sizeOf(Event) <= 48);
}

test "EventQueue push, pop, scratch text and grow" {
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

    const s = q.allocText("hello ime");
    q.push(.{ .ime_commit = .{ .window_id = 1, .text = s } });
    const popped = q.pop().?;
    try std.testing.expectEqualStrings("hello ime", popped.ime_commit.text);
    try std.testing.expect(q.pop() == null);
    try std.testing.expectEqual(@as(usize, 0), q.text_head);
}

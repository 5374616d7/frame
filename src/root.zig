const std = @import("std");

// Layer 1 & 2 Public API
pub const types = @import("types.zig");
pub const events = @import("events.zig");
pub const Display = @import("display.zig").Display;
pub const Window = @import("window.zig").Window;

pub const Backend = types.Backend;
pub const DecorationMode = types.DecorationMode;
pub const Size = types.Size;
pub const WindowId = types.WindowId;
pub const RawWindowHandle = types.RawWindowHandle;
pub const DisplayConfig = types.DisplayConfig;
pub const WindowConfig = types.WindowConfig;
pub const WaylandConfig = types.WaylandConfig;
pub const X11Config = types.X11Config;
pub const GlobalHook = types.GlobalHook;
pub const GlobalRemoveHook = types.GlobalRemoveHook;
pub const X11RawEventHook = types.X11RawEventHook;

pub const Event = events.Event;
pub const KeyEvent = events.KeyEvent;
pub const KeyState = events.KeyState;
pub const ButtonState = events.ButtonState;
pub const MouseButton = events.MouseButton;
pub const Modifiers = events.Modifiers;
pub const ResizedEvent = events.ResizedEvent;
pub const FocusChangedEvent = events.FocusChangedEvent;
pub const PointerMotionEvent = events.PointerMotionEvent;
pub const RawPointerDeltaEvent = events.RawPointerDeltaEvent;
pub const PointerButtonEvent = events.PointerButtonEvent;
pub const PointerScrollEvent = events.PointerScrollEvent;
pub const PointerEnterEvent = events.PointerEnterEvent;
pub const ImePreeditEvent = events.ImePreeditEvent;
pub const ImeCommitEvent = events.ImeCommitEvent;

// Layer 3 Protocol Escape Hatches
pub const wayland = struct {
    pub const WaylandDisplay = @import("platform/wayland/WaylandDisplay.zig").WaylandDisplay;
    pub const WaylandWindow = @import("platform/wayland/WaylandWindow.zig").WaylandWindow;
    pub const abi = @import("platform/wayland/abi.zig");
    pub const protocols = @import("platform/wayland/protocols.zig");
    pub const wl = protocols.wl;
    pub const xdg = protocols.xdg;
    pub const zxdg = protocols.zxdg;
    pub const zwp = protocols.zwp;
};

pub const x11 = struct {
    pub const X11Display = @import("platform/x11/X11Display.zig").X11Display;
    pub const X11Window = @import("platform/x11/X11Window.zig").X11Window;
    pub const xcb = @import("platform/x11/abi.zig");
};

test {
    std.testing.refAllDecls(@This());
}

test "Layer 3 VTable downcast safety" {
    const DummyA = struct {
        value: u32 = 42,
        pub const vtable = Display.VTable{
            .createWindow = undefined,
            .nextEvent = undefined,
            .pollEvent = undefined,
            .fd = undefined,
            .dispatch = undefined,
            .flush = undefined,
            .deinit = undefined,
        };
    };
    const DummyB = struct {
        value: u32 = 99,
        pub const vtable = Display.VTable{
            .createWindow = undefined,
            .nextEvent = undefined,
            .pollEvent = undefined,
            .fd = undefined,
            .dispatch = undefined,
            .flush = undefined,
            .deinit = undefined,
        };
    };

    var a = DummyA{};
    const disp = Display{ .ptr = &a, .vtable = &DummyA.vtable };

    try std.testing.expect(disp.as(DummyA) != null);
    try std.testing.expectEqual(@as(u32, 42), disp.as(DummyA).?.value);
    try std.testing.expect(disp.as(DummyB) == null);
    try std.testing.expect(disp.as(wayland.WaylandDisplay) == null);
    try std.testing.expect(disp.as(x11.X11Display) == null);
}

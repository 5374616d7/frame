const std = @import("std");
const builtin = @import("builtin");

// Layer 1 & 2 Public API
pub const types = @import("types.zig");
pub const events = @import("events.zig");
pub const Display = @import("display.zig").Display;
pub const Window = @import("window.zig").Window;

pub const Backend = types.Backend;
pub const DecorationMode = types.DecorationMode;
pub const CursorIcon = types.CursorIcon;
pub const CursorGrabMode = types.CursorGrabMode;
pub const ClipboardTarget = types.ClipboardTarget;
pub const ClipboardEntry = types.ClipboardEntry;
pub const Size = types.Size;
pub const Rect = types.Rect;
pub const TiledEdges = types.TiledEdges;
pub const WindowId = types.WindowId;
pub const RawWindowHandle = types.RawWindowHandle;
pub const DisplayConfig = types.DisplayConfig;
pub const WindowConfig = types.WindowConfig;
pub const PopupConfig = types.PopupConfig;
pub const Layer = types.Layer;
pub const LayerAnchor = types.LayerAnchor;
pub const LayerMargin = types.LayerMargin;
pub const LayerKeyboardInteractivity = types.LayerKeyboardInteractivity;
pub const LayerSurfaceConfig = types.LayerSurfaceConfig;
pub const WaylandConfig = types.WaylandConfig;
pub const X11Config = types.X11Config;
pub const Win32Config = types.Win32Config;
pub const GlobalHook = types.GlobalHook;
pub const GlobalRemoveHook = types.GlobalRemoveHook;
pub const X11RawEventHook = types.X11RawEventHook;
pub const Win32RawEventHook = types.Win32RawEventHook;

pub const Event = events.Event;
pub const Key = events.Key;
pub const KeyEvent = events.KeyEvent;
pub const KeyState = events.KeyState;
pub const ButtonState = events.ButtonState;
pub const GesturePhase = events.GesturePhase;
pub const MouseButton = events.MouseButton;
pub const Modifiers = events.Modifiers;
pub const ModifiersChangedEvent = events.ModifiersChangedEvent;
pub const ResizedEvent = events.ResizedEvent;
pub const ScaleFactorChangedEvent = events.ScaleFactorChangedEvent;
pub const WindowMovedEvent = events.WindowMovedEvent;
pub const WindowStateChangedEvent = events.WindowStateChangedEvent;
pub const TiledEvent = events.TiledEvent;
pub const FocusChangedEvent = events.FocusChangedEvent;
pub const PointerMotionEvent = events.PointerMotionEvent;
pub const RawPointerDeltaEvent = events.RawPointerDeltaEvent;
pub const PointerButtonEvent = events.PointerButtonEvent;
pub const PointerScrollEvent = events.PointerScrollEvent;
pub const PointerEnterEvent = events.PointerEnterEvent;
pub const TouchEvent = events.TouchEvent;
pub const GesturePinchEvent = events.GesturePinchEvent;
pub const GestureSwipeEvent = events.GestureSwipeEvent;
pub const TabletProximityEvent = events.TabletProximityEvent;
pub const TabletMotionEvent = events.TabletMotionEvent;
pub const TabletButtonEvent = events.TabletButtonEvent;
pub const DropHoveredEvent = events.DropHoveredEvent;
pub const DroppedFileEvent = events.DroppedFileEvent;
pub const ImePreeditEvent = events.ImePreeditEvent;
pub const ImeCommitEvent = events.ImeCommitEvent;

// Layer 3 Protocol Escape Hatches
pub const wayland = if (builtin.os.tag != .windows) struct {
    pub const WaylandDisplay = @import("platform/wayland/WaylandDisplay.zig").WaylandDisplay;
    pub const WaylandWindow = @import("platform/wayland/WaylandWindow.zig").WaylandWindow;
    pub const abi = @import("platform/wayland/abi.zig");
    pub const protocols = @import("platform/wayland/protocols.zig");
    pub const wl = protocols.wl;
    pub const xdg = protocols.xdg;
    pub const zxdg = protocols.zxdg;
    pub const zwp = protocols.zwp;
    pub const wp = protocols.wp;
    pub const zwlr = protocols.zwlr;
} else struct {};

pub const x11 = if (builtin.os.tag != .windows) struct {
    pub const X11Display = @import("platform/x11/X11Display.zig").X11Display;
    pub const X11Window = @import("platform/x11/X11Window.zig").X11Window;
    pub const xcb = @import("platform/x11/abi.zig");
} else struct {};

pub const win32 = if (builtin.os.tag == .windows) struct {
    pub const Win32Display = @import("platform/win32/Win32Display.zig").Win32Display;
    pub const Win32Window = @import("platform/win32/Win32Window.zig").Win32Window;
    pub const abi = @import("platform/win32/abi.zig");
    pub const keys = @import("platform/win32/keys.zig");
} else struct {};

test {
    std.testing.refAllDecls(@This());
}

test "Layer 3 VTable downcast safety" {
    const DummyA = struct {
        value: u32 = 42,
        pub const vtable = Display.VTable{
            .createWindow = undefined,
            .createPopup = undefined,
            .nextEvent = undefined,
            .pollEvent = undefined,
            .fd = undefined,
            .dispatch = undefined,
            .flush = undefined,
            .preparePoll = undefined,
            .finishPoll = undefined,
            .setClipboardEntries = undefined,
            .getClipboardData = undefined,
            .getClipboardMimeTypes = undefined,
            .deinit = undefined,
        };
    };
    const DummyB = struct {
        value: u32 = 99,
        pub const vtable = Display.VTable{
            .createWindow = undefined,
            .createPopup = undefined,
            .nextEvent = undefined,
            .pollEvent = undefined,
            .fd = undefined,
            .dispatch = undefined,
            .flush = undefined,
            .preparePoll = undefined,
            .finishPoll = undefined,
            .setClipboardEntries = undefined,
            .getClipboardData = undefined,
            .getClipboardMimeTypes = undefined,
            .deinit = undefined,
        };
    };

    var a = DummyA{};
    const disp = Display{ .ptr = &a, .vtable = &DummyA.vtable };

    try std.testing.expect(disp.as(DummyA) != null);
    try std.testing.expectEqual(@as(u32, 42), disp.as(DummyA).?.value);
    try std.testing.expect(disp.as(DummyB) == null);
    if (comptime builtin.os.tag == .windows) {
        try std.testing.expect(disp.as(win32.Win32Display) == null);
    } else {
        try std.testing.expect(disp.as(wayland.WaylandDisplay) == null);
        try std.testing.expect(disp.as(x11.X11Display) == null);
    }
}

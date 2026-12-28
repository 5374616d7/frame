const std = @import("std");

pub const Window = @import("window.zig").Window;

/// Windowing backend selection.
pub const Backend = enum {
    /// Auto-select native backend (Win32 on Windows; Wayland then X11 on Linux).
    auto,
    /// Require the Wayland backend.
    wayland,
    /// Require the X11 (XCB) backend.
    x11,
    /// Require the Win32 backend.
    win32,
};

/// Decoration negotiation mode.
pub const DecorationMode = enum {
    /// Request server-side decorations when supported (falls back to CSD if enabled).
    prefer_server,
    /// Force client-side decorations.
    force_client,
    /// Borderless window with no decorations.
    none,
};

/// Standard pointer cursor shapes.
pub const CursorIcon = enum {
    default,
    pointer,
    text,
    crosshair,
    grab,
    grabbing,
    move,
    not_allowed,
    wait,
    progress,
    resize_n,
    resize_s,
    resize_e,
    resize_w,
    resize_ne,
    resize_nw,
    resize_se,
    resize_sw,
};

/// Pointer confinement/lock mode.
pub const CursorGrabMode = enum {
    none,
    confined,
    locked,
};

/// Clipboard selection buffer target.
pub const ClipboardTarget = enum {
    clipboard,
    primary,
};

/// A MIME-typed clipboard payload entry for multi-format clipboard offers.
pub const ClipboardEntry = struct {
    mime_type: [:0]const u8,
    data: []const u8,
};

/// Logical 2D dimensions in pixels.
pub const Size = struct {
    width: u32,
    height: u32,
};

/// Logical 2D rectangle in pixels (used for custom CSD outer window geometry).
pub const Rect = struct {
    x: i32 = 0,
    y: i32 = 0,
    width: u32,
    height: u32,
};

/// Per-edge tiling state reported by the compositor (`xdg_toplevel` configure states).
pub const TiledEdges = packed struct(u8) {
    top: bool = false,
    right: bool = false,
    bottom: bool = false,
    left: bool = false,
    _pad: u4 = 0,

    pub const NONE: TiledEdges = .{};
    pub const ALL: TiledEdges = .{ .top = true, .right = true, .bottom = true, .left = true };

    /// Returns `true` if any edge is tiled.
    pub fn isTiled(self: TiledEdges) bool {
        return self.top or self.right or self.bottom or self.left;
    }
};

/// Opaque per-display window identifier carried on window-scoped events.
pub const WindowId = u64;

/// Native window/display handles for initializing graphics APIs (wgpu, Vulkan, EGL).
pub const RawWindowHandle = union(enum) {
    wayland: struct {
        /// Pointer to `wl_display`.
        display: *anyopaque,
        /// Pointer to `wl_surface`.
        surface: *anyopaque,
    },
    x11: struct {
        /// Pointer to `xcb_connection_t`.
        connection: *anyopaque,
        screen_number: c_int,
        /// `xcb_window_t` XID.
        window: u32,
        /// `xcb_visualid_t` visual ID.
        visual_id: u32,
    },
    win32: struct {
        /// `HWND` window handle.
        hwnd: *anyopaque,
        /// `HINSTANCE` module handle.
        hinstance: *anyopaque,
    },
};

/// Callback invoked for each Wayland registry global advertisement.
pub const GlobalHook = *const fn (
    ctx: *anyopaque,
    registry: *anyopaque,
    name: u32,
    interface: []const u8,
    version: u32,
) void;

/// Callback invoked when a Wayland registry global is removed.
pub const GlobalRemoveHook = *const fn (
    ctx: *anyopaque,
    registry: *anyopaque,
    name: u32,
) void;

/// Raw XCB event filter. Return `true` to consume the event and skip default handling.
pub const X11RawEventHook = *const fn (
    ctx: *anyopaque,
    event: *const anyopaque,
) bool;

/// Raw Win32 WndProc message filter. Return a non-null `LRESULT` (`isize`)
/// to consume the message and skip default handling.
pub const Win32RawEventHook = *const fn (
    ctx: *anyopaque,
    hwnd: *anyopaque,
    msg: u32,
    wparam: usize,
    lparam: isize,
) ?isize;

/// Wayland-specific display initialization options.
pub const WaylandConfig = struct {
    on_global: ?GlobalHook = null,
    on_global_remove: ?GlobalRemoveHook = null,
    on_global_ctx: ?*anyopaque = null,
};

/// X11-specific display initialization options.
pub const X11Config = struct {
    on_raw_event: ?X11RawEventHook = null,
    on_raw_event_ctx: ?*anyopaque = null,
};

/// Win32-specific display initialization options.
pub const Win32Config = struct {
    on_raw_event: ?Win32RawEventHook = null,
    on_raw_event_ctx: ?*anyopaque = null,
};

/// Configuration passed to `Display.init`.
pub const DisplayConfig = struct {
    backend: Backend = .auto,
    /// Optional `std.Io` instance (defaults to `std.Io.Threaded.global_single_threaded.io()`).
    io: ?std.Io = null,
    wayland: WaylandConfig = .{},
    x11: X11Config = .{},
    win32: Win32Config = .{},
};

/// Configuration passed to `Display.createWindow`.
pub const WindowConfig = struct {
    /// Initial window title.
    title: [:0]const u8 = "frame",
    /// Initial logical window size.
    size: Size = .{ .width = 800, .height = 600 },
    /// Wayland `xdg_toplevel` app_id / X11 `WM_CLASS`.
    app_id: ?[:0]const u8 = null,
    /// Decoration negotiation mode.
    decorations: DecorationMode = .prefer_server,
    /// Draw a minimal SHM titlebar subsurface when Wayland CSD is active.
    /// Set to `false` to render custom client-side decorations.
    csd_fallback: bool = true,
    /// Request an alpha-capable surface (Wayland default; 32-bit ARGB visual on X11).
    transparent: bool = false,
    /// Allow the user/compositor to resize the window.
    resizable: bool = true,
    /// Minimum logical window size constraint.
    min_size: ?Size = null,
    /// Maximum logical window size constraint.
    max_size: ?Size = null,
    /// Optional parent window for modal/transient dialogs.
    parent: ?Window = null,
    /// Startup/activation token (`xdg-activation-v1` / `_NET_STARTUP_ID`).
    activation_token: ?[:0]const u8 = null,
    /// Mark as a modal dialog (`xdg_dialog_v1` / `_NET_WM_STATE_MODAL`).
    modal: bool = false,
    /// Allow tearing / vsync-off presentation (`wp_tearing_control_v1`).
    allow_tearing: bool = false,
    /// Inhibit idle/screensaver while this window is visible (`zwp_idle_inhibit_manager_v1`).
    inhibit_idle: bool = false,
    /// Inhibit compositor global shortcuts (`zwp_keyboard_shortcuts_inhibit_manager_v1`).
    inhibit_shortcuts: bool = false,
    /// Start the window in fullscreen mode.
    fullscreen: bool = false,
};

/// Configuration passed to `Display.createPopup`.
pub const PopupConfig = struct {
    /// Parent window that anchors this popup.
    parent: Window,
    /// Logical popup dimensions.
    size: Size,
    /// Offset relative to the parent window's top-left corner.
    x: i32 = 0,
    y: i32 = 0,
    /// Grab pointer/keyboard input (e.g., dropdown menus dismissed on outside click).
    grab: bool = false,
    /// Request an alpha-capable surface.
    transparent: bool = false,
};

/// Wayland `zwlr_layer_shell_v1` layer depth.
pub const Layer = enum(u32) {
    background = 0,
    bottom = 1,
    top = 2,
    overlay = 3,
};

/// Wayland `zwlr_layer_surface_v1` edge anchoring.
pub const LayerAnchor = packed struct(u8) {
    top: bool = false,
    bottom: bool = false,
    left: bool = false,
    right: bool = false,
    _pad: u4 = 0,
};

/// Wayland `zwlr_layer_surface_v1` margins.
pub const LayerMargin = struct {
    top: i32 = 0,
    right: i32 = 0,
    bottom: i32 = 0,
    left: i32 = 0,
};

/// Wayland `zwlr_layer_surface_v1` keyboard focus behavior.
pub const LayerKeyboardInteractivity = enum(u32) {
    none = 0,
    exclusive = 1,
    on_demand = 2,
};

/// Configuration passed to `WaylandDisplay.createLayerSurface` (Layer 3).
pub const LayerSurfaceConfig = struct {
    layer: Layer = .top,
    anchor: LayerAnchor = .{},
    /// Logical size (0 along an anchored axis lets the compositor stretch to fit).
    size: Size = .{ .width = 0, .height = 0 },
    exclusive_zone: i32 = 0,
    margin: LayerMargin = .{},
    keyboard_interactivity: LayerKeyboardInteractivity = .none,
    namespace: [:0]const u8 = "frame",
};

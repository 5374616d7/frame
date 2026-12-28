const types = @import("types.zig");

/// Value-type window handle backed by a minimal backend VTable.
pub const Window = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    /// Minimal backend VTable for window operations.
    pub const VTable = struct {
        id: *const fn (ptr: *anyopaque) types.WindowId,
        rawHandle: *const fn (ptr: *anyopaque) types.RawWindowHandle,
        size: *const fn (ptr: *anyopaque) types.Size,
        tiledEdges: *const fn (ptr: *anyopaque) types.TiledEdges,
        requestRedraw: *const fn (ptr: *anyopaque) void,
        setTitle: *const fn (ptr: *anyopaque, title: [:0]const u8) void,
        setMinSize: *const fn (ptr: *anyopaque, min: ?types.Size) void,
        setMaxSize: *const fn (ptr: *anyopaque, max: ?types.Size) void,
        setResizable: *const fn (ptr: *anyopaque, resizable: bool) void,
        setParent: *const fn (ptr: *anyopaque, parent: ?Window) void,
        activate: *const fn (ptr: *anyopaque, token: [:0]const u8) void,
        setCursorIcon: *const fn (ptr: *anyopaque, icon: types.CursorIcon) void,
        setCursorVisible: *const fn (ptr: *anyopaque, visible: bool) void,
        setCursorGrab: *const fn (ptr: *anyopaque, mode: types.CursorGrabMode) void,
        setIdleInhibited: *const fn (ptr: *anyopaque, inhibited: bool) void,
        setShortcutsInhibited: *const fn (ptr: *anyopaque, inhibited: bool) void,
        setAllowTearing: *const fn (ptr: *anyopaque, allow: bool) void,
        setWindowGeometry: *const fn (ptr: *anyopaque, rect: ?types.Rect) void,
        setImeCursorArea: *const fn (ptr: *anyopaque, rect: types.Rect) void,
        setFullscreen: *const fn (ptr: *anyopaque, fullscreen: bool) void,
        isFullscreen: *const fn (ptr: *anyopaque) bool,
        deinit: *const fn (ptr: *anyopaque) void,
    };

    /// Returns the unique per-display window ID.
    pub fn id(self: Window) types.WindowId {
        return self.vtable.id(self.ptr);
    }

    /// Returns native surface/window handles for Vulkan, wgpu, or EGL.
    pub fn rawHandle(self: Window) types.RawWindowHandle {
        return self.vtable.rawHandle(self.ptr);
    }

    /// Returns the current logical window size in pixels.
    pub fn size(self: Window) types.Size {
        return self.vtable.size(self.ptr);
    }

    /// Returns the current per-edge tiling state reported by the compositor.
    pub fn tiledEdges(self: Window) types.TiledEdges {
        return self.vtable.tiledEdges(self.ptr);
    }

    /// Returns `true` if any edge of the window is tiled.
    pub fn isTiled(self: Window) bool {
        return self.tiledEdges().isTiled();
    }

    /// Schedules a `.redraw_requested` event (via frame callback on Wayland).
    pub fn requestRedraw(self: Window) void {
        self.vtable.requestRedraw(self.ptr);
    }

    /// Updates the window title at runtime.
    pub fn setTitle(self: Window, title: [:0]const u8) void {
        self.vtable.setTitle(self.ptr, title);
    }

    /// Updates the minimum logical size constraint (`null` clears the constraint).
    pub fn setMinSize(self: Window, min: ?types.Size) void {
        self.vtable.setMinSize(self.ptr, min);
    }

    /// Updates the maximum logical size constraint (`null` clears the constraint).
    pub fn setMaxSize(self: Window, max: ?types.Size) void {
        self.vtable.setMaxSize(self.ptr, max);
    }

    /// Enables or disables user resizing.
    pub fn setResizable(self: Window, resizable: bool) void {
        self.vtable.setResizable(self.ptr, resizable);
    }

    /// Sets or clears the parent window for modal/transient relationships.
    pub fn setParent(self: Window, parent: ?Window) void {
        self.vtable.setParent(self.ptr, parent);
    }

    /// Requests window activation/focus using a compositor activation token.
    pub fn activate(self: Window, token: [:0]const u8) void {
        self.vtable.activate(self.ptr, token);
    }

    /// Sets the pointer cursor shape when hovering over this window.
    pub fn setCursorIcon(self: Window, icon: types.CursorIcon) void {
        self.vtable.setCursorIcon(self.ptr, icon);
    }

    /// Shows or hides the pointer cursor over this window.
    pub fn setCursorVisible(self: Window, visible: bool) void {
        self.vtable.setCursorVisible(self.ptr, visible);
    }

    /// Confines or locks the pointer to this window.
    pub fn setCursorGrab(self: Window, mode: types.CursorGrabMode) void {
        self.vtable.setCursorGrab(self.ptr, mode);
    }

    /// Enables or disables idle/screensaver inhibition for this window.
    pub fn setIdleInhibited(self: Window, inhibited: bool) void {
        self.vtable.setIdleInhibited(self.ptr, inhibited);
    }

    /// Enables or disables compositor keyboard-shortcut inhibition for this window.
    pub fn setShortcutsInhibited(self: Window, inhibited: bool) void {
        self.vtable.setShortcutsInhibited(self.ptr, inhibited);
    }

    /// Hints whether tearing / vsync-off presentation is allowed for this window.
    /// Avoid enabling this when presentation is managed by a graphics API (e.g. Vulkan or EGL).
    pub fn setAllowTearing(self: Window, allow: bool) void {
        self.vtable.setAllowTearing(self.ptr, allow);
    }

    /// Sets the visible outer window geometry (`xdg_surface.set_window_geometry` on Wayland)
    /// for custom client-side decorations (e.g. excluding drop-shadow margins).
    /// Pass `null` to reset to the default window geometry.
    pub fn setWindowGeometry(self: Window, rect: ?types.Rect) void {
        self.vtable.setWindowGeometry(self.ptr, rect);
    }

    /// Sets the IME cursor/caret rectangle (in logical window coordinates) so
    /// candidate/IME popups align with the active text input.
    pub fn setImeCursorArea(self: Window, rect: types.Rect) void {
        self.vtable.setImeCursorArea(self.ptr, rect);
    }

    /// Requests entering or leaving fullscreen mode.
    pub fn setFullscreen(self: Window, fullscreen: bool) void {
        self.vtable.setFullscreen(self.ptr, fullscreen);
    }

    /// Returns `true` if the window is currently fullscreen.
    pub fn isFullscreen(self: Window) bool {
        return self.vtable.isFullscreen(self.ptr);
    }

    /// Destroys the window and its backend resources.
    pub fn deinit(self: Window) void {
        self.vtable.deinit(self.ptr);
    }

    /// Layer 3 zero-cost typed downcast to a concrete backend window (e.g. `WaylandWindow`, `X11Window`).
    pub fn as(self: Window, comptime T: type) ?*T {
        if (self.vtable != &T.vtable) return null;
        return @ptrCast(@alignCast(self.ptr));
    }
};

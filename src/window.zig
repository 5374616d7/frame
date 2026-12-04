const types = @import("types.zig");

pub const Window = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        id: *const fn (ptr: *anyopaque) types.WindowId,
        rawHandle: *const fn (ptr: *anyopaque) types.RawWindowHandle,
        size: *const fn (ptr: *anyopaque) types.Size,
        requestRedraw: *const fn (ptr: *anyopaque) void,
        setTitle: *const fn (ptr: *anyopaque, title: [:0]const u8) void,
        setMinSize: *const fn (ptr: *anyopaque, min: ?types.Size) void,
        setMaxSize: *const fn (ptr: *anyopaque, max: ?types.Size) void,
        setResizable: *const fn (ptr: *anyopaque, resizable: bool) void,
        setParent: *const fn (ptr: *anyopaque, parent: ?Window) void,
        activate: *const fn (ptr: *anyopaque, token: [:0]const u8) void,
        deinit: *const fn (ptr: *anyopaque) void,
    };

    pub fn id(self: Window) types.WindowId {
        return self.vtable.id(self.ptr);
    }

    pub fn rawHandle(self: Window) types.RawWindowHandle {
        return self.vtable.rawHandle(self.ptr);
    }

    pub fn size(self: Window) types.Size {
        return self.vtable.size(self.ptr);
    }

    pub fn requestRedraw(self: Window) void {
        self.vtable.requestRedraw(self.ptr);
    }

    pub fn setTitle(self: Window, title: [:0]const u8) void {
        self.vtable.setTitle(self.ptr, title);
    }

    pub fn setMinSize(self: Window, min: ?types.Size) void {
        self.vtable.setMinSize(self.ptr, min);
    }

    pub fn setMaxSize(self: Window, max: ?types.Size) void {
        self.vtable.setMaxSize(self.ptr, max);
    }

    pub fn setResizable(self: Window, resizable: bool) void {
        self.vtable.setResizable(self.ptr, resizable);
    }

    pub fn setParent(self: Window, parent: ?Window) void {
        self.vtable.setParent(self.ptr, parent);
    }

    pub fn activate(self: Window, token: [:0]const u8) void {
        self.vtable.activate(self.ptr, token);
    }

    pub fn deinit(self: Window) void {
        self.vtable.deinit(self.ptr);
    }

    /// Layer 3 zero-cost typed downcast to a concrete backend window (e.g. `WaylandWindow`, `X11Window`).
    pub fn as(self: Window, comptime T: type) ?*T {
        if (self.vtable != &T.vtable) return null;
        return @ptrCast(@alignCast(self.ptr));
    }
};

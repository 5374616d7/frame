pub const abi = @import("abi.zig");
const LibWayland = abi.LibWayland;
const wl_interface = abi.wl_interface;
const wl_message = abi.wl_message;
const wl_argument = abi.wl_argument;
const wl_proxy = abi.wl_proxy;
const wl_array = abi.wl_array;
const wl_fixed_t = abi.wl_fixed_t;

fn marshalConstructor(
    lib: *const LibWayland,
    proxy: anytype,
    opcode: u32,
    iface: *const wl_interface,
    args: []wl_argument,
) ?*wl_proxy {
    const p: *wl_proxy = @ptrCast(proxy);
    const ver = lib.proxy_get_version(p);
    return lib.proxy_marshal_array_flags(p, opcode, iface, ver, 0, if (args.len > 0) args.ptr else null);
}

fn marshalConstructorVersioned(
    lib: *const LibWayland,
    proxy: anytype,
    opcode: u32,
    iface: *const wl_interface,
    version: u32,
    args: []wl_argument,
) ?*wl_proxy {
    const p: *wl_proxy = @ptrCast(proxy);
    return lib.proxy_marshal_array_flags(p, opcode, iface, version, 0, if (args.len > 0) args.ptr else null);
}

fn marshalVoid(lib: *const LibWayland, proxy: anytype, opcode: u32, args: []wl_argument) void {
    const p: *wl_proxy = @ptrCast(proxy);
    const ver = lib.proxy_get_version(p);
    _ = lib.proxy_marshal_array_flags(p, opcode, null, ver, 0, if (args.len > 0) args.ptr else null);
}

fn marshalDestroy(lib: *const LibWayland, proxy: anytype, opcode: u32) void {
    const p: *wl_proxy = @ptrCast(proxy);
    const ver = lib.proxy_get_version(p);
    _ = lib.proxy_marshal_array_flags(p, opcode, null, ver, abi.WL_MARSHAL_FLAG_DESTROY, null);
}

pub const wl = struct {
    pub const Display = opaque {
        pub fn getRegistry(self: *Display, lib: *const LibWayland) ?*Registry {
            var args = [_]wl_argument{.{ .n = 0 }};
            return @ptrCast(marshalConstructor(lib, self, 1, &Registry.interface, &args));
        }
    };

    pub const Registry = opaque {
        pub const Listener = extern struct {
            global: *const fn (data: ?*anyopaque, registry: *Registry, name: u32, interface: [*:0]const u8, version: u32) callconv(.c) void,
            global_remove: *const fn (data: ?*anyopaque, registry: *Registry, name: u32) callconv(.c) void,
        };

        const methods = [_]wl_message{
            .{ .name = "bind", .signature = "usun", .types = null },
        };
        const events = [_]wl_message{
            .{ .name = "global", .signature = "usu", .types = null },
            .{ .name = "global_remove", .signature = "u", .types = null },
        };
        pub const interface: wl_interface = .{
            .name = "wl_registry",
            .version = 1,
            .method_count = methods.len,
            .methods = &methods,
            .event_count = events.len,
            .events = &events,
        };

        pub fn addListener(self: *Registry, lib: *const LibWayland, listener: *const Listener, data: ?*anyopaque) void {
            _ = lib.proxy_add_listener(@ptrCast(self), @ptrCast(listener), data);
        }

        pub fn bind(self: *Registry, lib: *const LibWayland, name: u32, comptime T: type, version: u32) ?*T {
            var args = [_]wl_argument{
                .{ .u = name },
                .{ .s = T.interface.name },
                .{ .u = version },
                .{ .n = 0 },
            };
            return @ptrCast(marshalConstructorVersioned(lib, self, 0, &T.interface, version, &args));
        }

        pub fn destroy(self: *Registry, lib: *const LibWayland) void {
            lib.proxy_destroy(@ptrCast(self));
        }
    };

    pub const Callback = opaque {
        pub const Listener = extern struct {
            done: *const fn (data: ?*anyopaque, cb: *Callback, callback_data: u32) callconv(.c) void,
        };
        const events = [_]wl_message{
            .{ .name = "done", .signature = "u", .types = null },
        };
        pub const interface: wl_interface = .{
            .name = "wl_callback",
            .version = 1,
            .method_count = 0,
            .methods = null,
            .event_count = events.len,
            .events = &events,
        };
        pub fn addListener(self: *Callback, lib: *const LibWayland, listener: *const Listener, data: ?*anyopaque) void {
            _ = lib.proxy_add_listener(@ptrCast(self), @ptrCast(listener), data);
        }
        pub fn destroy(self: *Callback, lib: *const LibWayland) void {
            lib.proxy_destroy(@ptrCast(self));
        }
    };

    pub const Compositor = opaque {
        const surface_types = [_]?*const wl_interface{&Surface.interface};
        const methods = [_]wl_message{
            .{ .name = "create_surface", .signature = "n", .types = &surface_types },
        };
        pub const interface: wl_interface = .{
            .name = "wl_compositor",
            .version = 6,
            .method_count = methods.len,
            .methods = &methods,
            .event_count = 0,
            .events = null,
        };
        pub fn createSurface(self: *Compositor, lib: *const LibWayland) ?*Surface {
            var args = [_]wl_argument{.{ .n = 0 }};
            return @ptrCast(marshalConstructor(lib, self, 0, &Surface.interface, &args));
        }
        pub fn destroy(self: *Compositor, lib: *const LibWayland) void {
            lib.proxy_destroy(@ptrCast(self));
        }
    };

    pub const Subcompositor = opaque {
        const sub_types = [_]?*const wl_interface{ &Subsurface.interface, &Surface.interface, &Surface.interface };
        const methods = [_]wl_message{
            .{ .name = "destroy", .signature = "", .types = null },
            .{ .name = "get_subsurface", .signature = "noo", .types = &sub_types },
        };
        pub const interface: wl_interface = .{
            .name = "wl_subcompositor",
            .version = 1,
            .method_count = methods.len,
            .methods = &methods,
            .event_count = 0,
            .events = null,
        };
        pub fn getSubsurface(self: *Subcompositor, lib: *const LibWayland, surface: *Surface, parent: *Surface) ?*Subsurface {
            var args = [_]wl_argument{ .{ .n = 0 }, .{ .o = surface }, .{ .o = parent } };
            return @ptrCast(marshalConstructor(lib, self, 1, &Subsurface.interface, &args));
        }
        pub fn destroy(self: *Subcompositor, lib: *const LibWayland) void {
            marshalDestroy(lib, self, 0);
        }
    };

    pub const Subsurface = opaque {
        const methods = [_]wl_message{
            .{ .name = "destroy", .signature = "", .types = null },
            .{ .name = "set_position", .signature = "ii", .types = null },
            .{ .name = "place_above", .signature = "o", .types = null },
            .{ .name = "place_below", .signature = "o", .types = null },
            .{ .name = "set_sync", .signature = "", .types = null },
            .{ .name = "set_desync", .signature = "", .types = null },
        };
        pub const interface: wl_interface = .{
            .name = "wl_subsurface",
            .version = 1,
            .method_count = methods.len,
            .methods = &methods,
            .event_count = 0,
            .events = null,
        };
        pub fn setPosition(self: *Subsurface, lib: *const LibWayland, x: i32, y: i32) void {
            var args = [_]wl_argument{ .{ .i = x }, .{ .i = y } };
            marshalVoid(lib, self, 1, &args);
        }
        pub fn setDesync(self: *Subsurface, lib: *const LibWayland) void {
            marshalVoid(lib, self, 5, &.{});
        }
        pub fn destroy(self: *Subsurface, lib: *const LibWayland) void {
            marshalDestroy(lib, self, 0);
        }
    };

    pub const Surface = opaque {
        const cb_types = [_]?*const wl_interface{&Callback.interface};
        const methods = [_]wl_message{
            .{ .name = "destroy", .signature = "", .types = null },
            .{ .name = "attach", .signature = "?oii", .types = null },
            .{ .name = "damage", .signature = "iiii", .types = null },
            .{ .name = "frame", .signature = "n", .types = &cb_types },
            .{ .name = "set_opaque_region", .signature = "?o", .types = null },
            .{ .name = "set_input_region", .signature = "?o", .types = null },
            .{ .name = "commit", .signature = "", .types = null },
            .{ .name = "set_buffer_transform", .signature = "i", .types = null },
            .{ .name = "set_buffer_scale", .signature = "i", .types = null },
            .{ .name = "damage_buffer", .signature = "iiii", .types = null },
        };
        const events = [_]wl_message{
            .{ .name = "enter", .signature = "o", .types = null },
            .{ .name = "leave", .signature = "o", .types = null },
            .{ .name = "preferred_buffer_scale", .signature = "i", .types = null },
            .{ .name = "preferred_buffer_transform", .signature = "u", .types = null },
        };
        pub const interface: wl_interface = .{
            .name = "wl_surface",
            .version = 6,
            .method_count = methods.len,
            .methods = &methods,
            .event_count = events.len,
            .events = &events,
        };
        pub fn attach(self: *Surface, lib: *const LibWayland, buffer: ?*Buffer, x: i32, y: i32) void {
            var args = [_]wl_argument{ .{ .o = buffer }, .{ .i = x }, .{ .i = y } };
            marshalVoid(lib, self, 1, &args);
        }
        pub fn damage(self: *Surface, lib: *const LibWayland, x: i32, y: i32, w: i32, h: i32) void {
            var args = [_]wl_argument{ .{ .i = x }, .{ .i = y }, .{ .i = w }, .{ .i = h } };
            marshalVoid(lib, self, 2, &args);
        }
        pub fn frame(self: *Surface, lib: *const LibWayland) ?*Callback {
            var args = [_]wl_argument{.{ .n = 0 }};
            return @ptrCast(marshalConstructor(lib, self, 3, &Callback.interface, &args));
        }
        pub fn commit(self: *Surface, lib: *const LibWayland) void {
            marshalVoid(lib, self, 6, &.{});
        }
        pub fn destroy(self: *Surface, lib: *const LibWayland) void {
            marshalDestroy(lib, self, 0);
        }
    };

    pub const Shm = opaque {
        pub const FORMAT_ARGB8888: u32 = 0;
        pub const FORMAT_XRGB8888: u32 = 1;
        const pool_types = [_]?*const wl_interface{ &ShmPool.interface, null, null };
        const methods = [_]wl_message{
            .{ .name = "create_pool", .signature = "nhi", .types = &pool_types },
        };
        const events = [_]wl_message{
            .{ .name = "format", .signature = "u", .types = null },
        };
        pub const interface: wl_interface = .{
            .name = "wl_shm",
            .version = 1,
            .method_count = methods.len,
            .methods = &methods,
            .event_count = events.len,
            .events = &events,
        };
        pub fn createPool(self: *Shm, lib: *const LibWayland, fd: i32, size: i32) ?*ShmPool {
            var args = [_]wl_argument{ .{ .n = 0 }, .{ .h = fd }, .{ .i = size } };
            return @ptrCast(marshalConstructor(lib, self, 0, &ShmPool.interface, &args));
        }
        pub fn destroy(self: *Shm, lib: *const LibWayland) void {
            lib.proxy_destroy(@ptrCast(self));
        }
    };

    pub const ShmPool = opaque {
        const buf_types = [_]?*const wl_interface{ &Buffer.interface, null, null, null, null, null };
        const methods = [_]wl_message{
            .{ .name = "create_buffer", .signature = "niiiiu", .types = &buf_types },
            .{ .name = "destroy", .signature = "", .types = null },
            .{ .name = "resize", .signature = "i", .types = null },
        };
        pub const interface: wl_interface = .{
            .name = "wl_shm_pool",
            .version = 1,
            .method_count = methods.len,
            .methods = &methods,
            .event_count = 0,
            .events = null,
        };
        pub fn createBuffer(self: *ShmPool, lib: *const LibWayland, offset: i32, width: i32, height: i32, stride: i32, format: u32) ?*Buffer {
            var args = [_]wl_argument{
                .{ .n = 0 },
                .{ .i = offset },
                .{ .i = width },
                .{ .i = height },
                .{ .i = stride },
                .{ .u = format },
            };
            return @ptrCast(marshalConstructor(lib, self, 0, &Buffer.interface, &args));
        }
        pub fn destroy(self: *ShmPool, lib: *const LibWayland) void {
            marshalDestroy(lib, self, 1);
        }
    };

    pub const Buffer = opaque {
        const methods = [_]wl_message{
            .{ .name = "destroy", .signature = "", .types = null },
        };
        const events = [_]wl_message{
            .{ .name = "release", .signature = "", .types = null },
        };
        pub const interface: wl_interface = .{
            .name = "wl_buffer",
            .version = 1,
            .method_count = methods.len,
            .methods = &methods,
            .event_count = events.len,
            .events = &events,
        };
        pub fn destroy(self: *Buffer, lib: *const LibWayland) void {
            marshalDestroy(lib, self, 0);
        }
    };

    pub const Seat = opaque {
        pub const CAPABILITY_POINTER: u32 = 1;
        pub const CAPABILITY_KEYBOARD: u32 = 2;

        pub const Listener = extern struct {
            capabilities: *const fn (data: ?*anyopaque, seat: *Seat, capabilities: u32) callconv(.c) void,
            name: *const fn (data: ?*anyopaque, seat: *Seat, name: [*:0]const u8) callconv(.c) void,
        };
        const ptr_types = [_]?*const wl_interface{&Pointer.interface};
        const kbd_types = [_]?*const wl_interface{&Keyboard.interface};
        const methods = [_]wl_message{
            .{ .name = "get_pointer", .signature = "n", .types = &ptr_types },
            .{ .name = "get_keyboard", .signature = "n", .types = &kbd_types },
            .{ .name = "get_touch", .signature = "n", .types = null },
            .{ .name = "release", .signature = "", .types = null },
        };
        const events = [_]wl_message{
            .{ .name = "capabilities", .signature = "u", .types = null },
            .{ .name = "name", .signature = "s", .types = null },
        };
        pub const interface: wl_interface = .{
            .name = "wl_seat",
            .version = 7,
            .method_count = methods.len,
            .methods = &methods,
            .event_count = events.len,
            .events = &events,
        };
        pub fn addListener(self: *Seat, lib: *const LibWayland, listener: *const Listener, data: ?*anyopaque) void {
            _ = lib.proxy_add_listener(@ptrCast(self), @ptrCast(listener), data);
        }
        pub fn getPointer(self: *Seat, lib: *const LibWayland) ?*Pointer {
            var args = [_]wl_argument{.{ .n = 0 }};
            return @ptrCast(marshalConstructor(lib, self, 0, &Pointer.interface, &args));
        }
        pub fn getKeyboard(self: *Seat, lib: *const LibWayland) ?*Keyboard {
            var args = [_]wl_argument{.{ .n = 0 }};
            return @ptrCast(marshalConstructor(lib, self, 1, &Keyboard.interface, &args));
        }
        pub fn release(self: *Seat, lib: *const LibWayland) void {
            if (lib.proxy_get_version(@ptrCast(self)) >= 5) {
                marshalDestroy(lib, self, 3);
            } else {
                lib.proxy_destroy(@ptrCast(self));
            }
        }
    };

    pub const Pointer = opaque {
        pub const Listener = extern struct {
            enter: *const fn (data: ?*anyopaque, ptr: *Pointer, serial: u32, surface: ?*Surface, sx: wl_fixed_t, sy: wl_fixed_t) callconv(.c) void,
            leave: *const fn (data: ?*anyopaque, ptr: *Pointer, serial: u32, surface: ?*Surface) callconv(.c) void,
            motion: *const fn (data: ?*anyopaque, ptr: *Pointer, time: u32, sx: wl_fixed_t, sy: wl_fixed_t) callconv(.c) void,
            button: *const fn (data: ?*anyopaque, ptr: *Pointer, serial: u32, time: u32, button: u32, state: u32) callconv(.c) void,
            axis: *const fn (data: ?*anyopaque, ptr: *Pointer, time: u32, axis: u32, value: wl_fixed_t) callconv(.c) void,
            frame: *const fn (data: ?*anyopaque, ptr: *Pointer) callconv(.c) void,
            axis_source: *const fn (data: ?*anyopaque, ptr: *Pointer, axis_source: u32) callconv(.c) void,
            axis_stop: *const fn (data: ?*anyopaque, ptr: *Pointer, time: u32, axis: u32) callconv(.c) void,
            axis_discrete: *const fn (data: ?*anyopaque, ptr: *Pointer, axis: u32, discrete: i32) callconv(.c) void,
            axis_value120: *const fn (data: ?*anyopaque, ptr: *Pointer, axis: u32, value120: i32) callconv(.c) void,
        };
        const methods = [_]wl_message{
            .{ .name = "set_cursor", .signature = "u?oii", .types = null },
            .{ .name = "release", .signature = "", .types = null },
        };
        const enter_types = [_]?*const wl_interface{ null, &Surface.interface, null, null };
        const leave_types = [_]?*const wl_interface{ null, &Surface.interface };
        const events = [_]wl_message{
            .{ .name = "enter", .signature = "uoff", .types = &enter_types },
            .{ .name = "leave", .signature = "uo", .types = &leave_types },
            .{ .name = "motion", .signature = "uff", .types = null },
            .{ .name = "button", .signature = "uuuu", .types = null },
            .{ .name = "axis", .signature = "uuf", .types = null },
            .{ .name = "frame", .signature = "", .types = null },
            .{ .name = "axis_source", .signature = "u", .types = null },
            .{ .name = "axis_stop", .signature = "uu", .types = null },
            .{ .name = "axis_discrete", .signature = "ui", .types = null },
            .{ .name = "axis_value120", .signature = "ui", .types = null },
        };
        pub const interface: wl_interface = .{
            .name = "wl_pointer",
            .version = 8,
            .method_count = methods.len,
            .methods = &methods,
            .event_count = events.len,
            .events = &events,
        };
        pub fn addListener(self: *Pointer, lib: *const LibWayland, listener: *const Listener, data: ?*anyopaque) void {
            _ = lib.proxy_add_listener(@ptrCast(self), @ptrCast(listener), data);
        }
        pub fn release(self: *Pointer, lib: *const LibWayland) void {
            if (lib.proxy_get_version(@ptrCast(self)) >= 3) {
                marshalDestroy(lib, self, 1);
            } else {
                lib.proxy_destroy(@ptrCast(self));
            }
        }
    };

    pub const Keyboard = opaque {
        pub const Listener = extern struct {
            keymap: *const fn (data: ?*anyopaque, kbd: *Keyboard, format: u32, fd: i32, size: u32) callconv(.c) void,
            enter: *const fn (data: ?*anyopaque, kbd: *Keyboard, serial: u32, surface: ?*Surface, keys: *wl_array) callconv(.c) void,
            leave: *const fn (data: ?*anyopaque, kbd: *Keyboard, serial: u32, surface: ?*Surface) callconv(.c) void,
            key: *const fn (data: ?*anyopaque, kbd: *Keyboard, serial: u32, time: u32, key: u32, state: u32) callconv(.c) void,
            modifiers: *const fn (data: ?*anyopaque, kbd: *Keyboard, serial: u32, mods_depressed: u32, mods_latched: u32, mods_locked: u32, group: u32) callconv(.c) void,
            repeat_info: *const fn (data: ?*anyopaque, kbd: *Keyboard, rate: i32, delay: i32) callconv(.c) void,
        };
        const methods = [_]wl_message{
            .{ .name = "release", .signature = "", .types = null },
        };
        const enter_types = [_]?*const wl_interface{ null, &Surface.interface, null };
        const leave_types = [_]?*const wl_interface{ null, &Surface.interface };
        const events = [_]wl_message{
            .{ .name = "keymap", .signature = "uhu", .types = null },
            .{ .name = "enter", .signature = "uoa", .types = &enter_types },
            .{ .name = "leave", .signature = "uo", .types = &leave_types },
            .{ .name = "key", .signature = "uuuu", .types = null },
            .{ .name = "modifiers", .signature = "uuuuu", .types = null },
            .{ .name = "repeat_info", .signature = "ii", .types = null },
        };
        pub const interface: wl_interface = .{
            .name = "wl_keyboard",
            .version = 7,
            .method_count = methods.len,
            .methods = &methods,
            .event_count = events.len,
            .events = &events,
        };
        pub fn addListener(self: *Keyboard, lib: *const LibWayland, listener: *const Listener, data: ?*anyopaque) void {
            _ = lib.proxy_add_listener(@ptrCast(self), @ptrCast(listener), data);
        }
        pub fn release(self: *Keyboard, lib: *const LibWayland) void {
            if (lib.proxy_get_version(@ptrCast(self)) >= 3) {
                marshalDestroy(lib, self, 0);
            } else {
                lib.proxy_destroy(@ptrCast(self));
            }
        }
    };
};

pub const xdg = struct {
    pub const WmBase = opaque {
        pub const Listener = extern struct {
            ping: *const fn (data: ?*anyopaque, wm_base: *WmBase, serial: u32) callconv(.c) void,
        };
        const get_surface_types = [_]?*const wl_interface{ &Surface.interface, &wl.Surface.interface };
        const methods = [_]wl_message{
            .{ .name = "destroy", .signature = "", .types = null },
            .{ .name = "create_positioner", .signature = "n", .types = null },
            .{ .name = "get_xdg_surface", .signature = "no", .types = &get_surface_types },
            .{ .name = "pong", .signature = "u", .types = null },
        };
        const events = [_]wl_message{
            .{ .name = "ping", .signature = "u", .types = null },
        };
        pub const interface: wl_interface = .{
            .name = "xdg_wm_base",
            .version = 5,
            .method_count = methods.len,
            .methods = &methods,
            .event_count = events.len,
            .events = &events,
        };
        pub fn addListener(self: *WmBase, lib: *const LibWayland, listener: *const Listener, data: ?*anyopaque) void {
            _ = lib.proxy_add_listener(@ptrCast(self), @ptrCast(listener), data);
        }
        pub fn getXdgSurface(self: *WmBase, lib: *const LibWayland, surface: *wl.Surface) ?*Surface {
            var args = [_]wl_argument{ .{ .n = 0 }, .{ .o = surface } };
            return @ptrCast(marshalConstructor(lib, self, 2, &Surface.interface, &args));
        }
        pub fn pong(self: *WmBase, lib: *const LibWayland, serial: u32) void {
            var args = [_]wl_argument{.{ .u = serial }};
            marshalVoid(lib, self, 3, &args);
        }
        pub fn destroy(self: *WmBase, lib: *const LibWayland) void {
            marshalDestroy(lib, self, 0);
        }
    };

    pub const Surface = opaque {
        pub const Listener = extern struct {
            configure: *const fn (data: ?*anyopaque, xdg_surface: *Surface, serial: u32) callconv(.c) void,
        };
        const toplevel_types = [_]?*const wl_interface{&Toplevel.interface};
        const methods = [_]wl_message{
            .{ .name = "destroy", .signature = "", .types = null },
            .{ .name = "get_toplevel", .signature = "n", .types = &toplevel_types },
            .{ .name = "get_popup", .signature = "n?oo", .types = null },
            .{ .name = "set_window_geometry", .signature = "iiii", .types = null },
            .{ .name = "ack_configure", .signature = "u", .types = null },
        };
        const events = [_]wl_message{
            .{ .name = "configure", .signature = "u", .types = null },
        };
        pub const interface: wl_interface = .{
            .name = "xdg_surface",
            .version = 5,
            .method_count = methods.len,
            .methods = &methods,
            .event_count = events.len,
            .events = &events,
        };
        pub fn addListener(self: *Surface, lib: *const LibWayland, listener: *const Listener, data: ?*anyopaque) void {
            _ = lib.proxy_add_listener(@ptrCast(self), @ptrCast(listener), data);
        }
        pub fn getToplevel(self: *Surface, lib: *const LibWayland) ?*Toplevel {
            var args = [_]wl_argument{.{ .n = 0 }};
            return @ptrCast(marshalConstructor(lib, self, 1, &Toplevel.interface, &args));
        }
        pub fn setWindowGeometry(self: *Surface, lib: *const LibWayland, x: i32, y: i32, w: i32, h: i32) void {
            var args = [_]wl_argument{ .{ .i = x }, .{ .i = y }, .{ .i = w }, .{ .i = h } };
            marshalVoid(lib, self, 3, &args);
        }
        pub fn ackConfigure(self: *Surface, lib: *const LibWayland, serial: u32) void {
            var args = [_]wl_argument{.{ .u = serial }};
            marshalVoid(lib, self, 4, &args);
        }
        pub fn destroy(self: *Surface, lib: *const LibWayland) void {
            marshalDestroy(lib, self, 0);
        }
    };

    pub const Toplevel = opaque {
        pub const Listener = extern struct {
            configure: *const fn (data: ?*anyopaque, toplevel: *Toplevel, width: i32, height: i32, states: *wl_array) callconv(.c) void,
            close: *const fn (data: ?*anyopaque, toplevel: *Toplevel) callconv(.c) void,
            configure_bounds: *const fn (data: ?*anyopaque, toplevel: *Toplevel, width: i32, height: i32) callconv(.c) void,
            wm_capabilities: *const fn (data: ?*anyopaque, toplevel: *Toplevel, capabilities: *wl_array) callconv(.c) void,
        };
        const parent_types = [_]?*const wl_interface{&Toplevel.interface};
        const methods = [_]wl_message{
            .{ .name = "destroy", .signature = "", .types = null },
            .{ .name = "set_parent", .signature = "?o", .types = &parent_types },
            .{ .name = "set_title", .signature = "s", .types = null },
            .{ .name = "set_app_id", .signature = "s", .types = null },
            .{ .name = "show_window_menu", .signature = "ouii", .types = null },
            .{ .name = "move", .signature = "ou", .types = null },
            .{ .name = "resize", .signature = "ouu", .types = null },
            .{ .name = "set_max_size", .signature = "ii", .types = null },
            .{ .name = "set_min_size", .signature = "ii", .types = null },
        };
        const events = [_]wl_message{
            .{ .name = "configure", .signature = "iia", .types = null },
            .{ .name = "close", .signature = "", .types = null },
            .{ .name = "configure_bounds", .signature = "ii", .types = null },
            .{ .name = "wm_capabilities", .signature = "a", .types = null },
        };
        pub const interface: wl_interface = .{
            .name = "xdg_toplevel",
            .version = 5,
            .method_count = methods.len,
            .methods = &methods,
            .event_count = events.len,
            .events = &events,
        };
        pub fn addListener(self: *Toplevel, lib: *const LibWayland, listener: *const Listener, data: ?*anyopaque) void {
            _ = lib.proxy_add_listener(@ptrCast(self), @ptrCast(listener), data);
        }
        pub fn setParent(self: *Toplevel, lib: *const LibWayland, parent: ?*Toplevel) void {
            var args = [_]wl_argument{.{ .o = parent }};
            marshalVoid(lib, self, 1, &args);
        }
        pub fn setTitle(self: *Toplevel, lib: *const LibWayland, title: [*:0]const u8) void {
            var args = [_]wl_argument{.{ .s = title }};
            marshalVoid(lib, self, 2, &args);
        }
        pub fn setAppId(self: *Toplevel, lib: *const LibWayland, app_id: [*:0]const u8) void {
            var args = [_]wl_argument{.{ .s = app_id }};
            marshalVoid(lib, self, 3, &args);
        }
        pub fn move(self: *Toplevel, lib: *const LibWayland, seat: *wl.Seat, serial: u32) void {
            var args = [_]wl_argument{ .{ .o = seat }, .{ .u = serial } };
            marshalVoid(lib, self, 5, &args);
        }
        pub fn resize(self: *Toplevel, lib: *const LibWayland, seat: *wl.Seat, serial: u32, edges: u32) void {
            var args = [_]wl_argument{ .{ .o = seat }, .{ .u = serial }, .{ .u = edges } };
            marshalVoid(lib, self, 6, &args);
        }
        pub fn setMaxSize(self: *Toplevel, lib: *const LibWayland, width: i32, height: i32) void {
            var args = [_]wl_argument{ .{ .i = width }, .{ .i = height } };
            marshalVoid(lib, self, 7, &args);
        }
        pub fn setMinSize(self: *Toplevel, lib: *const LibWayland, width: i32, height: i32) void {
            var args = [_]wl_argument{ .{ .i = width }, .{ .i = height } };
            marshalVoid(lib, self, 8, &args);
        }
        pub fn destroy(self: *Toplevel, lib: *const LibWayland) void {
            marshalDestroy(lib, self, 0);
        }
    };

    pub const ActivationV1 = opaque {
        const methods = [_]wl_message{
            .{ .name = "destroy", .signature = "", .types = null },
            .{ .name = "get_activation_token", .signature = "n", .types = null },
            .{ .name = "activate", .signature = "so", .types = null },
        };
        pub const interface: wl_interface = .{
            .name = "xdg_activation_v1",
            .version = 1,
            .method_count = methods.len,
            .methods = &methods,
            .event_count = 0,
            .events = null,
        };
        pub fn activate(self: *ActivationV1, lib: *const LibWayland, token: [*:0]const u8, surface: *wl.Surface) void {
            var args = [_]wl_argument{ .{ .s = token }, .{ .o = surface } };
            marshalVoid(lib, self, 2, &args);
        }
        pub fn destroy(self: *ActivationV1, lib: *const LibWayland) void {
            marshalDestroy(lib, self, 0);
        }
    };
};

pub const zxdg = struct {
    pub const DecorationManagerV1 = opaque {
        const dec_types = [_]?*const wl_interface{ &ToplevelDecorationV1.interface, &xdg.Toplevel.interface };
        const methods = [_]wl_message{
            .{ .name = "destroy", .signature = "", .types = null },
            .{ .name = "get_toplevel_decoration", .signature = "no", .types = &dec_types },
        };
        pub const interface: wl_interface = .{
            .name = "zxdg_decoration_manager_v1",
            .version = 1,
            .method_count = methods.len,
            .methods = &methods,
            .event_count = 0,
            .events = null,
        };
        pub fn getToplevelDecoration(self: *DecorationManagerV1, lib: *const LibWayland, toplevel: *xdg.Toplevel) ?*ToplevelDecorationV1 {
            var args = [_]wl_argument{ .{ .n = 0 }, .{ .o = toplevel } };
            return @ptrCast(marshalConstructor(lib, self, 1, &ToplevelDecorationV1.interface, &args));
        }
        pub fn destroy(self: *DecorationManagerV1, lib: *const LibWayland) void {
            marshalDestroy(lib, self, 0);
        }
    };

    pub const ToplevelDecorationV1 = opaque {
        pub const MODE_CLIENT_SIDE: u32 = 1;
        pub const MODE_SERVER_SIDE: u32 = 2;
        pub const Listener = extern struct {
            configure: *const fn (data: ?*anyopaque, dec: *ToplevelDecorationV1, mode: u32) callconv(.c) void,
        };
        const methods = [_]wl_message{
            .{ .name = "destroy", .signature = "", .types = null },
            .{ .name = "set_mode", .signature = "u", .types = null },
            .{ .name = "unset_mode", .signature = "", .types = null },
        };
        const events = [_]wl_message{
            .{ .name = "configure", .signature = "u", .types = null },
        };
        pub const interface: wl_interface = .{
            .name = "zxdg_toplevel_decoration_v1",
            .version = 1,
            .method_count = methods.len,
            .methods = &methods,
            .event_count = events.len,
            .events = &events,
        };
        pub fn addListener(self: *ToplevelDecorationV1, lib: *const LibWayland, listener: *const Listener, data: ?*anyopaque) void {
            _ = lib.proxy_add_listener(@ptrCast(self), @ptrCast(listener), data);
        }
        pub fn setMode(self: *ToplevelDecorationV1, lib: *const LibWayland, mode: u32) void {
            var args = [_]wl_argument{.{ .u = mode }};
            marshalVoid(lib, self, 1, &args);
        }
        pub fn destroy(self: *ToplevelDecorationV1, lib: *const LibWayland) void {
            marshalDestroy(lib, self, 0);
        }
    };
};

pub const zwp = struct {
    pub const RelativePointerManagerV1 = opaque {
        const rel_types = [_]?*const wl_interface{ &RelativePointerV1.interface, &wl.Pointer.interface };
        const methods = [_]wl_message{
            .{ .name = "destroy", .signature = "", .types = null },
            .{ .name = "get_relative_pointer", .signature = "no", .types = &rel_types },
        };
        pub const interface: wl_interface = .{
            .name = "zwp_relative_pointer_manager_v1",
            .version = 1,
            .method_count = methods.len,
            .methods = &methods,
            .event_count = 0,
            .events = null,
        };
        pub fn getRelativePointer(self: *RelativePointerManagerV1, lib: *const LibWayland, pointer: *wl.Pointer) ?*RelativePointerV1 {
            var args = [_]wl_argument{ .{ .n = 0 }, .{ .o = pointer } };
            return @ptrCast(marshalConstructor(lib, self, 1, &RelativePointerV1.interface, &args));
        }
        pub fn destroy(self: *RelativePointerManagerV1, lib: *const LibWayland) void {
            marshalDestroy(lib, self, 0);
        }
    };

    pub const RelativePointerV1 = opaque {
        pub const Listener = extern struct {
            relative_motion: *const fn (
                data: ?*anyopaque,
                rel: *RelativePointerV1,
                utime_hi: u32,
                utime_lo: u32,
                dx: wl_fixed_t,
                dy: wl_fixed_t,
                dx_unaccel: wl_fixed_t,
                dy_unaccel: wl_fixed_t,
            ) callconv(.c) void,
        };
        const methods = [_]wl_message{
            .{ .name = "destroy", .signature = "", .types = null },
        };
        const events = [_]wl_message{
            .{ .name = "relative_motion", .signature = "uuffff", .types = null },
        };
        pub const interface: wl_interface = .{
            .name = "zwp_relative_pointer_v1",
            .version = 1,
            .method_count = methods.len,
            .methods = &methods,
            .event_count = events.len,
            .events = &events,
        };
        pub fn addListener(self: *RelativePointerV1, lib: *const LibWayland, listener: *const Listener, data: ?*anyopaque) void {
            _ = lib.proxy_add_listener(@ptrCast(self), @ptrCast(listener), data);
        }
        pub fn destroy(self: *RelativePointerV1, lib: *const LibWayland) void {
            marshalDestroy(lib, self, 0);
        }
    };

    pub const TextInputManagerV3 = opaque {
        const ti_types = [_]?*const wl_interface{ &TextInputV3.interface, &wl.Seat.interface };
        const methods = [_]wl_message{
            .{ .name = "destroy", .signature = "", .types = null },
            .{ .name = "get_text_input", .signature = "no", .types = &ti_types },
        };
        pub const interface: wl_interface = .{
            .name = "zwp_text_input_manager_v3",
            .version = 1,
            .method_count = methods.len,
            .methods = &methods,
            .event_count = 0,
            .events = null,
        };
        pub fn getTextInput(self: *TextInputManagerV3, lib: *const LibWayland, seat: *wl.Seat) ?*TextInputV3 {
            var args = [_]wl_argument{ .{ .n = 0 }, .{ .o = seat } };
            return @ptrCast(marshalConstructor(lib, self, 1, &TextInputV3.interface, &args));
        }
        pub fn destroy(self: *TextInputManagerV3, lib: *const LibWayland) void {
            marshalDestroy(lib, self, 0);
        }
    };

    pub const TextInputV3 = opaque {
        pub const Listener = extern struct {
            enter: *const fn (data: ?*anyopaque, ti: *TextInputV3, surface: ?*wl.Surface) callconv(.c) void,
            leave: *const fn (data: ?*anyopaque, ti: *TextInputV3, surface: ?*wl.Surface) callconv(.c) void,
            preedit_string: *const fn (data: ?*anyopaque, ti: *TextInputV3, text: ?[*:0]const u8, cursor_begin: i32, cursor_end: i32) callconv(.c) void,
            commit_string: *const fn (data: ?*anyopaque, ti: *TextInputV3, text: ?[*:0]const u8) callconv(.c) void,
            delete_surrounding_text: *const fn (data: ?*anyopaque, ti: *TextInputV3, before_length: u32, after_length: u32) callconv(.c) void,
            done: *const fn (data: ?*anyopaque, ti: *TextInputV3, serial: u32) callconv(.c) void,
        };
        const methods = [_]wl_message{
            .{ .name = "destroy", .signature = "", .types = null },
            .{ .name = "enable", .signature = "", .types = null },
            .{ .name = "disable", .signature = "", .types = null },
            .{ .name = "set_surrounding_text", .signature = "sii", .types = null },
            .{ .name = "set_text_change_cause", .signature = "u", .types = null },
            .{ .name = "set_content_type", .signature = "uu", .types = null },
            .{ .name = "set_cursor_rectangle", .signature = "iiii", .types = null },
            .{ .name = "commit", .signature = "", .types = null },
        };
        const enter_types = [_]?*const wl_interface{&wl.Surface.interface};
        const events = [_]wl_message{
            .{ .name = "enter", .signature = "o", .types = &enter_types },
            .{ .name = "leave", .signature = "o", .types = &enter_types },
            .{ .name = "preedit_string", .signature = "?sii", .types = null },
            .{ .name = "commit_string", .signature = "?s", .types = null },
            .{ .name = "delete_surrounding_text", .signature = "uu", .types = null },
            .{ .name = "done", .signature = "u", .types = null },
        };
        pub const interface: wl_interface = .{
            .name = "zwp_text_input_v3",
            .version = 1,
            .method_count = methods.len,
            .methods = &methods,
            .event_count = events.len,
            .events = &events,
        };
        pub fn addListener(self: *TextInputV3, lib: *const LibWayland, listener: *const Listener, data: ?*anyopaque) void {
            _ = lib.proxy_add_listener(@ptrCast(self), @ptrCast(listener), data);
        }
        pub fn enable(self: *TextInputV3, lib: *const LibWayland) void {
            marshalVoid(lib, self, 1, &.{});
        }
        pub fn disable(self: *TextInputV3, lib: *const LibWayland) void {
            marshalVoid(lib, self, 2, &.{});
        }
        pub fn commit(self: *TextInputV3, lib: *const LibWayland) void {
            marshalVoid(lib, self, 7, &.{});
        }
        pub fn destroy(self: *TextInputV3, lib: *const LibWayland) void {
            marshalDestroy(lib, self, 0);
        }
    };
};

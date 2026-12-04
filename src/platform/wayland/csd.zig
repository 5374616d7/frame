const std = @import("std");
const abi = @import("abi.zig");
const protocols = @import("protocols.zig");

const LibWayland = abi.LibWayland;
const wl = protocols.wl;

pub const TITLEBAR_HEIGHT: i32 = 28;
const CLOSE_BTN_SIZE: i32 = 14;
const CLOSE_BTN_MARGIN: i32 = 8;

/// Minimal built-in SHM titlebar subsurface for Wayland Client-Side Decorations (CSD).
/// Leaves the main application wl_surface untouched for Vulkan/wgpu/EGL.
pub const CsdFallback = struct {
    lib: *const LibWayland,
    shm: *wl.Shm,
    surface: *wl.Surface,
    subsurface: *wl.Subsurface,
    buffer: ?*wl.Buffer = null,
    pool: ?*wl.ShmPool = null,
    fd: ?std.posix.fd_t = null,
    mapped: ?[]align(std.heap.page_size_min) u8 = null,
    width: u32 = 0,
    active: bool = false,

    pub fn init(
        lib: *const LibWayland,
        compositor: *wl.Compositor,
        subcompositor: *wl.Subcompositor,
        shm: *wl.Shm,
        parent_surface: *wl.Surface,
    ) !CsdFallback {
        const surface = compositor.createSurface(lib) orelse return error.WaylandObjectCreationFailed;
        errdefer surface.destroy(lib);

        const subsurface = subcompositor.getSubsurface(lib, surface, parent_surface) orelse return error.WaylandObjectCreationFailed;
        subsurface.setPosition(lib, 0, -TITLEBAR_HEIGHT);
        subsurface.setDesync(lib);

        return .{
            .lib = lib,
            .shm = shm,
            .surface = surface,
            .subsurface = subsurface,
        };
    }

    pub fn deinit(self: *CsdFallback) void {
        self.destroyBuffer();
        self.subsurface.destroy(self.lib);
        self.surface.destroy(self.lib);
        self.* = undefined;
    }

    pub fn setVisible(self: *CsdFallback, visible: bool, width: u32) void {
        if (!visible) {
            if (self.active) {
                self.surface.attach(self.lib, null, 0, 0);
                self.surface.commit(self.lib);
                self.active = false;
            }
            return;
        }
        self.active = true;
        self.resize(width);
    }

    pub fn resize(self: *CsdFallback, width: u32) void {
        if (!self.active or width == 0) return;
        if (self.width == width and self.buffer != null) return;

        self.destroyBuffer();

        const w: i32 = @intCast(width);
        const h: i32 = TITLEBAR_HEIGHT;
        const stride: i32 = w * 4;
        const size: usize = @intCast(stride * h);

        const fd = std.posix.memfd_create("frame-csd", 0) catch return;
        if (std.os.linux.errno(std.os.linux.ftruncate(fd, @intCast(size))) != .SUCCESS) {
            _ = std.os.linux.close(fd);
            return;
        }

        const mapped = std.posix.mmap(
            null,
            size,
            .{ .READ = true, .WRITE = true },
            .{ .TYPE = .SHARED },
            fd,
            0,
        ) catch {
            _ = std.os.linux.close(fd);
            return;
        };

        const pool = self.shm.createPool(self.lib, fd, @intCast(size)) orelse {
            std.posix.munmap(mapped);
            _ = std.os.linux.close(fd);
            return;
        };

        const buffer = pool.createBuffer(self.lib, 0, w, h, stride, wl.Shm.FORMAT_ARGB8888) orelse {
            pool.destroy(self.lib);
            std.posix.munmap(mapped);
            _ = std.os.linux.close(fd);
            return;
        };

        self.fd = fd;
        self.mapped = mapped;
        self.pool = pool;
        self.buffer = buffer;
        self.width = width;

        self.paint();
        self.surface.attach(self.lib, buffer, 0, 0);
        self.surface.damage(self.lib, 0, 0, w, h);
        self.surface.commit(self.lib);
    }

    pub fn isCloseButtonHit(self: *const CsdFallback, x: f64, y: f64) bool {
        if (!self.active or self.width == 0) return false;
        const w: f64 = @floatFromInt(self.width);
        const btn_x0 = w - @as(f64, @floatFromInt(CLOSE_BTN_MARGIN + CLOSE_BTN_SIZE));
        const btn_x1 = w - @as(f64, @floatFromInt(CLOSE_BTN_MARGIN));
        const btn_y0: f64 = @floatFromInt(@divTrunc(TITLEBAR_HEIGHT - CLOSE_BTN_SIZE, 2));
        const btn_y1: f64 = btn_y0 + @as(f64, @floatFromInt(CLOSE_BTN_SIZE));
        return x >= btn_x0 and x <= btn_x1 and y >= btn_y0 and y <= btn_y1;
    }

    fn paint(self: *CsdFallback) void {
        const mem = self.mapped orelse return;
        const pixels: [*]u32 = @ptrCast(@alignCast(mem.ptr));
        const w: usize = self.width;
        const h: usize = @intCast(TITLEBAR_HEIGHT);

        const bg: u32 = 0xFF282C34;
        const border: u32 = 0xFF3E4451;
        const close_col: u32 = 0xFFE06C75;

        const btn_x0: usize = if (w > @as(usize, CLOSE_BTN_MARGIN + CLOSE_BTN_SIZE))
            w - @as(usize, CLOSE_BTN_MARGIN + CLOSE_BTN_SIZE)
        else
            w;
        const btn_x1: usize = if (w > @as(usize, CLOSE_BTN_MARGIN))
            w - @as(usize, CLOSE_BTN_MARGIN)
        else
            w;
        const btn_y0: usize = @intCast(@divTrunc(TITLEBAR_HEIGHT - CLOSE_BTN_SIZE, 2));
        const btn_y1: usize = btn_y0 + @as(usize, CLOSE_BTN_SIZE);

        var y: usize = 0;
        while (y < h) : (y += 1) {
            var x: usize = 0;
            while (x < w) : (x += 1) {
                var col = if (y == h - 1) border else bg;
                if (x >= btn_x0 and x < btn_x1 and y >= btn_y0 and y < btn_y1) {
                    col = close_col;
                }
                pixels[y * w + x] = col;
            }
        }
    }

    fn destroyBuffer(self: *CsdFallback) void {
        if (self.buffer) |b| b.destroy(self.lib);
        if (self.pool) |p| p.destroy(self.lib);
        if (self.mapped) |m| std.posix.munmap(m);
        if (self.fd) |f| _ = std.os.linux.close(f);
        self.buffer = null;
        self.pool = null;
        self.mapped = null;
        self.fd = null;
        self.width = 0;
    }
};

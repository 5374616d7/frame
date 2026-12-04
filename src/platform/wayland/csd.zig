const std = @import("std");
const abi = @import("abi.zig");
const protocols = @import("protocols.zig");

const LibWayland = abi.LibWayland;
const wl = protocols.wl;
const xdg = protocols.xdg;

pub const TITLEBAR_HEIGHT: i32 = 28;
const CLOSE_BTN_SIZE: i32 = 14;
const CLOSE_BTN_MARGIN: i32 = 8;
const EDGE_HIT_PX: f64 = 5.0;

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
    title_buf: [64]u8 = @splat(0),
    title_len: u8 = 0,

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

    pub fn setTitle(self: *CsdFallback, title: []const u8) void {
        const n = @min(title.len, self.title_buf.len);
        @memcpy(self.title_buf[0..n], title[0..n]);
        self.title_len = @intCast(n);
        if (self.active and self.buffer != null and self.width > 0) {
            self.paint();
            self.surface.attach(self.lib, self.buffer, 0, 0);
            self.surface.damage(self.lib, 0, 0, @intCast(self.width), TITLEBAR_HEIGHT);
            self.surface.commit(self.lib);
        }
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

    pub fn resizeEdgeHit(self: *const CsdFallback, x: f64, y: f64) ?u32 {
        if (!self.active or self.width == 0) return null;
        const w: f64 = @floatFromInt(self.width);
        const top = y < EDGE_HIT_PX;
        const left = x < EDGE_HIT_PX;
        const right = x >= w - EDGE_HIT_PX;
        if (top and left) return xdg.Toplevel.RESIZE_EDGE_TOP_LEFT;
        if (top and right) return xdg.Toplevel.RESIZE_EDGE_TOP_RIGHT;
        if (top) return xdg.Toplevel.RESIZE_EDGE_TOP;
        if (left) return xdg.Toplevel.RESIZE_EDGE_LEFT;
        if (right) return xdg.Toplevel.RESIZE_EDGE_RIGHT;
        return null;
    }

    fn paint(self: *CsdFallback) void {
        const mem = self.mapped orelse return;
        const pixels: [*]u32 = @ptrCast(@alignCast(mem.ptr));
        const w: usize = self.width;
        const h: usize = @intCast(TITLEBAR_HEIGHT);

        const bg: u32 = 0xFF282C34;
        const border: u32 = 0xFF3E4451;
        const close_col: u32 = 0xFFE06C75;
        const text_col: u32 = 0xFFABB2BF;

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

        // Draw minimal 5x7 title text
        const title = self.title_buf[0..self.title_len];
        var pen_x: usize = 10;
        const pen_y: usize = 10;
        for (title) |ch| {
            if (pen_x + 6 >= btn_x0) break;
            const glyph = glyph5x7(ch);
            for (0..7) |row| {
                const bits = glyph[row];
                for (0..5) |col_i| {
                    if ((bits & (@as(u5, 1) << @intCast(4 - col_i))) != 0) {
                        pixels[(pen_y + row) * w + (pen_x + col_i)] = text_col;
                    }
                }
            }
            pen_x += 6;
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

fn glyph5x7(ch_in: u8) [7]u5 {
    const ch = std.ascii.toUpper(ch_in);
    return switch (ch) {
        'A' => .{ 0b01110, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001 },
        'B' => .{ 0b11110, 0b10001, 0b10001, 0b11110, 0b10001, 0b10001, 0b11110 },
        'C' => .{ 0b01110, 0b10001, 0b10000, 0b10000, 0b10000, 0b10001, 0b01110 },
        'D' => .{ 0b11100, 0b10010, 0b10001, 0b10001, 0b10001, 0b10010, 0b11100 },
        'E' => .{ 0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b11111 },
        'F' => .{ 0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b10000 },
        'G' => .{ 0b01110, 0b10001, 0b10000, 0b10111, 0b10001, 0b10001, 0b01110 },
        'H' => .{ 0b10001, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001 },
        'I' => .{ 0b01110, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110 },
        'J' => .{ 0b00111, 0b00010, 0b00010, 0b00010, 0b10010, 0b10010, 0b01100 },
        'K' => .{ 0b10001, 0b10010, 0b10100, 0b11000, 0b10100, 0b10010, 0b10001 },
        'L' => .{ 0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b11111 },
        'M' => .{ 0b10001, 0b11011, 0b10101, 0b10101, 0b10001, 0b10001, 0b10001 },
        'N' => .{ 0b10001, 0b11001, 0b10101, 0b10011, 0b10001, 0b10001, 0b10001 },
        'O' => .{ 0b01110, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110 },
        'P' => .{ 0b11110, 0b10001, 0b10001, 0b11110, 0b10000, 0b10000, 0b10000 },
        'Q' => .{ 0b01110, 0b10001, 0b10001, 0b10001, 0b10101, 0b10010, 0b01101 },
        'R' => .{ 0b11110, 0b10001, 0b10001, 0b11110, 0b10100, 0b10010, 0b10001 },
        'S' => .{ 0b01111, 0b10000, 0b10000, 0b01110, 0b00001, 0b00001, 0b11110 },
        'T' => .{ 0b11111, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100 },
        'U' => .{ 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110 },
        'V' => .{ 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01010, 0b00100 },
        'W' => .{ 0b10001, 0b10001, 0b10001, 0b10101, 0b10101, 0b11011, 0b10001 },
        'X' => .{ 0b10001, 0b10001, 0b01010, 0b00100, 0b01010, 0b10001, 0b10001 },
        'Y' => .{ 0b10001, 0b10001, 0b01010, 0b00100, 0b00100, 0b00100, 0b00100 },
        'Z' => .{ 0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b10000, 0b11111 },
        '0' => .{ 0b01110, 0b10011, 0b10101, 0b10101, 0b11001, 0b10001, 0b01110 },
        '1' => .{ 0b00100, 0b01100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110 },
        '2' => .{ 0b01110, 0b10001, 0b00001, 0b00110, 0b01000, 0b10000, 0b11111 },
        '3' => .{ 0b11110, 0b00001, 0b00001, 0b01110, 0b00001, 0b00001, 0b11110 },
        '4' => .{ 0b00010, 0b00110, 0b01010, 0b10010, 0b11111, 0b00010, 0b00010 },
        '5' => .{ 0b11111, 0b10000, 0b11110, 0b00001, 0b00001, 0b10001, 0b01110 },
        '6' => .{ 0b01110, 0b10000, 0b10000, 0b11110, 0b10001, 0b10001, 0b01110 },
        '7' => .{ 0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b01000, 0b01000 },
        '8' => .{ 0b01110, 0b10001, 0b10001, 0b01110, 0b10001, 0b10001, 0b01110 },
        '9' => .{ 0b01110, 0b10001, 0b10001, 0b01111, 0b00001, 0b00001, 0b01110 },
        '_' => .{ 0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b11111 },
        '-' => .{ 0b00000, 0b00000, 0b00000, 0b11111, 0b00000, 0b00000, 0b00000 },
        '.' => .{ 0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b01100, 0b01100 },
        ':' => .{ 0b00000, 0b01100, 0b01100, 0b00000, 0b01100, 0b01100, 0b00000 },
        ' ' => .{ 0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b00000 },
        else => .{ 0b11111, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b11111 },
    };
}

const std = @import("std");
const frame = @import("frame");

fn edge(ax: f32, ay: f32, bx: f32, by: f32, px: f32, py: f32) f32 {
    return (px - ax) * (by - ay) - (py - ay) * (bx - ax);
}

fn drawTriangle(pixels: [*]u32, width: u32, height: u32) void {
    const w: usize = width;
    const h: usize = height;
    const wf: f32 = @floatFromInt(width);
    const hf: f32 = @floatFromInt(height);

    const ax = wf * 0.5;
    const ay = hf * 0.18;
    const bx = wf * 0.82;
    const by = hf * 0.82;
    const cx = wf * 0.18;
    const cy = hf * 0.82;

    const area = edge(ax, ay, bx, by, cx, cy);
    const bg: u32 = 0xFF181A1F;

    var y: usize = 0;
    while (y < h) : (y += 1) {
        const py: f32 = @as(f32, @floatFromInt(y)) + 0.5;
        var x: usize = 0;
        while (x < w) : (x += 1) {
            const px: f32 = @as(f32, @floatFromInt(x)) + 0.5;
            const w0 = edge(bx, by, cx, cy, px, py);
            const w1 = edge(cx, cy, ax, ay, px, py);
            const w2 = edge(ax, ay, bx, by, px, py);

            if ((w0 >= 0 and w1 >= 0 and w2 >= 0) or (w0 <= 0 and w1 <= 0 and w2 <= 0)) {
                const u = @abs(w0 / area);
                const v = @abs(w1 / area);
                const l = @abs(w2 / area);
                const r: u32 = @intFromFloat(@min(u * 255.0, 255.0));
                const g: u32 = @intFromFloat(@min(v * 255.0, 255.0));
                const b: u32 = @intFromFloat(@min(l * 255.0, 255.0));
                pixels[y * w + x] = (0xFF << 24) | (r << 16) | (g << 8) | b;
            } else {
                pixels[y * w + x] = bg;
            }
        }
    }
}

const WaylandPainter = struct {
    lib: *const frame.wayland.abi.LibWayland,
    shm: *frame.wayland.wl.Shm,
    surface: *frame.wayland.wl.Surface,
    pool: ?*frame.wayland.wl.ShmPool = null,
    buffer: ?*frame.wayland.wl.Buffer = null,
    fd: ?std.posix.fd_t = null,
    mapped: ?[]align(std.heap.page_size_min) u8 = null,
    width: u32 = 0,
    height: u32 = 0,

    fn deinit(self: *WaylandPainter) void {
        self.destroyBuffer();
    }

    fn draw(self: *WaylandPainter, width: u32, height: u32) void {
        if (width == 0 or height == 0) return;
        if (self.width != width or self.height != height or self.buffer == null) {
            self.recreateBuffer(width, height) catch return;
        }
        const mem = self.mapped orelse return;
        const buf = self.buffer orelse return;

        drawTriangle(@ptrCast(@alignCast(mem.ptr)), width, height);
        self.surface.attach(self.lib, buf, 0, 0);
        self.surface.damage(self.lib, 0, 0, @intCast(width), @intCast(height));
        self.surface.commit(self.lib);
    }

    fn recreateBuffer(self: *WaylandPainter, width: u32, height: u32) !void {
        self.destroyBuffer();

        const w: i32 = @intCast(width);
        const h: i32 = @intCast(height);
        const size: usize = @intCast(w * 4 * h);

        const fd = try std.posix.memfd_create("frame-shm-draw", 0);
        errdefer _ = std.os.linux.close(fd);
        if (std.os.linux.errno(std.os.linux.ftruncate(fd, @intCast(size))) != .SUCCESS) {
            return error.TruncateFailed;
        }

        const mapped = try std.posix.mmap(null, size, .{ .READ = true, .WRITE = true }, .{ .TYPE = .SHARED }, fd, 0);
        errdefer std.posix.munmap(mapped);

        const pool = self.shm.createPool(self.lib, fd, @intCast(size)) orelse return error.ShmPoolFailed;
        errdefer pool.destroy(self.lib);

        const buffer = pool.createBuffer(self.lib, 0, w, h, w * 4, frame.wayland.wl.Shm.FORMAT_ARGB8888) orelse return error.ShmBufferFailed;

        self.fd = fd;
        self.mapped = mapped;
        self.pool = pool;
        self.buffer = buffer;
        self.width = width;
        self.height = height;
    }

    fn destroyBuffer(self: *WaylandPainter) void {
        if (self.buffer) |b| b.destroy(self.lib);
        if (self.pool) |p| p.destroy(self.lib);
        if (self.mapped) |m| std.posix.munmap(m);
        if (self.fd) |f| _ = std.os.linux.close(f);
        self.buffer = null;
        self.pool = null;
        self.mapped = null;
        self.fd = null;
        self.width = 0;
        self.height = 0;
    }
};

const X11Painter = struct {
    allocator: std.mem.Allocator,
    lib: *const frame.x11.xcb.LibXcb,
    conn: *frame.x11.xcb.connection_t,
    window: frame.x11.xcb.window_t,
    depth: u8,
    gc: frame.x11.xcb.gcontext_t,
    pixels: []u32 = &.{},

    fn init(
        allocator: std.mem.Allocator,
        x11_disp: *frame.x11.X11Display,
        x11_win: *frame.x11.X11Window,
    ) X11Painter {
        const gc = x11_disp.lib.generate_id(x11_disp.connection);
        _ = x11_disp.lib.create_gc(x11_disp.connection, gc, x11_win.window, 0, null);
        return .{
            .allocator = allocator,
            .lib = &x11_disp.lib,
            .conn = x11_disp.connection,
            .window = x11_win.window,
            .depth = x11_disp.screen.root_depth,
            .gc = gc,
        };
    }

    fn deinit(self: *X11Painter) void {
        _ = self.lib.free_gc(self.conn, self.gc);
        if (self.pixels.len > 0) self.allocator.free(self.pixels);
    }

    fn draw(self: *X11Painter, width: u32, height: u32) void {
        if (width == 0 or height == 0) return;
        const count: usize = @as(usize, width) * @as(usize, height);
        if (self.pixels.len != count) {
            if (self.pixels.len > 0) self.allocator.free(self.pixels);
            self.pixels = self.allocator.alloc(u32, count) catch return;
        }
        drawTriangle(self.pixels.ptr, width, height);
        const bytes: [*]const u8 = @ptrCast(self.pixels.ptr);
        _ = self.lib.put_image(
            self.conn,
            frame.x11.xcb.IMAGE_FORMAT_Z_PIXMAP,
            self.window,
            self.gc,
            @intCast(@min(width, 0xFFFF)),
            @intCast(@min(height, 0xFFFF)),
            0,
            0,
            0,
            self.depth,
            @intCast(count * 4),
            bytes,
        );
        _ = self.lib.flush(self.conn);
    }
};

const Painter = union(enum) {
    wayland: WaylandPainter,
    x11: X11Painter,
    none,

    fn draw(self: *Painter, width: u32, height: u32) void {
        switch (self.*) {
            .wayland => |*w| w.draw(width, height),
            .x11 => |*x| x.draw(width, height),
            .none => {},
        }
    }

    fn deinit(self: *Painter) void {
        switch (self.*) {
            .wayland => |*w| w.deinit(),
            .x11 => |*x| x.deinit(),
            .none => {},
        }
    }
};

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);

    var backend: frame.Backend = .auto;
    var decorations: frame.DecorationMode = .prefer_server;
    var smoke = false;

    for (args[1..]) |arg| {
        if (std.mem.eql(u8, arg, "--wayland")) backend = .wayland;
        if (std.mem.eql(u8, arg, "--x11")) backend = .x11;
        if (std.mem.eql(u8, arg, "--csd")) decorations = .force_client;
        if (std.mem.eql(u8, arg, "--smoke")) smoke = true;
    }

    const alloc = std.heap.page_allocator;
    var display = try frame.Display.init(alloc, .{ .backend = backend, .io = init.io });
    defer display.deinit();

    var win = try display.createWindow(.{
        .title = "frame shm_draw",
        .app_id = "dev.frame.shm_draw",
        .size = .{ .width = 640, .height = 480 },
        .decorations = decorations,
    });
    defer win.deinit();

    var painter: Painter = .none;
    defer painter.deinit();

    if (display.as(frame.wayland.WaylandDisplay)) |wl_disp| {
        if (win.as(frame.wayland.WaylandWindow)) |wl_win| {
            if (wl_disp.shm) |shm| {
                painter = .{ .wayland = .{
                    .lib = &wl_disp.lib,
                    .shm = shm,
                    .surface = wl_win.surface,
                } };
            }
        }
    } else if (display.as(frame.x11.X11Display)) |x11_disp| {
        if (win.as(frame.x11.X11Window)) |x11_win| {
            painter = .{ .x11 = X11Painter.init(alloc, x11_disp, x11_win) };
        }
    }

    var cur_size = win.size();

    if (smoke) {
        win.setCursorIcon(.pointer);
        if (try display.preparePoll()) {
            _ = try display.finishPoll(false);
        }
        _ = try display.dispatch();
        while (display.pollEvent()) |ev| {
            if (ev == .resized) {
                cur_size = .{ .width = ev.resized.width, .height = ev.resized.height };
            }
        }
        painter.draw(cur_size.width, cur_size.height);
        try display.flush();
        std.debug.print("shm_draw smoke OK ({s}, {d}x{d}, csd={})\n", .{
            @tagName(painter),
            cur_size.width,
            cur_size.height,
            decorations == .force_client,
        });
        return;
    }

    while (try display.nextEvent()) |event| {
        switch (event) {
            .close_requested => break,
            .resized => |sz| {
                cur_size = .{ .width = sz.width, .height = sz.height };
                painter.draw(cur_size.width, cur_size.height);
            },
            .redraw_requested => {
                painter.draw(cur_size.width, cur_size.height);
            },
            .key => |k| {
                if (k.state == .pressed and k.keysym == 0xff1b) break; // Escape
                std.debug.print("{f}\n", .{event});
            },
            else => {
                std.debug.print("{f}\n", .{event});
            },
        }
    }
}

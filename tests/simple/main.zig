const std = @import("std");
const frame = @import("frame");
const Display = frame.Display;

const GlobalCounter = struct {
    count: usize = 0,
};

fn onGlobal(ctx: *anyopaque, _: *anyopaque, _: u32, interface: []const u8, version: u32) void {
    const counter: *GlobalCounter = @ptrCast(@alignCast(ctx));
    counter.count += 1;
    std.log.debug("Wayland global: {s} v{d}", .{ interface, version });
}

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

    var globals = GlobalCounter{};
    var display: Display = try .init(std.heap.page_allocator, .{
        .backend = backend,
        .wayland = .{
            .on_global = onGlobal,
            .on_global_ctx = &globals,
        },
    });
    defer display.deinit();

    var win = try display.createWindow(.{
        .title = "frame demo",
        .app_id = "dev.frame.demo",
        .size = .{ .width = 800, .height = 600 },
        .decorations = decorations,
        .min_size = .{ .width = 320, .height = 240 },
    });
    defer win.deinit();

    const handle = win.rawHandle();
    switch (handle) {
        .wayland => |wh| std.debug.print("Backend: Wayland (surface={*}, globals_seen={d})\n", .{ wh.surface, globals.count }),
        .x11 => |xh| std.debug.print("Backend: X11 (window=0x{x}, visual=0x{x})\n", .{ xh.window, xh.visual_id }),
    }

    if (display.as(frame.wayland.WaylandDisplay)) |wl_disp| {
        std.debug.print("Layer 3 downcast: WaylandDisplay fd={d}, wl_display={*}\n", .{ display.fd(), wl_disp.display });
    } else if (display.as(frame.x11.X11Display)) |x11_disp| {
        std.debug.print("Layer 3 downcast: X11Display fd={d}, root=0x{x}\n", .{ display.fd(), x11_disp.root });
    }

    if (smoke) {
        _ = try display.dispatch();
        try display.flush();
        while (display.pollEvent()) |ev| {
            std.debug.print("Smoke event: {s}\n", .{@tagName(ev)});
        }
        return;
    }

    while (try display.nextEvent()) |event| {
        switch (event) {
            .close_requested => break,
            .resized => |sz| std.debug.print("Resized: {d}x{d} (phys {d}x{d})\n", .{
                sz.width, sz.height, sz.physical_width, sz.physical_height,
            }),
            .key => |k| {
                if (k.state == .pressed and k.keysym == 0xff1b) break; // Escape
            },
            else => {},
        }
    }
}

const std = @import("std");
const builtin = @import("builtin");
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
        if (std.mem.eql(u8, arg, "--win32")) backend = .win32;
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
        .win32 => |wh| std.debug.print("Backend: Win32 (hwnd={*}, hinstance={*})\n", .{ wh.hwnd, wh.hinstance }),
    }

    if (comptime builtin.os.tag == .windows) {
        if (display.as(frame.win32.Win32Display)) |w32_disp| {
            std.debug.print("Layer 3 downcast: Win32Display fd={*}, class_atom={d}\n", .{ display.fd(), w32_disp.class_atom });
        }
    } else {
        if (display.as(frame.wayland.WaylandDisplay)) |wl_disp| {
            std.debug.print("Layer 3 downcast: WaylandDisplay fd={d}, wl_display={*}\n", .{ display.fd(), wl_disp.display });
        } else if (display.as(frame.x11.X11Display)) |x11_disp| {
            std.debug.print("Layer 3 downcast: X11Display fd={d}, root=0x{x}\n", .{ display.fd(), x11_disp.root });
        }
    }

    if (smoke) {
        var popup = try display.createPopup(.{
            .parent = win,
            .size = .{ .width = 200, .height = 120 },
            .x = 20,
            .y = 20,
        });
        defer popup.deinit();

        if (comptime builtin.os.tag != .windows) {
            if (display.as(frame.wayland.WaylandDisplay)) |wl_disp| {
                if (wl_disp.layer_shell != null) {
                    var layer = try wl_disp.createLayerSurface(.{
                        .layer = .overlay,
                        .anchor = .{ .top = true, .left = true },
                        .size = .{ .width = 300, .height = 40 },
                    });
                    defer layer.deinit();
                    std.debug.print("LayerSurface smoke OK\n", .{});
                }
            }
        }

        try display.setClipboardEntries(.clipboard, &.{
            .{ .mime_type = "text/plain;charset=utf-8", .data = "hello frame" },
            .{ .mime_type = "text/html", .data = "<b>hello frame</b>" },
        });
        const mimes = try display.getClipboardMimeTypes(.clipboard, arena);
        if (try display.getClipboardData(.clipboard, "text/html", arena)) |html| {
            std.debug.print("Clipboard smoke OK (mimes={d}, html=\"{s}\")\n", .{ mimes.len, html });
        }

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
                if (k.state == .pressed and k.key == .escape) break;
            },
            else => {},
        }
    }
}

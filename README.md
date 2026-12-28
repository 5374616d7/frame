# _frame_

Windowing abstraction in Zig with progressive disclosure: a small high-level API on top, opt-in event-loop/window/clipboard/cursor control in the middle, and zero-cost downcasting to raw Wayland/X11/Win32 handles underneath.

All Linux backend libraries (`libwayland-client`, `libxcb`, `libxcb-xinput`, `libxkbcommon`, `libxkbcommon-x11`, and optionally `libxcb-imdkit`) are loaded at runtime via `std.DynLib` (`dlopen`), so no Wayland or X11 development packages are required at build time. On Windows, the Win32 backend calls native Win32 APIs directly (with optional Windows 10/11 DPI, Pointer, and DWM APIs loaded dynamically at runtime).

## Architecture

`Display` and `Window` are value-type handles (`ptr` + `*const VTable`). Their VTables cover only the cross-backend common denominator:

- **Layer 1 (High-level)**: `Display.init`, `createWindow`, `nextEvent`, `rawHandle` (ready for wgpu / Vulkan / EGL).
- **Layer 2 (Opt-in control)**:
  - **External event loop**: `fd()`, `preparePoll()`, `finishPoll(readable)`, `dispatch()`, `flush()`, `pollEvent()`.
  - **Window & popup APIs**: `createPopup`, `WindowConfig` hints (`app_id`, `decorations`, `csd_fallback`, `transparent`, `resizable`, `min_size`, `max_size`, `parent`, `modal`, `activation_token`, `allow_tearing`, `inhibit_idle`, `inhibit_shortcuts`), `setWindowGeometry`, `tiledEdges()` / `isTiled()`.
  - **Input & cursor**: `setCursorIcon`, `setCursorVisible`, `setCursorGrab`, `key` + `modifiers_changed` (XKB + auto-repeat), `pointer_motion` + unaccelerated `raw_pointer_delta`, `touch_*`, `gesture_pinch`/`swipe`, `tablet_*`, `drop_*`/`dropped_file`, `ime_preedit`/`ime_commit` (`zwp_text_input_v3` / `xcb-imdkit`).
  - **Multi-MIME clipboard**: `setClipboardEntries`, `setClipboardData`, `getClipboardData`, `getClipboardMimeTypes`, `setClipboardText`, `getClipboardText` (`.clipboard` & `.primary`, including X11 `INCR`).
- **Layer 3 (Escape hatch)**: `display.as(T)` / `window.as(T)` checks `self.vtable == &T.vtable` and returns `?*T` with direct access to `*wl.Display`, `*wl.Registry`, `*xdg.Toplevel`, `WaylandDisplay.createLayerSurface` (`zwlr_layer_shell_v1`), `on_global` hooks, `*xcb.connection_t`, `xcb.window_t`, `on_raw_event` hooks, and on Windows `Win32Display` (`hinstance`, `class_atom`, `setRawEventHook`) and `Win32Window` (`hwnd`).

## Usage

### Layer 1: Basic Window Loop

```zig
const frame = @import("frame");

var display = try frame.Display.init(allocator, .{
    .backend = .auto,
    .io = init.io,
});
defer display.deinit();

var win = try display.createWindow(.{
    .title = "Demo",
    .size = .{ .width = 1280, .height = 720 },
});
defer win.deinit();

const handle = win.rawHandle(); // .wayland, .x11, or .win32

while (try display.nextEvent()) |event| {
    switch (event) {
        .close_requested => break,
        .resized => |sz| renderer.resize(sz.physical_width, sz.physical_height),
        .redraw_requested => renderer.render(),
        else => {},
    }
}
```

### Layer 2: External Event Loop & Multi-MIME Clipboard

```zig
var fds = [_]std.posix.pollfd{
    .{ .fd = display.fd(), .events = std.posix.POLL.IN, .revents = 0 },
};

while (running) {
    if (try display.preparePoll()) {
        _ = try std.posix.poll(&fds, -1);
        _ = try display.finishPoll((fds[0].revents & std.posix.POLL.IN) != 0);
    }
    while (display.pollEvent()) |ev| {
        if (ev == .close_requested) running = false;
    }
}

try display.setClipboardEntries(.clipboard, &.{
    .{ .mime_type = "text/plain;charset=utf-8", .data = "hello" },
    .{ .mime_type = "text/html", .data = "<b>hello</b>" },
});
```

### Layer 3: Backend Downcasting & Layer-Shell

```zig
if (display.as(frame.wayland.WaylandDisplay)) |wl_disp| {
    wl_disp.setGlobalHook(ctx, onGlobal, null);
    wl_disp.roundtrip();

    var bar = try wl_disp.createLayerSurface(.{
        .layer = .top,
        .anchor = .{ .top = true, .left = true, .right = true },
        .size = .{ .width = 0, .height = 32 },
        .exclusive_zone = 32,
    });
    defer bar.deinit();
} else if (display.as(frame.x11.X11Display)) |x11_disp| {
    x11_disp.setRawEventHook(ctx, onRawXcbEvent);
}
```

## Wayland Protocols

Client bindings in `src/platform/wayland/protocols.zig` are generated from vendored XMLs in `protocols/` by `tools/wl_scanner.zig`:

```sh
zig build gen-protocols
```

## Build & Test

```sh
zig build test
zig build simple -- --win32 --smoke
zig build shm_draw -- --win32 --smoke
zig build simple -- --wayland --smoke
zig build simple -- --x11 --smoke
zig build shm_draw -- --wayland
zig build shm_draw -- --x11
```

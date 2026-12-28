const std = @import("std");
const events = @import("../../events.zig");
const abi = @import("abi.zig");

pub const TranslatedKey = struct {
    key: events.Key,
    keysym: u32,
    utf8_len: u8 = 0,
    utf8_buf: [8]u8 = @splat(0),
};

/// Translates a Win32 Virtual-Key + `lParam` scancode/extended flag into a
/// cross-platform `events.Key` and an XKB-compatible `keysym`.
pub fn mapVirtualKey(vk: u32, scancode: u32, extended: bool) struct { key: events.Key, keysym: u32 } {
    // Disambiguate left/right modifier keys.
    const resolved_vk: u32 = switch (vk) {
        abi.VK_SHIFT => blk: {
            const mapped = abi.MapVirtualKeyW(scancode, abi.MAPVK_VSC_TO_VK_EX);
            break :blk if (mapped != 0) mapped else abi.VK_LSHIFT;
        },
        abi.VK_CONTROL => if (extended) abi.VK_RCONTROL else abi.VK_LCONTROL,
        abi.VK_MENU => if (extended) abi.VK_RMENU else abi.VK_LMENU,
        else => vk,
    };

    // Letters A-Z -> lowercase XKB keysym
    if (resolved_vk >= 'A' and resolved_vk <= 'Z') {
        const sym: u32 = resolved_vk + ('a' - 'A');
        return .{ .key = events.Key.fromKeysym(sym), .keysym = sym };
    }
    // Top-row digits 0-9
    if (resolved_vk >= '0' and resolved_vk <= '9') {
        return .{ .key = events.Key.fromKeysym(resolved_vk), .keysym = resolved_vk };
    }
    // Function keys F1-F12
    if (resolved_vk >= abi.VK_F1 and resolved_vk <= abi.VK_F12) {
        const sym: u32 = 0xffbe + (resolved_vk - abi.VK_F1);
        return .{ .key = events.Key.fromKeysym(sym), .keysym = sym };
    }
    // Numpad digits 0-9
    if (resolved_vk >= abi.VK_NUMPAD0 and resolved_vk <= abi.VK_NUMPAD9) {
        const sym: u32 = 0xffb0 + (resolved_vk - abi.VK_NUMPAD0);
        return .{ .key = events.Key.fromKeysym(sym), .keysym = sym };
    }

    const sym: u32 = switch (resolved_vk) {
        abi.VK_ESCAPE => 0xff1b,
        abi.VK_RETURN => if (extended) 0xff8d else 0xff0d,
        abi.VK_TAB => 0xff09,
        abi.VK_BACK => 0xff08,
        abi.VK_SPACE => 0x0020,
        abi.VK_INSERT => 0xff63,
        abi.VK_DELETE => 0xffff,
        abi.VK_HOME => 0xff50,
        abi.VK_END => 0xff57,
        abi.VK_PRIOR => 0xff55,
        abi.VK_NEXT => 0xff56,
        abi.VK_LEFT => 0xff51,
        abi.VK_UP => 0xff52,
        abi.VK_RIGHT => 0xff53,
        abi.VK_DOWN => 0xff54,
        abi.VK_LSHIFT => 0xffe1,
        abi.VK_RSHIFT => 0xffe2,
        abi.VK_LCONTROL => 0xffe3,
        abi.VK_RCONTROL => 0xffe4,
        abi.VK_LMENU => 0xffe9,
        abi.VK_RMENU => 0xffea,
        abi.VK_LWIN => 0xffeb,
        abi.VK_RWIN => 0xffec,
        abi.VK_CAPITAL => 0xffe5,
        abi.VK_NUMLOCK => 0xff7f,
        abi.VK_SCROLL => 0xff14,
        abi.VK_OEM_MINUS => '-',
        abi.VK_OEM_PLUS => '=',
        abi.VK_OEM_4 => '[',
        abi.VK_OEM_6 => ']',
        abi.VK_OEM_5 => '\\',
        abi.VK_OEM_1 => ';',
        abi.VK_OEM_7 => '\'',
        abi.VK_OEM_3 => '`',
        abi.VK_OEM_COMMA => ',',
        abi.VK_OEM_PERIOD => '.',
        abi.VK_OEM_2 => '/',
        abi.VK_ADD => 0xffab,
        abi.VK_SUBTRACT => 0xffad,
        abi.VK_MULTIPLY => 0xffaa,
        abi.VK_DIVIDE => 0xffaf,
        abi.VK_DECIMAL => 0xffae,
        else => 0,
    };

    return .{
        .key = events.Key.fromKeysym(sym),
        .keysym = sym,
    };
}

/// Queries the current keyboard modifier & lock state using `GetKeyState`.
pub fn queryModifiers() events.Modifiers {
    return .{
        .shift = (abi.GetKeyState(@intCast(abi.VK_SHIFT)) & @as(i16, @bitCast(@as(u16, 0x8000)))) != 0,
        .ctrl = (abi.GetKeyState(@intCast(abi.VK_CONTROL)) & @as(i16, @bitCast(@as(u16, 0x8000)))) != 0,
        .alt = (abi.GetKeyState(@intCast(abi.VK_MENU)) & @as(i16, @bitCast(@as(u16, 0x8000)))) != 0,
        .super = ((abi.GetKeyState(@intCast(abi.VK_LWIN)) | abi.GetKeyState(@intCast(abi.VK_RWIN))) & @as(i16, @bitCast(@as(u16, 0x8000)))) != 0,
        .caps_lock = (abi.GetKeyState(@intCast(abi.VK_CAPITAL)) & 1) != 0,
        .num_lock = (abi.GetKeyState(@intCast(abi.VK_NUMLOCK)) & 1) != 0,
    };
}

/// Translates a pressed virtual key to UTF-8 text via `ToUnicodeEx`.
/// Flag `0x4` avoids altering dead-key state on Windows 10 1607+.
pub fn translateUtf8(vk: u32, scancode: u32, pressed: bool) struct { len: u8, buf: [8]u8 } {
    var out: [8]u8 = @splat(0);
    if (!pressed) return .{ .len = 0, .buf = out };

    var kb_state: [256]u8 = @splat(0);
    if (abi.GetKeyboardState(&kb_state) == 0) return .{ .len = 0, .buf = out };

    // Avoid generating printable control chars when Ctrl is held (without AltGr).
    const ctrl_down = (kb_state[abi.VK_CONTROL] & 0x80) != 0;
    const alt_down = (kb_state[abi.VK_MENU] & 0x80) != 0;
    if (ctrl_down and !alt_down) return .{ .len = 0, .buf = out };

    var wbuf: [4]u16 = @splat(0);
    const hkl = abi.GetKeyboardLayout(0);
    const written = abi.ToUnicodeEx(vk, scancode, &kb_state, &wbuf, wbuf.len, 0x4, hkl);
    if (written <= 0) return .{ .len = 0, .buf = out };

    const count: usize = @intCast(@min(written, @as(i32, wbuf.len)));
    const len = std.unicode.utf16LeToUtf8(&out, wbuf[0..count]) catch return .{ .len = 0, .buf = @splat(0) };

    // Filter out non-printable ASCII control characters (except space and above).
    if (len == 1 and (out[0] < 0x20 or out[0] == 0x7f)) {
        return .{ .len = 0, .buf = @splat(0) };
    }
    return .{ .len = @intCast(@min(len, out.len)), .buf = out };
}

test "Win32 VK mapping to Key and XKB keysym" {
    const esc = mapVirtualKey(abi.VK_ESCAPE, 0x01, false);
    try std.testing.expectEqual(events.Key.escape, esc.key);
    try std.testing.expectEqual(@as(u32, 0xff1b), esc.keysym);

    const a = mapVirtualKey('A', 0x1E, false);
    try std.testing.expectEqual(events.Key.a, a.key);
    try std.testing.expectEqual(@as(u32, 'a'), a.keysym);

    const d5 = mapVirtualKey('5', 0x06, false);
    try std.testing.expectEqual(events.Key.digit_5, d5.key);
    try std.testing.expectEqual(@as(u32, '5'), d5.keysym);

    const f12 = mapVirtualKey(abi.VK_F12, 0x58, false);
    try std.testing.expectEqual(events.Key.f12, f12.key);
    try std.testing.expectEqual(@as(u32, 0xffc9), f12.keysym);

    const lctrl = mapVirtualKey(abi.VK_CONTROL, 0x1D, false);
    try std.testing.expectEqual(events.Key.left_ctrl, lctrl.key);
    try std.testing.expectEqual(@as(u32, 0xffe3), lctrl.keysym);

    const rctrl = mapVirtualKey(abi.VK_CONTROL, 0x1D, true);
    try std.testing.expectEqual(events.Key.right_ctrl, rctrl.key);
    try std.testing.expectEqual(@as(u32, 0xffe4), rctrl.keysym);

    const ralt = mapVirtualKey(abi.VK_MENU, 0x38, true);
    try std.testing.expectEqual(events.Key.right_alt, ralt.key);
    try std.testing.expectEqual(@as(u32, 0xffea), ralt.keysym);

    const kp_enter = mapVirtualKey(abi.VK_RETURN, 0x1C, true);
    try std.testing.expectEqual(events.Key.kp_enter, kp_enter.key);
    try std.testing.expectEqual(@as(u32, 0xff8d), kp_enter.keysym);
}

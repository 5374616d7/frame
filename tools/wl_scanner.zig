const std = @import("std");

const Arg = struct {
    name: []const u8,
    kind: []const u8, // int, uint, fixed, string, object, new_id, array, fd
    iface: ?[]const u8 = null,
    allow_null: bool = false,
};

const Message = struct {
    name: []const u8,
    is_destructor: bool = false,
    since: u32 = 1,
    args: []const Arg,
};

const EnumEntry = struct {
    name: []const u8,
    value: []const u8,
};

const EnumDef = struct {
    name: []const u8,
    entries: []const EnumEntry,
};

const Interface = struct {
    name: []const u8,
    version: u32,
    requests: []const Message,
    events: []const Message,
    enums: []const EnumDef,
};

const XmlParser = struct {
    src: []const u8,
    pos: usize = 0,

    fn skipWs(self: *XmlParser) void {
        while (self.pos < self.src.len) {
            const c = self.src[self.pos];
            if (c == ' ' or c == '\t' or c == '\n' or c == '\r') {
                self.pos += 1;
            } else break;
        }
    }

    fn startsWith(self: *const XmlParser, s: []const u8) bool {
        return std.mem.startsWith(u8, self.src[self.pos..], s);
    }

    fn skipCommentOrPi(self: *XmlParser) bool {
        if (self.startsWith("<!--")) {
            if (std.mem.indexOfPos(u8, self.src, self.pos + 4, "-->")) |end| {
                self.pos = end + 3;
            } else {
                self.pos = self.src.len;
            }
            return true;
        }
        if (self.startsWith("<?")) {
            if (std.mem.indexOfPos(u8, self.src, self.pos + 2, "?>")) |end| {
                self.pos = end + 2;
            } else {
                self.pos = self.src.len;
            }
            return true;
        }
        return false;
    }

    const Tag = struct {
        name: []const u8,
        closing: bool,
        self_closing: bool,
        attrs_raw: []const u8,

        fn attr(self: Tag, key: []const u8) ?[]const u8 {
            var i: usize = 0;
            const s = self.attrs_raw;
            while (i < s.len) {
                while (i < s.len and (s[i] == ' ' or s[i] == '\t' or s[i] == '\n' or s[i] == '\r')) : (i += 1) {}
                if (i >= s.len) break;
                const k_start = i;
                while (i < s.len and s[i] != '=' and s[i] != ' ' and s[i] != '\t') : (i += 1) {}
                const k = s[k_start..i];
                while (i < s.len and (s[i] == ' ' or s[i] == '=' or s[i] == '\t')) : (i += 1) {}
                if (i >= s.len) break;
                const quote = s[i];
                if (quote != '"' and quote != '\'') {
                    while (i < s.len and s[i] != ' ') : (i += 1) {}
                    continue;
                }
                i += 1;
                const v_start = i;
                while (i < s.len and s[i] != quote) : (i += 1) {}
                const v = s[v_start..i];
                if (i < s.len) i += 1;
                if (std.mem.eql(u8, k, key)) return v;
            }
            return null;
        }
    };

    fn nextTag(self: *XmlParser) ?Tag {
        while (self.pos < self.src.len) {
            const lt = std.mem.indexOfScalarPos(u8, self.src, self.pos, '<') orelse {
                self.pos = self.src.len;
                return null;
            };
            self.pos = lt;
            if (self.skipCommentOrPi()) continue;

            self.pos += 1; // skip '<'
            var closing = false;
            if (self.pos < self.src.len and self.src[self.pos] == '/') {
                closing = true;
                self.pos += 1;
            }
            self.skipWs();
            const name_start = self.pos;
            while (self.pos < self.src.len) {
                const c = self.src[self.pos];
                if (c == ' ' or c == '\t' or c == '\n' or c == '\r' or c == '>' or c == '/') break;
                self.pos += 1;
            }
            const name = self.src[name_start..self.pos];
            const attrs_start = self.pos;

            var in_quote: u8 = 0;
            while (self.pos < self.src.len) {
                const c = self.src[self.pos];
                if (in_quote != 0) {
                    if (c == in_quote) in_quote = 0;
                    self.pos += 1;
                } else {
                    if (c == '"' or c == '\'') {
                        in_quote = c;
                        self.pos += 1;
                    } else if (c == '>') {
                        break;
                    } else {
                        self.pos += 1;
                    }
                }
            }
            var attrs_end = self.pos;
            var self_closing = false;
            if (attrs_end > attrs_start and self.src[attrs_end - 1] == '/') {
                self_closing = true;
                attrs_end -= 1;
            }
            if (self.pos < self.src.len) self.pos += 1; // skip '>'

            return .{
                .name = name,
                .closing = closing,
                .self_closing = self_closing,
                .attrs_raw = self.src[attrs_start..attrs_end],
            };
        }
        return null;
    }
};

fn parseProtocol(arena: std.mem.Allocator, xml: []const u8, out: *std.ArrayListUnmanaged(Interface)) !void {
    var parser = XmlParser{ .src = xml };
    var cur_iface_name: ?[]const u8 = null;
    var cur_iface_ver: u32 = 1;
    var requests = std.ArrayListUnmanaged(Message).empty;
    var events = std.ArrayListUnmanaged(Message).empty;
    var enums = std.ArrayListUnmanaged(EnumDef).empty;

    var cur_msg_name: ?[]const u8 = null;
    var cur_msg_is_ev = false;
    var cur_msg_destructor = false;
    var cur_msg_since: u32 = 1;
    var cur_args = std.ArrayListUnmanaged(Arg).empty;

    var cur_enum_name: ?[]const u8 = null;
    var cur_entries = std.ArrayListUnmanaged(EnumEntry).empty;

    while (parser.nextTag()) |tag| {
        if (!tag.closing and std.mem.eql(u8, tag.name, "interface")) {
            cur_iface_name = tag.attr("name");
            cur_iface_ver = if (tag.attr("version")) |v| std.fmt.parseInt(u32, v, 10) catch 1 else 1;
            requests = .empty;
            events = .empty;
            enums = .empty;
        } else if (tag.closing and std.mem.eql(u8, tag.name, "interface")) {
            if (cur_iface_name) |iname| {
                try out.append(arena, .{
                    .name = iname,
                    .version = cur_iface_ver,
                    .requests = try requests.toOwnedSlice(arena),
                    .events = try events.toOwnedSlice(arena),
                    .enums = try enums.toOwnedSlice(arena),
                });
                cur_iface_name = null;
            }
        } else if (!tag.closing and (std.mem.eql(u8, tag.name, "request") or std.mem.eql(u8, tag.name, "event"))) {
            cur_msg_name = tag.attr("name");
            cur_msg_is_ev = std.mem.eql(u8, tag.name, "event");
            cur_msg_destructor = if (tag.attr("type")) |t| std.mem.eql(u8, t, "destructor") else false;
            cur_msg_since = if (tag.attr("since")) |s| std.fmt.parseInt(u32, s, 10) catch 1 else 1;
            cur_args = .empty;
            if (tag.self_closing) {
                if (cur_msg_name) |mname| {
                    const msg = Message{
                        .name = mname,
                        .is_destructor = cur_msg_destructor,
                        .since = cur_msg_since,
                        .args = &.{},
                    };
                    if (cur_msg_is_ev) try events.append(arena, msg) else try requests.append(arena, msg);
                    cur_msg_name = null;
                }
            }
        } else if (tag.closing and (std.mem.eql(u8, tag.name, "request") or std.mem.eql(u8, tag.name, "event"))) {
            if (cur_msg_name) |mname| {
                const msg = Message{
                    .name = mname,
                    .is_destructor = cur_msg_destructor,
                    .since = cur_msg_since,
                    .args = try cur_args.toOwnedSlice(arena),
                };
                if (cur_msg_is_ev) try events.append(arena, msg) else try requests.append(arena, msg);
                cur_msg_name = null;
            }
        } else if (!tag.closing and std.mem.eql(u8, tag.name, "arg")) {
            if (cur_msg_name != null) {
                try cur_args.append(arena, .{
                    .name = tag.attr("name") orelse "arg",
                    .kind = tag.attr("type") orelse "uint",
                    .iface = tag.attr("interface"),
                    .allow_null = if (tag.attr("allow-null")) |a| std.mem.eql(u8, a, "true") else false,
                });
            }
        } else if (!tag.closing and std.mem.eql(u8, tag.name, "enum")) {
            cur_enum_name = tag.attr("name");
            cur_entries = .empty;
            if (tag.self_closing) cur_enum_name = null;
        } else if (tag.closing and std.mem.eql(u8, tag.name, "enum")) {
            if (cur_enum_name) |ename| {
                try enums.append(arena, .{
                    .name = ename,
                    .entries = try cur_entries.toOwnedSlice(arena),
                });
                cur_enum_name = null;
            }
        } else if (!tag.closing and std.mem.eql(u8, tag.name, "entry")) {
            if (cur_enum_name != null) {
                try cur_entries.append(arena, .{
                    .name = tag.attr("name") orelse continue,
                    .value = tag.attr("value") orelse continue,
                });
            }
        }
    }
}

fn splitIface(name: []const u8) struct { ns: []const u8, rest: []const u8 } {
    if (std.mem.indexOfScalar(u8, name, '_')) |idx| {
        return .{ .ns = name[0..idx], .rest = name[idx + 1 ..] };
    }
    return .{ .ns = "wl", .rest = name };
}

fn toPascal(arena: std.mem.Allocator, snake: []const u8) ![]const u8 {
    var buf = std.ArrayListUnmanaged(u8).empty;
    var cap = true;
    for (snake) |c| {
        if (c == '_') {
            cap = true;
        } else {
            try buf.append(arena, if (cap) std.ascii.toUpper(c) else c);
            cap = false;
        }
    }
    return buf.toOwnedSlice(arena);
}

fn toCamel(arena: std.mem.Allocator, snake: []const u8) ![]const u8 {
    var buf = std.ArrayListUnmanaged(u8).empty;
    var cap = false;
    for (snake) |c| {
        if (c == '_') {
            cap = true;
        } else {
            try buf.append(arena, if (cap) std.ascii.toUpper(c) else c);
            cap = false;
        }
    }
    return buf.toOwnedSlice(arena);
}

fn toUpperSnake(arena: std.mem.Allocator, a: []const u8, b: []const u8) ![]const u8 {
    var buf = std.ArrayListUnmanaged(u8).empty;
    for (a) |c| try buf.append(arena, std.ascii.toUpper(c));
    try buf.append(arena, '_');
    for (b) |c| try buf.append(arena, std.ascii.toUpper(c));
    return buf.toOwnedSlice(arena);
}

fn safeIdent(arena: std.mem.Allocator, name: []const u8) ![]const u8 {
    const reserved = [_][]const u8{
        "align", "and", "anyframe", "anytype", "asm", "break", "catch", "comptime",
        "const", "continue", "defer", "else", "enum", "errdefer", "error", "export",
        "extern", "fn", "for", "if", "inline", "noalias", "nosuspend", "opaque",
        "or", "orelse", "packed", "pub", "resume", "return", "struct", "suspend",
        "switch", "test", "threadlocal", "try", "union", "unreachable", "var",
        "volatile", "while", "type", "self",
    };
    for (reserved) |r| {
        if (std.mem.eql(u8, name, r)) {
            return std.fmt.allocPrint(arena, "@\"{s}\"", .{name});
        }
    }
    if (name.len > 0 and std.ascii.isDigit(name[0])) {
        return std.fmt.allocPrint(arena, "@\"{s}\"", .{name});
    }
    return name;
}

fn hasIface(ifaces: []const Interface, name: []const u8) bool {
    for (ifaces) |it| {
        if (std.mem.eql(u8, it.name, name)) return true;
    }
    return false;
}

fn zigTypeRef(arena: std.mem.Allocator, ifaces: []const Interface, iface_name: []const u8) ![]const u8 {
    if (!hasIface(ifaces, iface_name)) return "anyopaque";
    const sp = splitIface(iface_name);
    const pascal = try toPascal(arena, sp.rest);
    return std.fmt.allocPrint(arena, "{s}.{s}", .{ sp.ns, pascal });
}

fn argSig(arena: std.mem.Allocator, msg: Message) ![]const u8 {
    var buf = std.ArrayListUnmanaged(u8).empty;
    if (msg.since > 1) {
        try buf.print(arena, "{d}", .{msg.since});
    }
    for (msg.args) |arg| {
        if (arg.allow_null) try buf.append(arena, '?');
        if (std.mem.eql(u8, arg.kind, "int")) {
            try buf.append(arena, 'i');
        } else if (std.mem.eql(u8, arg.kind, "uint")) {
            try buf.append(arena, 'u');
        } else if (std.mem.eql(u8, arg.kind, "fixed")) {
            try buf.append(arena, 'f');
        } else if (std.mem.eql(u8, arg.kind, "string")) {
            try buf.append(arena, 's');
        } else if (std.mem.eql(u8, arg.kind, "object")) {
            try buf.append(arena, 'o');
        } else if (std.mem.eql(u8, arg.kind, "new_id")) {
            if (arg.iface == null) try buf.appendSlice(arena, "su");
            try buf.append(arena, 'n');
        } else if (std.mem.eql(u8, arg.kind, "array")) {
            try buf.append(arena, 'a');
        } else if (std.mem.eql(u8, arg.kind, "fd")) {
            try buf.append(arena, 'h');
        }
    }
    return buf.toOwnedSlice(arena);
}

/// libwayland looks up the type of every object argument, also of those without
/// an interface in the XML (`wl_registry.bind`), where the entry is null.
fn needsTypesArray(msg: Message) bool {
    for (msg.args) |arg| {
        if (std.mem.eql(u8, arg.kind, "object") or std.mem.eql(u8, arg.kind, "new_id")) return true;
    }
    return false;
}

fn emitMessageTable(
    arena: std.mem.Allocator,
    w: *std.Io.Writer,
    ifaces: []const Interface,
    prefix: []const u8,
    msgs: []const Message,
) !void {
    if (msgs.len == 0) return;
    for (msgs, 0..) |msg, idx| {
        if (needsTypesArray(msg)) {
            try w.print("        const {s}_types_{d} = [_]?*const abi.wl_interface{{ ", .{ prefix, idx });
            for (msg.args, 0..) |arg, ai| {
                if (ai > 0) try w.writeAll(", ");
                if (arg.iface) |iname| {
                    if (hasIface(ifaces, iname)) {
                        const ref = try zigTypeRef(arena, ifaces, iname);
                        try w.print("&{s}.interface", .{ref});
                    } else {
                        try w.writeAll("null");
                    }
                } else if (std.mem.eql(u8, arg.kind, "new_id") and arg.iface == null) {
                    try w.writeAll("null, null, null");
                } else {
                    try w.writeAll("null");
                }
            }
            try w.writeAll(" };\n");
        }
    }
    try w.print("        const {s}_msgs = [_]abi.wl_message{{\n", .{prefix});
    for (msgs, 0..) |msg, idx| {
        const sig = try argSig(arena, msg);
        if (needsTypesArray(msg)) {
            try w.print("            .{{ .name = \"{s}\", .signature = \"{s}\", .types = &{s}_types_{d} }},\n", .{ msg.name, sig, prefix, idx });
        } else {
            try w.print("            .{{ .name = \"{s}\", .signature = \"{s}\", .types = null }},\n", .{ msg.name, sig });
        }
    }
    try w.writeAll("        };\n");
}

fn emitListenerArgType(arena: std.mem.Allocator, ifaces: []const Interface, arg: Arg) ![]const u8 {
    if (std.mem.eql(u8, arg.kind, "int") or std.mem.eql(u8, arg.kind, "fd")) return "i32";
    if (std.mem.eql(u8, arg.kind, "uint")) return "u32";
    if (std.mem.eql(u8, arg.kind, "fixed")) return "abi.wl_fixed_t";
    if (std.mem.eql(u8, arg.kind, "string")) return if (arg.allow_null) "?[*:0]const u8" else "[*:0]const u8";
    if (std.mem.eql(u8, arg.kind, "array")) return "*abi.wl_array";
    if (std.mem.eql(u8, arg.kind, "object") or std.mem.eql(u8, arg.kind, "new_id")) {
        const target = if (arg.iface) |iname| try zigTypeRef(arena, ifaces, iname) else "anyopaque";
        // Always nullable in C callbacks for safety
        return std.fmt.allocPrint(arena, "?*{s}", .{target});
    }
    return "u32";
}

fn emitRequestArgType(arena: std.mem.Allocator, ifaces: []const Interface, arg: Arg) ![]const u8 {
    if (std.mem.eql(u8, arg.kind, "int") or std.mem.eql(u8, arg.kind, "fd")) return "i32";
    if (std.mem.eql(u8, arg.kind, "uint")) return "u32";
    if (std.mem.eql(u8, arg.kind, "fixed")) return "abi.wl_fixed_t";
    if (std.mem.eql(u8, arg.kind, "string")) return if (arg.allow_null) "?[*:0]const u8" else "[*:0]const u8";
    if (std.mem.eql(u8, arg.kind, "array")) return "*abi.wl_array";
    if (std.mem.eql(u8, arg.kind, "object")) {
        const target = if (arg.iface) |iname| try zigTypeRef(arena, ifaces, iname) else "anyopaque";
        return std.fmt.allocPrint(arena, "{s}*{s}", .{ if (arg.allow_null) "?" else "", target });
    }
    return "u32";
}

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);

    var out_path: ?[]const u8 = null;
    var xml_paths = std.ArrayListUnmanaged([]const u8).empty;

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        if (std.mem.eql(u8, args[i], "--out") and i + 1 < args.len) {
            i += 1;
            out_path = args[i];
        } else {
            try xml_paths.append(arena, args[i]);
        }
    }

    const out_file = out_path orelse return error.MissingOutPath;
    var ifaces = std.ArrayListUnmanaged(Interface).empty;
    const cwd = std.Io.Dir.cwd();

    for (xml_paths.items) |xp| {
        const xml = try cwd.readFileAlloc(init.io, xp, arena, .limited(16 * 1024 * 1024));
        try parseProtocol(arena, xml, &ifaces);
    }

    var out_buf = std.Io.Writer.Allocating.init(arena);
    const w = &out_buf.writer;

    try w.writeAll(
        \\// Generated by tools/wl_scanner.zig — do not edit manually.
        \\pub const abi = @import("abi.zig");
        \\const LibWayland = abi.LibWayland;
        \\const wl_interface = abi.wl_interface;
        \\const wl_argument = abi.wl_argument;
        \\const wl_proxy = abi.wl_proxy;
        \\
        \\fn marshalConstructor(
        \\    lib: *const LibWayland,
        \\    proxy: anytype,
        \\    opcode: u32,
        \\    iface: *const wl_interface,
        \\    args: []wl_argument,
        \\) ?*wl_proxy {
        \\    const p: *wl_proxy = @ptrCast(proxy);
        \\    const ver = lib.proxy_get_version(p);
        \\    return lib.proxy_marshal_array_flags(p, opcode, iface, ver, 0, if (args.len > 0) args.ptr else null);
        \\}
        \\
        \\fn marshalConstructorVersioned(
        \\    lib: *const LibWayland,
        \\    proxy: anytype,
        \\    opcode: u32,
        \\    iface: *const wl_interface,
        \\    version: u32,
        \\    args: []wl_argument,
        \\) ?*wl_proxy {
        \\    const p: *wl_proxy = @ptrCast(proxy);
        \\    return lib.proxy_marshal_array_flags(p, opcode, iface, version, 0, if (args.len > 0) args.ptr else null);
        \\}
        \\
        \\fn marshalVoid(lib: *const LibWayland, proxy: anytype, opcode: u32, args: []wl_argument) void {
        \\    const p: *wl_proxy = @ptrCast(proxy);
        \\    const ver = lib.proxy_get_version(p);
        \\    _ = lib.proxy_marshal_array_flags(p, opcode, null, ver, 0, if (args.len > 0) args.ptr else null);
        \\}
        \\
        \\fn marshalDestroy(lib: *const LibWayland, proxy: anytype, opcode: u32, args: []wl_argument) void {
        \\    const p: *wl_proxy = @ptrCast(proxy);
        \\    const ver = lib.proxy_get_version(p);
        \\    _ = lib.proxy_marshal_array_flags(p, opcode, null, ver, abi.WL_MARSHAL_FLAG_DESTROY, if (args.len > 0) args.ptr else null);
        \\}
        \\
    );

    // Collect distinct namespaces
    var namespaces = std.ArrayListUnmanaged([]const u8).empty;
    for (ifaces.items) |iface| {
        const sp = splitIface(iface.name);
        var found = false;
        for (namespaces.items) |ns| {
            if (std.mem.eql(u8, ns, sp.ns)) {
                found = true;
                break;
            }
        }
        if (!found) try namespaces.append(arena, sp.ns);
    }

    for (namespaces.items) |ns| {
        try w.print("\npub const {s} = struct {{\n", .{ns});
        for (ifaces.items) |iface| {
            const sp = splitIface(iface.name);
            if (!std.mem.eql(u8, sp.ns, ns)) continue;
            const type_name = try toPascal(arena, sp.rest);
            try w.print("    pub const {s} = opaque {{\n", .{type_name});

            // Enum constants
            for (iface.enums) |edef| {
                for (edef.entries) |entry| {
                    const cname = try toUpperSnake(arena, edef.name, entry.name);
                    const safe_c = try safeIdent(arena, cname);
                    try w.print("        pub const {s}: u32 = {s};\n", .{ safe_c, entry.value });
                }
            }

            // Listener
            if (iface.events.len > 0) {
                try w.writeAll("        pub const Listener = extern struct {\n");
                for (iface.events) |ev| {
                    const ev_ident = try safeIdent(arena, ev.name);
                    try w.print("            {s}: *const fn (data: ?*anyopaque, obj: *{s}", .{ ev_ident, type_name });
                    for (ev.args) |arg| {
                        const aname = try safeIdent(arena, arg.name);
                        const atype = try emitListenerArgType(arena, ifaces.items, arg);
                        try w.print(", {s}: {s}", .{ aname, atype });
                    }
                    try w.writeAll(") callconv(.c) void,\n");
                }
                try w.writeAll("        };\n");
            }

            try emitMessageTable(arena, w, ifaces.items, "method", iface.requests);
            try emitMessageTable(arena, w, ifaces.items, "event", iface.events);

            try w.print(
                \\        pub const interface: wl_interface = .{{
                \\            .name = "{s}",
                \\            .version = {d},
                \\            .method_count = {s},
                \\            .methods = {s},
                \\            .event_count = {s},
                \\            .events = {s},
                \\        }};
                \\
            , .{
                iface.name,
                iface.version,
                if (iface.requests.len > 0) "method_msgs.len" else "0",
                if (iface.requests.len > 0) "&method_msgs" else "null",
                if (iface.events.len > 0) "event_msgs.len" else "0",
                if (iface.events.len > 0) "&event_msgs" else "null",
            });

            if (iface.events.len > 0) {
                try w.print(
                    \\        pub fn addListener(self: *{s}, lib: *const LibWayland, listener: *const Listener, data: ?*anyopaque) void {{
                    \\            _ = lib.proxy_add_listener(@ptrCast(self), @ptrCast(listener), data);
                    \\        }}
                    \\
                , .{type_name});
            }

            // Requests
            var has_destroy_req = false;
            for (iface.requests, 0..) |req, opcode| {
                if (std.mem.eql(u8, req.name, "destroy")) has_destroy_req = true;

                // Special case: wl_registry.bind (untyped new_id)
                if (std.mem.eql(u8, iface.name, "wl_registry") and std.mem.eql(u8, req.name, "bind")) {
                    try w.writeAll(
                        \\        pub fn bind(self: *Registry, lib: *const LibWayland, name: u32, comptime T: type, version: u32) ?*T {
                        \\            var args = [_]wl_argument{
                        \\                .{ .u = name },
                        \\                .{ .s = T.interface.name },
                        \\                .{ .u = version },
                        \\                .{ .n = 0 },
                        \\            };
                        \\            return @ptrCast(marshalConstructorVersioned(lib, self, 0, &T.interface, version, &args));
                        \\        }
                        \\
                    );
                    continue;
                }

                const fn_name = try safeIdent(arena, try toCamel(arena, req.name));
                var new_id_arg: ?Arg = null;
                for (req.args) |arg| {
                    if (std.mem.eql(u8, arg.kind, "new_id")) new_id_arg = arg;
                }

                const ret_type: []const u8 = if (new_id_arg) |na| blk: {
                    if (na.iface) |iname| {
                        const ref = try zigTypeRef(arena, ifaces.items, iname);
                        break :blk try std.fmt.allocPrint(arena, "?*{s}", .{ref});
                    }
                    break :blk "?*wl_proxy";
                } else "void";

                try w.print("        pub fn {s}(self: *{s}, lib: *const LibWayland", .{ fn_name, type_name });
                for (req.args) |arg| {
                    if (std.mem.eql(u8, arg.kind, "new_id")) continue;
                    const aname = try safeIdent(arena, arg.name);
                    const atype = try emitRequestArgType(arena, ifaces.items, arg);
                    try w.print(", {s}: {s}", .{ aname, atype });
                }
                try w.print(") {s} {{\n", .{ret_type});

                if (req.is_destructor and req.since > 1 and req.args.len == 0) {
                    try w.print(
                        \\            if (lib.proxy_get_version(@ptrCast(self)) >= {d}) {{
                        \\                marshalDestroy(lib, self, {d}, &.{{}});
                        \\            }} else {{
                        \\                lib.proxy_destroy(@ptrCast(self));
                        \\            }}
                        \\        }}
                        \\
                    , .{ req.since, opcode });
                    continue;
                }

                if (req.args.len > 0) {
                    try w.writeAll("            var args = [_]wl_argument{ ");
                    for (req.args, 0..) |arg, ai| {
                        if (ai > 0) try w.writeAll(", ");
                        if (std.mem.eql(u8, arg.kind, "new_id")) {
                            if (arg.iface == null) try w.writeAll(".{ .s = \"\" }, .{ .u = 1 }, ");
                            try w.writeAll(".{ .n = 0 }");
                        } else {
                            const aname = try safeIdent(arena, arg.name);
                            const field: []const u8 = if (std.mem.eql(u8, arg.kind, "int"))
                                "i"
                            else if (std.mem.eql(u8, arg.kind, "uint"))
                                "u"
                            else if (std.mem.eql(u8, arg.kind, "fixed"))
                                "f"
                            else if (std.mem.eql(u8, arg.kind, "string"))
                                "s"
                            else if (std.mem.eql(u8, arg.kind, "object"))
                                "o"
                            else if (std.mem.eql(u8, arg.kind, "array"))
                                "a"
                            else
                                "h";
                            try w.print(".{{ .{s} = {s} }}", .{ field, aname });
                        }
                    }
                    try w.writeAll(" };\n");
                }

                const args_slice = if (req.args.len > 0) "&args" else "&.{}";
                if (new_id_arg) |na| {
                    if (na.iface) |iname| {
                        const ref = try zigTypeRef(arena, ifaces.items, iname);
                        try w.print("            return @ptrCast(marshalConstructor(lib, self, {d}, &{s}.interface, {s}));\n", .{ opcode, ref, args_slice });
                    } else {
                        try w.print("            return @ptrCast(marshalVoid(lib, self, {d}, {s}));\n", .{ opcode, args_slice });
                    }
                } else if (req.is_destructor) {
                    try w.print("            marshalDestroy(lib, self, {d}, {s});\n", .{ opcode, args_slice });
                } else {
                    try w.print("            marshalVoid(lib, self, {d}, {s});\n", .{ opcode, args_slice });
                }
                try w.writeAll("        }\n");
            }

            if (!has_destroy_req and !std.mem.eql(u8, iface.name, "wl_display")) {
                try w.print(
                    \\        pub fn destroy(self: *{s}, lib: *const LibWayland) void {{
                    \\            lib.proxy_destroy(@ptrCast(self));
                    \\        }}
                    \\
                , .{type_name});
            }

            try w.writeAll("    };\n");
        }
        try w.writeAll("};\n");
    }

    try cwd.writeFile(init.io, .{
        .sub_path = out_file,
        .data = out_buf.written(),
    });
}

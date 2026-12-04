const std = @import("std");

/// Populates all function-pointer fields of `self` by looking up `prefix ++ field_name`
/// in `dyn`. Skips fields named `"dyn"`, `"dyn_libc"`, or `"c_free"`.
pub fn populateSymbols(self: anytype, dyn: *std.DynLib, comptime prefix: []const u8) !void {
    const T = @TypeOf(self.*);
    const info = @typeInfo(T).@"struct";
    inline for (info.field_names, info.field_types) |field_name, field_type| {
        if (comptime std.mem.eql(u8, field_name, "dyn") or
            std.mem.eql(u8, field_name, "dyn_libc") or
            std.mem.eql(u8, field_name, "c_free"))
        {
            continue;
        }
        const sym_name = prefix ++ field_name;
        @field(self, field_name) = dyn.lookup(field_type, sym_name) orelse return error.SymbolNotFound;
    }
}

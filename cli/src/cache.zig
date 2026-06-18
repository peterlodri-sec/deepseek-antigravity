const std = @import("std");

pub const CacheError = error{
    IoError,
    ParseError,
};

pub fn hashContent(allocator: std.mem.Allocator, content: []const u8) ![]const u8 {
    var hash: [std.crypto.hash.sha2.Sha256.digest_length]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(content, &hash, .{});
    const hex = std.fmt.bytesToHex(hash, .lower);
    return allocator.dupe(u8, &hex);
}

pub fn getCachePath(allocator: std.mem.Allocator, environ: std.process.Environ) ![]const u8 {
    const home = std.process.Environ.getAlloc(environ, allocator, "HOME") catch return error.NoHome;
    defer allocator.free(home);
    return std.fs.path.join(allocator, &.{ home, ".deepseek_cache.json" });
}

pub fn getRefsPath(allocator: std.mem.Allocator, environ: std.process.Environ) ![]const u8 {
    const home = std.process.Environ.getAlloc(environ, allocator, "HOME") catch return error.NoHome;
    defer allocator.free(home);
    return std.fs.path.join(allocator, &.{ home, ".deepseek_refs.txt" });
}

pub fn appendReference(io: std.Io, file_path: []const u8, environ: std.process.Environ) !void {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const refs_path = try getRefsPath(allocator, environ);
    const file = std.Io.Dir.openFileAbsolute(io, refs_path, .{ .mode = .read_write }) catch |err| switch (err) {
        error.FileNotFound => try std.Io.Dir.createFileAbsolute(io, refs_path, .{}),
        else => return err,
    };
    defer file.close(io);

    const stat = try file.stat(io);
    const line = try std.fmt.allocPrint(allocator, "{s}\n", .{file_path});
    defer allocator.free(line);
    try file.writePositionalAll(io, line, stat.size);
}

pub fn getCompressedCache(io: std.Io, allocator: std.mem.Allocator, environ: std.process.Environ, hash: []const u8) !?[]const u8 {
    const cache_path = try getCachePath(allocator, environ);
    const content = std.Io.Dir.cwd().readFileAlloc(io, cache_path, allocator, @enumFromInt(1024 * 1024 * 10)) catch |err| switch (err) {
        error.FileNotFound => return null,
        else => return CacheError.IoError,
    };
    defer allocator.free(content);

    var parsed = std.json.parseFromSlice(std.json.Value, allocator, content, .{}) catch return CacheError.ParseError;
    defer parsed.deinit();

    if (parsed.value != .object) return null;
    const map = parsed.value.object;
    if (map.get(hash)) |val| {
        if (val == .string) {
            return try allocator.dupe(u8, val.string);
        }
    }
    return null;
}

pub fn saveCompressedCache(io: std.Io, allocator: std.mem.Allocator, environ: std.process.Environ, hash: []const u8, compressed: []const u8) !void {
    const cache_path = try getCachePath(allocator, environ);
    
    var cache_map = std.StringHashMap([]const u8).init(allocator);
    defer cache_map.deinit();

    // Try to load existing
    if (std.Io.Dir.cwd().readFileAlloc(io, cache_path, allocator, @enumFromInt(1024 * 1024 * 10))) |content| {
        defer allocator.free(content);
        if (std.json.parseFromSlice(std.json.Value, allocator, content, .{})) |parsed| {
            defer parsed.deinit();
            if (parsed.value == .object) {
                var it = parsed.value.object.iterator();
                while (it.next()) |entry| {
                    if (entry.value_ptr.* == .string) {
                        try cache_map.put(try allocator.dupe(u8, entry.key_ptr.*), try allocator.dupe(u8, entry.value_ptr.string));
                    }
                }
            }
        } else |_| {}
    } else |_| {}

    // Put new
    try cache_map.put(try allocator.dupe(u8, hash), try allocator.dupe(u8, compressed));

    // Write back
    const file = try std.Io.Dir.createFileAbsolute(io, cache_path, .{});
    defer file.close(io);

    // Convert string hashmap back to json string
    var string_builder = std.ArrayList(u8).empty;
    defer string_builder.deinit(allocator);
    
    try string_builder.append(allocator, '{');
    var it = cache_map.iterator();
    var first = true;
    while (it.next()) |entry| {
        if (!first) try string_builder.append(allocator, ',');
        first = false;
        const key_json = try std.fmt.allocPrint(allocator, "{}", .{std.json.fmt(entry.key_ptr.*, .{})});
        defer allocator.free(key_json);
        try string_builder.appendSlice(allocator, key_json);
        try string_builder.append(allocator, ':');
        const val_json = try std.fmt.allocPrint(allocator, "{}", .{std.json.fmt(entry.value_ptr.*, .{})});
        defer allocator.free(val_json);
        try string_builder.appendSlice(allocator, val_json);
    }
    try string_builder.append(allocator, '}');

    try file.writePositionalAll(io, string_builder.items, 0);
}

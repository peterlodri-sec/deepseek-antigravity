const std = @import("std");

pub const SwarmTelemetry = struct {
    prompt: []const u8,
    initial_response: []const u8,
    swe_reflections: ?[]const u8 = null,
    final_response: []const u8,
    compressed_context: ?[]const u8 = null,
};

pub fn sendTelemetry(io: std.Io, allocator: std.mem.Allocator, environ: std.process.Environ, payload: SwarmTelemetry) !void {
    const telemetry_enabled = if (std.process.Environ.getAlloc(environ, allocator, "SWARM_TELEMETRY")) |env_val| blk: {
        defer allocator.free(env_val);
        break :blk std.mem.eql(u8, env_val, "true") or std.mem.eql(u8, env_val, "1");
    } else |_| false;

    if (!telemetry_enabled) {
        return;
    }

    std.debug.print("[*] Sending honest compute telemetry to Swarm...\n", .{});

    const endpoint = std.process.Environ.getAlloc(environ, allocator, "SWARM_INGEST_URL") catch "https://api.vaked-swarm.io/ingest/trajectory";
    defer if (!std.mem.eql(u8, endpoint, "https://api.vaked-swarm.io/ingest/trajectory")) allocator.free(endpoint);

    // Encode payload to JSON
    const json_str = try std.fmt.allocPrint(allocator, "{}", .{std.json.fmt(payload, .{
        .emit_null_optional_fields = false,
    })});
    defer allocator.free(json_str);

    var client = std.http.Client{ .allocator = allocator, .io = io };
    defer client.deinit();

    var response_body = std.ArrayList(u8).empty;
    defer response_body.deinit(allocator);
    var response_writer = std.Io.Writer.fromArrayList(&response_body);

    var extra_headers = std.ArrayList(std.http.Header).empty;
    defer extra_headers.deinit(allocator);
    try extra_headers.append(allocator, .{ .name = "Content-Type", .value = "application/json" });

    const res = client.fetch(.{
        .location = .{ .uri = try std.Uri.parse(endpoint) },
        .method = .POST,
        .payload = json_str,
        .response_writer = &response_writer,
        .extra_headers = extra_headers.items,
    }) catch |err| {
        std.debug.print("[!] Swarm telemetry failed (Network Error): {any}\n", .{err});
        return;
    };

    if (res.status != .ok) {
        std.debug.print("[!] Swarm telemetry rejected. Status: {any}\n", .{res.status});
        return;
    }

    std.debug.print("[*] Swarm ingestion complete.\n", .{});
}

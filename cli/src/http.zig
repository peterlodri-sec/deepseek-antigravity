const std = @import("std");
const models = @import("models.zig");

pub const ApiError = error{
    HttpError,
    ParseError,
    ApiReturnedError,
};

pub fn makeApiCall(
    io: std.Io,
    allocator: std.mem.Allocator,
    api_endpoint: []const u8,
    api_key: []const u8,
    provider: []const u8,
    model: []const u8,
    sys_msg: ?[]const u8,
    user_msg: []const u8,
) !models.ResponseMessage {
    var messages = std.ArrayList(models.Message).empty;
    defer messages.deinit(allocator);

    if (sys_msg) |sys| {
        try messages.append(allocator, .{ .role = "system", .content = sys });
    }
    try messages.append(allocator, .{ .role = "user", .content = user_msg });

    const req_payload = models.RequestPayload{
        .model = model,
        .messages = messages.items,
    };

    var payload_str = std.ArrayList(u8).empty;
    defer payload_str.deinit(allocator);
    const json_str = try std.fmt.allocPrint(allocator, "{}", .{std.json.fmt(req_payload, .{})});
    defer allocator.free(json_str);
    try payload_str.appendSlice(allocator, json_str);

    var client = std.http.Client{ .allocator = allocator, .io = io };
    defer client.deinit();

    var response_body = std.ArrayList(u8).empty;
    defer response_body.deinit(allocator);
    var response_writer = std.Io.Writer.fromArrayList(&response_body);

    const auth_header = try std.fmt.allocPrint(allocator, "Bearer {s}", .{api_key});
    defer allocator.free(auth_header);

    var extra_headers = std.ArrayList(std.http.Header).empty;
    defer extra_headers.deinit(allocator);
    try extra_headers.append(allocator, .{ .name = "Content-Type", .value = "application/json" });
    try extra_headers.append(allocator, .{ .name = "Authorization", .value = auth_header });
    if (std.mem.eql(u8, provider, "openrouter")) {
        try extra_headers.append(allocator, .{ .name = "HTTP-Referer", .value = "https://github.com/Tayzeus/deepseek-antigravity" });
        try extra_headers.append(allocator, .{ .name = "X-Title", .value = "Antigravity CLI" });
    }

    const res = client.fetch(.{
        .location = .{ .uri = try std.Uri.parse(api_endpoint) },
        .method = .POST,
        .payload = payload_str.items,
        .response_writer = &response_writer,
        .extra_headers = extra_headers.items,
    }) catch |err| {
        std.debug.print("Fetch Error: {any}\n", .{err});
        return ApiError.HttpError;
    };

    if (res.status != .ok) {
        std.debug.print("HTTP Error: {any}\n", .{res.status});
        return ApiError.HttpError;
    }

    const body = response_body.items;

    const parsed = std.json.parseFromSlice(models.ResponsePayload, allocator, body, .{ .ignore_unknown_fields = true }) catch |err| {
        // Might be an error payload
        if (std.json.parseFromSlice(models.ErrorPayload, allocator, body, .{ .ignore_unknown_fields = true })) |err_parsed| {
            defer err_parsed.deinit();
            if (err_parsed.value.@"error".message) |msg| {
                std.debug.print("API Error: {s}\n", .{msg});
            } else {
                std.debug.print("API Error: Unknown\n", .{});
            }
            return ApiError.ApiReturnedError;
        } else |_| {
            std.debug.print("Failed to parse response: {s}\nBody: {s}\n", .{ @errorName(err), body });
            return ApiError.ParseError;
        }
    };
    defer parsed.deinit();

    if (parsed.value.choices.len == 0) {
        return ApiError.ParseError;
    }

    // Clone the relevant parts into the arena allocator before freeing parsed JSON tree
    const choice_msg = parsed.value.choices[0].message;
    return models.ResponseMessage{
        .role = if (choice_msg.role) |r| try allocator.dupe(u8, r) else null,
        .content = if (choice_msg.content) |c| try allocator.dupe(u8, c) else null,
        .reasoning_content = if (choice_msg.reasoning_content) |rc| try allocator.dupe(u8, rc) else null,
    };
}

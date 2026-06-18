const std = @import("std");

pub const Message = struct {
    role: []const u8,
    content: []const u8,
};

pub const RequestPayload = struct {
    model: []const u8,
    messages: []const Message,
};

pub const ResponseMessage = struct {
    role: ?[]const u8 = null,
    content: ?[]const u8 = null,
    reasoning_content: ?[]const u8 = null,
};

pub const Choice = struct {
    message: ResponseMessage,
};

pub const ResponsePayload = struct {
    choices: []const Choice,
};

pub const ErrorDetail = struct {
    message: ?[]const u8 = null,
    type: ?[]const u8 = null,
};

pub const ErrorPayload = struct {
    @"error": ErrorDetail,
};

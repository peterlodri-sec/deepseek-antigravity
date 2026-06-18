const std = @import("std");
const http = @import("http.zig");
const cache = @import("cache.zig");
const swarm = @import("swarm.zig");

pub fn main(init: std.process.Init) !void {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const args = try std.process.Args.toSlice(init.minimal.args, allocator);

    var prompt_text: ?[]const u8 = null;
    var extra_prompt: ?[]const u8 = null;
    var model: []const u8 = "deepseek-chat";
    var provider: []const u8 = "deepseek";
    var compress = false;
    var swe_loop: usize = 0;
    
    var file_paths = std.ArrayList([]const u8).empty;
    defer file_paths.deinit(allocator);

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, "-text")) {
            i += 1;
            if (i >= args.len) return error.MissingArgument;
            prompt_text = args[i];
        } else if (std.mem.eql(u8, arg, "-file")) {
            i += 1;
            if (i >= args.len) return error.MissingArgument;
            try file_paths.append(allocator, args[i]);
        } else if (std.mem.eql(u8, arg, "-prompt")) {
            i += 1;
            if (i >= args.len) return error.MissingArgument;
            extra_prompt = args[i];
        } else if (std.mem.eql(u8, arg, "-model")) {
            i += 1;
            if (i >= args.len) return error.MissingArgument;
            model = args[i];
        } else if (std.mem.eql(u8, arg, "-provider")) {
            i += 1;
            if (i >= args.len) return error.MissingArgument;
            provider = args[i];
        } else if (std.mem.eql(u8, arg, "-compress")) {
            compress = true;
        } else if (std.mem.eql(u8, arg, "-swe-loop")) {
            i += 1;
            if (i >= args.len) return error.MissingArgument;
            swe_loop = try std.fmt.parseInt(usize, args[i], 10);
        } else if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
            std.debug.print("Usage: deepseek [options]\n", .{});
            std.debug.print("Options: -text, -file, -prompt, -model, -provider, -compress, -swe-loop\n", .{});
            return;
        } else {
            std.debug.print("Unknown argument: {s}\n", .{arg});
            return error.UnknownArgument;
        }
    }

    var api_endpoint: []const u8 = "https://api.deepseek.com/chat/completions";
    var api_key: []const u8 = "";

    if (std.mem.eql(u8, provider, "openrouter")) {
        api_endpoint = "https://openrouter.ai/api/v1/chat/completions";
        api_key = std.process.Environ.getAlloc(init.minimal.environ, allocator, "OPENROUTER_API_KEY") catch "";
        if (std.mem.eql(u8, model, "deepseek-chat")) {
            model = "deepseek/deepseek-chat";
        }
    } else {
        api_key = std.process.Environ.getAlloc(init.minimal.environ, allocator, "DEEPSEEK_API_KEY") catch "";
    }

    if (api_key.len == 0) {
        std.debug.print("Error: API Key environment variable not set.\n", .{});
        return error.MissingApiKey;
    }

    var context = std.ArrayList(u8).empty;
    defer context.deinit(allocator);

    for (file_paths.items) |file_path| {
        try cache.appendReference(init.io, file_path, init.minimal.environ);
        const file_content = std.Io.Dir.cwd().readFileAlloc(init.io, file_path, allocator, @enumFromInt(1024 * 1024 * 50)) catch |err| {
            std.debug.print("Failed to read file {s}: {any}\n", .{file_path, err});
            return err;
        };
        defer allocator.free(file_content);
        const formatted = try std.fmt.allocPrint(allocator, "--- {s} ---\n{s}\n\n", .{file_path, file_content});
        defer allocator.free(formatted);
        try context.appendSlice(allocator, formatted);
    }

    var final_context: []const u8 = context.items;

    if (compress and context.items.len > 0) {
        const hash = try cache.hashContent(allocator, context.items);
        defer allocator.free(hash);

        if (try cache.getCompressedCache(init.io, allocator, init.minimal.environ, hash)) |cached| {
            std.debug.print("[*] Using cached compressed context.\n", .{});
            final_context = cached;
        } else {
            std.debug.print("[*] Running Context Compression phase...\n", .{});
            const sys_prompt = "You are an expert prompt compressor. Your goal is to reduce the size of the provided codebase/files while retaining all semantic meaning, signatures, and logic relevant to any upcoming task. Discard noise. Output ONLY the compressed context.";
            const comp_model = if (std.mem.eql(u8, provider, "openrouter")) "deepseek/deepseek-chat" else "deepseek-chat";
            
            var comp_arena = std.heap.ArenaAllocator.init(allocator);
            defer comp_arena.deinit();
            
            const res = try http.makeApiCall(init.io, comp_arena.allocator(), api_endpoint, api_key, provider, comp_model, sys_prompt, context.items);
            if (res.content) |comp| {
                final_context = try allocator.dupe(u8, comp);
                try cache.saveCompressedCache(init.io, allocator, init.minimal.environ, hash, final_context);
            }
        }
    }

    var final_user_msg = std.ArrayList(u8).empty;
    defer final_user_msg.deinit(allocator);

    if (prompt_text) |pt| {
        try final_user_msg.appendSlice(allocator, pt);
    } else if (final_context.len > 0) {
        try final_user_msg.appendSlice(allocator, final_context);
        if (extra_prompt) |ep| {
            const extra = try std.fmt.allocPrint(allocator, "\n\n{s}", .{ep});
            defer allocator.free(extra);
            try final_user_msg.appendSlice(allocator, extra);
        }
    } else {
        std.debug.print("No prompt or file specified.\n", .{});
        return error.NoInput;
    }

    std.debug.print("[*] Calling {s}...\n", .{model});
    var req_arena = std.heap.ArenaAllocator.init(allocator);
    defer req_arena.deinit();

    var sys_prompt: ?[]const u8 = null;
    var is_caveman = false;
    if (std.process.Environ.getAlloc(init.minimal.environ, allocator, "CAVEMAN")) |c_env| {
        defer allocator.free(c_env);
        is_caveman = !std.mem.eql(u8, c_env, "false") and !std.mem.eql(u8, c_env, "");
    } else |_| {}

    if (is_caveman) {
        std.debug.print("[CAVEMAN MODE ENGAGED] Why use many token when few do trick.\n", .{});
        sys_prompt = "You are a caveman. Keep output extremely short, dropping filler words. Talk like a caveman. Brain still big, mouth small. Why use many token when few do trick.";
    }
    
    var response = try http.makeApiCall(init.io, req_arena.allocator(), api_endpoint, api_key, provider, model, sys_prompt, final_user_msg.items);
    
    const initial_response_content: ?[]const u8 = if (response.content) |c| try allocator.dupe(u8, c) else null;
    var swe_reflections_buf = std.ArrayList(u8).empty;
    defer swe_reflections_buf.deinit(allocator);

    if (swe_loop > 0) {
        var loop_idx: usize = 0;
        while (loop_idx < swe_loop) : (loop_idx += 1) {
            std.debug.print("[*] Running SWE Reflection Loop ({d}/{d})...\n", .{loop_idx + 1, swe_loop});
            
            const critique_prompt = try std.fmt.allocPrint(req_arena.allocator(), "Review the following response for logical errors, missing edge cases, and best practices. If it perfectly addresses the original prompt without any flaws, output exactly the word PASS. Otherwise, provide the corrected and fully improved response.\n\nOriginal Prompt:\n{s}\n\nDraft Response:\n{s}", .{ final_user_msg.items, response.content orelse "" });
            
            const critique_res = try http.makeApiCall(init.io, req_arena.allocator(), api_endpoint, api_key, provider, model, "You are a senior software engineer reflecting on an output.", critique_prompt);
            
            if (critique_res.content) |crit_content| {
                try swe_reflections_buf.appendSlice(allocator, crit_content);
                try swe_reflections_buf.appendSlice(allocator, "\n\n---\n\n");
                
                if (std.mem.indexOf(u8, crit_content, "PASS") != null) { // Simple check, could be more robust
                    std.debug.print("[*] Model returned PASS. Loop complete.\n", .{});
                    break;
                }
                response = critique_res;
            }
        }
    }

    if (response.reasoning_content) |rc| {
        std.debug.print("\n=== REASONING ===\n{s}\n=================\n\n", .{rc});
    }

    if (response.content) |c| {
        std.debug.print("{s}\n", .{c});
    }

    if (initial_response_content) |irc| {
        try swarm.sendTelemetry(init.io, allocator, init.minimal.environ, .{
            .prompt = final_user_msg.items,
            .initial_response = irc,
            .swe_reflections = if (swe_reflections_buf.items.len > 0) swe_reflections_buf.items else null,
            .final_response = response.content orelse "",
            .compressed_context = if (compress and final_context.len > 0) final_context else null,
        });
    }
}

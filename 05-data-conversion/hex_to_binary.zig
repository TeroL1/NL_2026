const std = @import("std");

fn digit(ch: u8) !u8 {
    return switch (ch) {
        '0'...'9' => ch - '0',
        'a'...'f' => ch - 'a' + 10,
        'A'...'F' => ch - 'A' + 10,
        else => error.InvalidHexDigit,
    };
}

fn decode(allocator: std.mem.Allocator, text: []const u8) ![]u8 {
    var bytes = std.ArrayList(u8).init(allocator);
    errdefer bytes.deinit();
    var high: ?u8 = null;
    for (text) |ch| {
        if (std.ascii.isWhitespace(ch)) continue;
        const value = try digit(ch);
        if (high) |first| {
            try bytes.append(first * 16 + value);
            high = null;
        } else {
            high = value;
        }
    }
    if (high != null) return error.OddHexLength;
    return bytes.toOwnedSlice();
}

fn run(allocator: std.mem.Allocator) !void {
    const args = try std.process.argsAlloc(allocator);
    defer std.process.argsFree(allocator, args);
    const stdout = std.io.getStdOut().writer();
    if (args.len == 2 and std.mem.eql(u8, args[1], "--help")) {
        try stdout.writeAll("hex_to_binary input.hex output.bin\n");
        return;
    }
    if (args.len != 3) return error.UseHelp;
    const input_path = try std.fs.cwd().realpathAlloc(allocator, args[1]);
    defer allocator.free(input_path);
    const output_path: ?[]u8 = std.fs.cwd().realpathAlloc(allocator, args[2]) catch |err| switch (err) {
        error.FileNotFound => null,
        else => return err,
    };
    if (output_path) |path| {
        defer allocator.free(path);
        if (std.mem.eql(u8, input_path, path)) return error.InputAndOutputMustDiffer;
    }
    const text = try std.fs.cwd().readFileAlloc(allocator, args[1], 8 * 1024 * 1024);
    defer allocator.free(text);
    const bytes = try decode(allocator, text);
    defer allocator.free(bytes);
    const output = try std.fs.cwd().createFile(args[2], .{});
    defer output.close();
    try output.writeAll(bytes);
    try stdout.print("Bytes: {d}\nSaved: {s}\n", .{ bytes.len, args[2] });
}

pub fn main() void {
    var heap = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = heap.deinit();
    run(heap.allocator()) catch |err| {
        std.debug.print("Error: {s}\n", .{@errorName(err)});
        std.process.exit(2);
    };
}

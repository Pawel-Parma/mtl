const std = @import("std");

const Token = @import("token.zig");
const Node = @import("node.zig");
const Declaration = @import("declaration.zig");

const File = @This();

allocator: std.mem.Allocator,

path: []const u8,
buffer: []const u8,
tokens: *const Token.Tokens = &.empty,
ast: *const std.ArrayList(Node) = &.empty,

pub fn init(io: std.Io, dir: std.Io.Dir, allocator: std.mem.Allocator, file_path: []const u8) !File {
    return .{
        .allocator = allocator,
        .path = file_path,
        .buffer = try dir.readFileAlloc(io, file_path, allocator, .unlimited),
    };
}

pub fn initFromBuffer(allocator: std.mem.Allocator, path: []const u8, source: []const u8) !File {
    return .{
        .allocator = allocator,
        .path = path,
        .buffer = try allocator.dupe(u8, source),
    };
}

pub fn deinit(self: File) void {
    self.allocator.free(self.buffer);
}

pub fn getLine(buffer: []const u8, line_start: usize, default: usize) []const u8 {
    const line_end = std.mem.indexOfScalarPos(u8, buffer, line_start, '\n') orelse default;
    return buffer[line_start..line_end];
}

test "No memory leaks" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const test_content = "const x = 69;\n";
    try tmp.dir.writeFile(io, .{
        .sub_path = "test.zig",
        .data = test_content,
    });

    const file = try File.init(io, tmp.dir, allocator, "test.zig");
    defer file.deinit();

    try std.testing.expectEqualStrings(test_content, file.buffer);
}

test "Get Line" {
    const src = "first line\nsecond line\nthird line";

    try std.testing.expectEqualStrings("first line", File.getLine(src, 0, src.len));
    try std.testing.expectEqualStrings("second line", File.getLine(src, 11, src.len));
    try std.testing.expectEqualStrings("third line", File.getLine(src, 23, src.len));
}

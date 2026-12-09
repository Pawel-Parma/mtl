const std = @import("std");

const Printer = @import("printer.zig");
const Token = @import("token.zig");

pub const Diagnostics = std.ArrayList(Diagnostic);

const Diagnostic = @This();
message: []const u8,
token: Token,
offset: bool,

pub fn init(allocator: std.mem.Allocator, comptime fmt: []const u8, args: anytype, token: Token, offset: bool) !Diagnostic {
    // TODO: fix io and color fmt
    const io = std.Io.Threaded.global_single_threaded.io();
    const istty = std.Io.File.stdout().isTty(io) catch unreachable;
    var message: []const u8 = undefined;
    if (istty) {
        message = try allocator.print(Printer.resolveColorFmt(fmt, false), args);
    } else {
        message = try allocator.print(Printer.resolveColorFmt(fmt, true), args);
    }
    return .{
        .message = message,
        .token = token,
        .offset = offset,
    };
}
pub fn deinit(self: *const Diagnostic, allocator: std.mem.Allocator) void {
    allocator.free(self.message);
}

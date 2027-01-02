const std = @import("std");

const Ansi = @import("ansi.zig");
const Token = @import("token.zig");

pub const Diagnostic = struct {
    message: []const u8,
    payload: Payload,

    pub const Payload = union(enum) {
        parser: struct {
            token: Token,
            offset: bool,
        },
        semantic: void,
    };

    pub fn init(allocator: std.mem.Allocator, supports_ansi: bool, comptime fmt: []const u8, args: anytype, payload: Payload) !Diagnostic {
        return .{
            .message = try resolveFmt(allocator, fmt, args, supports_ansi),
            .payload = payload,
        };
    }

    pub fn deinit(self: *const Diagnostic, allocator: std.mem.Allocator) void {
        allocator.free(self.message);
    }

    fn resolveFmt(allocator: std.mem.Allocator, comptime fmt: []const u8, args: anytype, supports_ansi: bool) ![]const u8 {
        if (supports_ansi) {
            return allocator.print(Ansi.resolveColorFmt(fmt, false), args);
        } else {
            return allocator.print(Ansi.resolveColorFmt(fmt, true), args);
        }
    }
};

const Diagnostics = @This();

allocator: std.mem.Allocator,
list: std.ArrayList(Diagnostic),
supports_ansi: bool,

pub fn init(io: std.Io, allocator: std.mem.Allocator) !Diagnostics {
    const supports_ansi = try std.Io.File.stdout().isTty(io);
    return .{
        .allocator = allocator,
        .list = .empty,
        .supports_ansi = supports_ansi,
    };
}

pub fn deinit(self: *Diagnostics) void {
    for (self.list.items) |item| {
        item.deinit(self.allocator);
    }
    self.list.deinit(self.allocator);
}

pub fn append(self: *Diagnostics, comptime fmt: []const u8, args: anytype, payload: Diagnostic.Payload) !void {
    try self.list.append(self.allocator, try .init(self.allocator, self.supports_ansi, fmt, args, payload));
}

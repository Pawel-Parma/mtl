const std = @import("std");

const Args = @This();

allocator: std.mem.Allocator,
options: Options,
args: []const [:0]const u8,
args_map: std.StringHashMap(?[]const u8),

pub const Options = struct {
    debug: bool,
    pub const default: Options = .{
        .debug = false,
    };
};

pub const Action = enum {
    Compile,
    PrintHelp,
    PrintVersion,
};

pub const version_text = "<Blue:0.0.0>\n";
pub const help_text =
    \\<Yellow:Usage:> <Green:mtl> <Dim:[options]> <Cyan:\<file_path\>>
    \\
    \\<Yellow:Options:>
    \\  <Cyan:-h>, <Cyan:--help>         Show help message
    \\  <Cyan:-v>, <Cyan:--version>      Print version
    \\  <Cyan:-d>, <Cyan:--debug>        Enable debug mode
    \\
;

pub fn init(allocator: std.mem.Allocator, raw_args: std.process.Args) !Args {
    const args = try raw_args.toSlice(allocator);
    return .{
        .allocator = allocator,
        .options = .default,
        .args = args,
        .args_map = try createArgsMap(allocator, args),
    };
}

pub fn initFromSlice(allocator: std.mem.Allocator, args: []const [:0]const u8) !Args {
    const args_dupe = try allocator.dupe([:0]const u8, args);
    return .{
        .allocator = allocator,
        .options = .default,
        .args = args_dupe,
        .args_map = try createArgsMap(allocator, args_dupe),
    };
}

pub fn deinit(self: *Args) void {
    self.allocator.free(self.args);
    self.args_map.deinit();
}

fn createArgsMap(allocator: std.mem.Allocator, args: []const [:0]const u8) !std.StringHashMap(?[]const u8) {
    var map = std.StringHashMap(?[]const u8).init(allocator);
    for (args[1..]) |arg| {
        if (std.mem.indexOfScalar(u8, arg, '=')) |i| {
            try map.put(arg[0..i], arg[(i + 1)..]);
        } else {
            try map.put(arg, null);
        }
    }
    return map;
}

fn contains(self: *const Args, comptime string: []const u8) bool {
    return self.args_map.contains(string);
}

pub fn process(self: *Args) Action {
    if (self.args.len == 1 or self.contains("--help") or self.contains("-h")) {
        return .PrintHelp;
    }

    if (self.contains("--version") or self.contains("-v")) {
        return .PrintVersion;
    }

    if (self.contains("--debug") or self.contains("-d")) {
        self.options.debug = true;
    }

    if (self.getMainFilePath() == null) {
        return .PrintHelp;
    }

    return .Compile;
}

pub fn getMainFilePath(self: *const Args) ?[]const u8 {
    for (self.args[1..]) |arg| {
        if (arg.len != 0 and arg[0] != '-') {
            return arg[0..];
        }
    }
    return null;
}

test "Version" {
    const allocator = std.testing.allocator;

    {
        var args = try Args.initFromSlice(allocator, &.{ "mtl", "--version" });
        defer args.deinit();
        try std.testing.expectEqual(Args.Action.PrintVersion, args.process());
    }
    {
        var args = try Args.initFromSlice(allocator, &.{ "mtl", "--version", "main.mtl" });
        defer args.deinit();
        try std.testing.expectEqual(Args.Action.PrintVersion, args.process());
    }
}

test "Help" {
    const allocator = std.testing.allocator;

    {
        var args = try Args.initFromSlice(allocator, &.{ "mtl", "-h" });
        defer args.deinit();
        try std.testing.expectEqual(Args.Action.PrintHelp, args.process());
    }

    {
        var args = try Args.initFromSlice(allocator, &.{ "mtl", "-h", "main.mtl" });
        defer args.deinit();
        try std.testing.expectEqual(Args.Action.PrintHelp, args.process());
    }
}

test "Debug" {
    const allocator = std.testing.allocator;

    var args = try Args.initFromSlice(allocator, &.{ "mtl", "--debug", "main.mtl" });
    defer args.deinit();
    try std.testing.expectEqual(Args.Action.Compile, args.process());
    try std.testing.expect(args.options.debug);
    try std.testing.expectEqualStrings("main.mtl", args.getMainFilePath().?);
}

test "Compile" {
    const allocator = std.testing.allocator;

    var args = try Args.initFromSlice(allocator, &.{ "mtl", "main.mtl" });
    defer args.deinit();
    try std.testing.expectEqual(Args.Action.Compile, args.process());
    try std.testing.expectEqualStrings("main.mtl", args.getMainFilePath().?);
}

const std = @import("std");

const Padded = @This();
pub var min_width: usize = 0;

pub fn clear() void {
    min_width = 0;
}

pub fn init(obj: anytype) Value(@TypeOf(obj)) {
    return .init(obj, 0);
}

pub fn initRMargin(obj: anytype, rmargin: usize) Value(@TypeOf(obj)) {
    return .init(obj, rmargin);
}

pub fn Value(T: type) type {
    return struct {
        const ValueT = @This();
        obj: T,
        width: usize,

        pub fn init(obj: T, rmargin: usize) ValueT {
            const width = std.fmt.count(formatSpec(), .{obj}) + rmargin;
            min_width = @max(min_width, width);
            return .{
                .obj = obj,
                .width = width,
            };
        }
        pub fn format(self: *const ValueT, w: *std.Io.Writer) std.Io.Writer.Error!void {
            try w.print(formatSpec(), .{self.obj});

            if (self.width < min_width) {
                try w.splatByteAll(' ', min_width - self.width);
            }
        }

        fn formatSpec() []const u8 {
            return switch (@typeInfo(T)) {
                .@"struct", .@"enum", .@"union", .@"opaque" => if (@hasDecl(T, "format")) "{f}" else "{}",
                .pointer => |ptr| switch (ptr.size) {
                    .slice => if (ptr.child == u8) "{s}" else "{any}",
                    .one => switch (@typeInfo(ptr.child)) {
                        .array => |arr| if (arr.child == u8) "{s}" else "{any}",
                        .@"struct", .@"enum", .@"union", .@"opaque" => if (@hasDecl(ptr.child, "format")) "{f}" else "{any}",
                        else => "{}",
                    },
                    else => "{}",
                },
                else => "{}",
            };
        }
    };
}

test "All" {
    var buf: [64]u8 = undefined;
    Padded.clear();
    const out = try std.fmt.bufPrint(&buf, "{f}|{f}|{f}", .{
        Padded.init(@as(u32, 42)),
        Padded.init(@as(u64, 12345)),
        Padded.init("hi"),
    });
    try std.testing.expectEqualStrings("42   |12345|hi   ", out);
}

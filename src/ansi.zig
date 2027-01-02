const std = @import("std");

const Ansi = @This();

pub const Code = enum {
    Reset,
    Dim,
    Bold,

    Black,
    Red,
    Green,
    Yellow,
    Blue,
    Magenta,
    Cyan,
    White,

    BrightBlack,
    BrightRed,
    BrightGreen,
    BrightYellow,
    BrightBlue,
    BrightMagenta,
    BrightCyan,
    BrightWhite,

    pub fn fromString(name: []const u8) ?Code {
        return std.meta.stringToEnum(Code, name);
    }

    pub fn code(self: Code) []const u8 {
        return switch (self) {
            .Reset => "\x1b[0m",
            .Dim => "\x1b[2m",
            .Bold => "\x1b[1m",

            .Black => "\x1b[30m",
            .Red => "\x1b[31m",
            .Green => "\x1b[32m",
            .Yellow => "\x1b[33m",
            .Blue => "\x1b[34m",
            .Magenta => "\x1b[35m",
            .Cyan => "\x1b[36m",
            .White => "\x1b[37m",

            .BrightBlack => "\x1b[90m",
            .BrightRed => "\x1b[91m",
            .BrightGreen => "\x1b[92m",
            .BrightYellow => "\x1b[93m",
            .BrightBlue => "\x1b[94m",
            .BrightMagenta => "\x1b[95m",
            .BrightCyan => "\x1b[96m",
            .BrightWhite => "\x1b[97m",
        };
    }
};

pub const ColorError = error{
    EmptyTag,
    UnknownCode,
    UnclosedTag,
};

fn parseCodes(comptime spec: []const u8) ![]const u8 {
    if (spec.len == 0) return ColorError.EmptyTag;
    comptime var codes: []const u8 = "";
    comptime var it = std.mem.splitScalar(u8, spec, '&');
    while (it.next()) |name| {
        const c = Code.fromString(name) orelse return ColorError.UnknownCode;
        codes = codes ++ c.code();
    }
    return if (codes.len > 0) codes else null;
}

pub fn tryResolveColorFmt(comptime fmt: []const u8, comptime strip: bool) ColorError![]const u8 {
    @setEvalBranchQuota(20000);
    comptime var i = 0;
    comptime var out: []const u8 = "";
    comptime {
        while (i < fmt.len) : (i += 1) {
            if (fmt[i] == '\\' and i + 1 < fmt.len and (fmt[i + 1] == '<' or fmt[i + 1] == '>')) {
                out = out ++ fmt[i + 1 .. i + 2];
                i += 1;
                continue;
            }

            if (fmt[i] == '<') {
                var end = i + 1;
                var depth: usize = 1;
                while (end < fmt.len and depth > 0) : (end += 1) {
                    if (fmt[end] == '\\' and end + 1 < fmt.len) {
                        end += 1;
                    } else if (fmt[end] == '<') {
                        depth += 1;
                    } else if (fmt[end] == '>') {
                        depth -= 1;
                    }
                }
                if (depth != 0) return ColorError.UnclosedTag;

                const inner = fmt[i + 1 .. end - 1];
                const colon = std.mem.indexOfScalar(u8, inner, ':');
                const codes = try parseCodes(if (colon) |c| inner[0..c] else inner);
                if (colon) |c| {
                    const body = try tryResolveColorFmt(inner[c + 1 ..], strip);
                    out = out ++ if (strip) body else codes ++ body ++ Code.Reset.code();
                } else if (!strip) {
                    out = out ++ codes;
                }
                i = end - 1;
                continue;
            }
            out = out ++ fmt[i .. i + 1];
        }
    }
    return out;
}

pub fn resolveColorFmt(comptime fmt: []const u8, comptime strip: bool) []const u8 {
    return tryResolveColorFmt(fmt, strip) catch |err| switch (err) {
        error.EmptyTag => @compileError("Empty ANSI color tag in: " ++ fmt),
        error.UnknownCode => @compileError("Unknown ANSI color code in: " ++ fmt),
        error.UnclosedTag => @compileError("Unclosed ANSI color tag '<' in: " ++ fmt),
    };
}

test "ResolveColorFmt" {
    const Info = struct {
        []const u8,
        bool,
        ColorError![]const u8,
    };
    const infos: []const Info = comptime &.{
        // simple
        .{ "not|<Red>red<Reset>|not", true, "not|red|not" },
        .{ "not|<Red>red<Reset>|not", false, "not|\x1b[31mred\x1b[0m|not" },
        .{ "not|<Red:red>|not", true, "not|red|not" },
        .{ "not|<Red:red>|not", false, "not|\x1b[31mred\x1b[0m|not" },

        // multiple
        .{ "not|<Magenta&Cyan&White&BrightBlack>color<Reset>|not", false, "not|\x1b[35m\x1b[36m\x1b[37m\x1b[90mcolor\x1b[0m|not" },
        .{ "not|<Magenta&Cyan&White&BrightBlack>color<Reset>|not", true, "not|color|not" },
        .{ "not|<Magenta&Cyan&White&BrightBlack:color>|not", false, "not|\x1b[35m\x1b[36m\x1b[37m\x1b[90mcolor\x1b[0m|not" },
        .{ "not|<Magenta&Cyan&White&BrightBlack:color>|not", true, "not|color|not" },

        // nested
        .{ "<Bold:<Cyan:nested>>", false, "\x1b[1m\x1b[36mnested\x1b[0m\x1b[0m" },
        .{ "<Bold:<Cyan:nested>>", true, "nested" },

        // escapes
        .{ "not|\\<Red\\>|not", false, "not|<Red>|not" },
        .{ "not|\\<Red\\>|not", true, "not|<Red>|not" },
        .{ "<Red:a \\> b>", false, "\x1b[31ma > b\x1b[0m" },
        .{ "<Red:a \\> b>", true, "a > b" },
        .{ "keep\\nbackslash", true, "keep\\nbackslash" },
        .{ "keep\\nbackslash", false, "keep\\nbackslash" },
        .{ "", false, "" },
        .{ "", true, "" },
        .{ "trail\\", false, "trail\\" },
        .{ "trail\\", true, "trail\\" },

        // errors
        .{ "<>", false, ColorError.EmptyTag },
        .{ "<>", true, ColorError.EmptyTag },
        .{ "<:text>", false, ColorError.EmptyTag },
        .{ "<:text>", true, ColorError.EmptyTag },

        .{ "<NotAColor>", false, ColorError.UnknownCode },
        .{ "<NotAColor>", true, ColorError.UnknownCode },
        .{ "<NotAColor:text>", false, ColorError.UnknownCode },
        .{ "<NotAColor:text>", true, ColorError.UnknownCode },
        .{ "<Red&Invalid:text>", false, ColorError.UnknownCode },
        .{ "<Red&Invalid:text>", true, ColorError.UnknownCode },

        .{ "<Red:unclosed", false, ColorError.UnclosedTag },
        .{ "<Red:unclosed", true, ColorError.UnclosedTag },
    };

    inline for (infos) |info| {
        const fmt = info[0];
        const strip = info[1];
        const e_expected = info[2];

        const resolved = comptime tryResolveColorFmt(fmt, strip);
        if (e_expected) |expected| {
            try std.testing.expectEqualStrings(expected, try resolved);
        } else |expected_error| {
            try std.testing.expectError(expected_error, resolved);
        }
    }
}

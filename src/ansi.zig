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

// TODO: I think this can be made better
pub fn resolveColorFmt(comptime fmt: []const u8, comptime strip: bool) []const u8 {
    @setEvalBranchQuota(10000);
    const espace_prefix = '\\';
    const open_char = '<';
    const close_char = '>';
    const sep_char = ':';

    comptime var out: []const u8 = "";
    comptime var i: usize = 0;
    while (i < fmt.len) : (i += 1) {
        if (fmt[i] == espace_prefix and i + 1 < fmt.len and (fmt[i + 1] == open_char or fmt[i + 1] == close_char)) {
            out = out ++ fmt[i + 1 .. i + 2];
            i += 1;
            continue;
        }

        if (fmt[i] != open_char) {
            out = out ++ fmt[i .. i + 1];
            continue;
        }

        const end_idx = a: {
            comptime var idx = i + 1;
            while (idx < fmt.len) : (idx += 1) {
                if (fmt[idx] == espace_prefix and idx + 1 < fmt.len and (fmt[idx + 1] == close_char or fmt[idx + 1] == open_char)) {
                    idx += 1;
                    continue;
                }
                if (fmt[idx] == close_char) break :a idx;
            }
            out = out ++ fmt[i .. i + 1];
            continue;
        };

        const inner = fmt[i + 1 .. end_idx];
        if (std.mem.indexOfScalar(u8, inner, sep_char)) |colon_idx| {
            const color_names = inner[0..colon_idx];
            const rest = inner[colon_idx + 1 ..];

            comptime var codes: []const u8 = "";
            comptime var all_valid = true;
            comptime var it = std.mem.splitScalar(u8, color_names, '&');
            while (it.next()) |color_name| {
                if (Ansi.Code.fromString(color_name)) |color| {
                    codes = codes ++ color.code();
                } else {
                    all_valid = false;
                    break;
                }
            }

            if (all_valid and codes.len > 0) {
                const inner_resolved = resolveColorFmt(rest, strip);
                if (strip) {
                    out = out ++ inner_resolved;
                } else {
                    out = out ++ codes ++ inner_resolved ++ Ansi.Code.Reset.code();
                }
                i = end_idx;
                continue;
            }
        } else {
            comptime var codes: []const u8 = "";
            comptime var all_valid = true;
            comptime var it = std.mem.splitScalar(u8, inner, '&');
            while (it.next()) |code_name| {
                if (Ansi.Code.fromString(code_name)) |code| {
                    codes = codes ++ code.code();
                } else {
                    all_valid = false;
                    break;
                }
            }

            if (all_valid and codes.len > 0) {
                if (!strip) {
                    out = out ++ codes;
                }
                i = end_idx;
                continue;
            }
        }
        // const inner = fmt[i + 1 .. end_idx];
        // if (std.mem.indexOfScalar(u8, inner, sep_char)) |colon_idx| {
        //     const color_name = inner[0..colon_idx];
        //     const rest = inner[colon_idx + 1 ..];
        //     const color_opt = Ansi.Code.fromString(color_name);
        //     if (color_opt) |color| {
        //         const inner_resolved = resolveColorFmt(rest, strip);
        //         if (strip) {
        //             out = out ++ inner_resolved;
        //         } else {
        //             out = out ++ color.code() ++ inner_resolved ++ Ansi.Code.Reset.code();
        //         }
        //         i = end_idx;
        //         continue;
        //     }
        // } else {
        //     const code_opt = Ansi.Code.fromString(inner);
        //     if (code_opt) |code| {
        //         if (!strip) {
        //             out = out ++ code.code();
        //         }
        //         i = end_idx;
        //         continue;
        //     }
        // }
        // out = out ++ fmt[i .. i + 1];
    }
    return out;
}

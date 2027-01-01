const std = @import("std");

const Unit = @import("unit.zig");
const Options = @import("args.zig").Options;
const Token = @import("token.zig");
const Node = @import("node.zig");
const Declaration = @import("declaration.zig");
const Semantic = @import("semantic.zig");
const Diagnostic = @import("diagnostic.zig");

const Printer = @This();
io: std.Io,
writer: *std.Io.Writer,

pub const Ansi = struct {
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

        pub fn fromString(name: []const u8) ?Ansi.Code {
            return std.meta.stringToEnum(Ansi.Code, name);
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
};

pub fn init(io: std.Io, writer: *std.Io.Writer) Printer {
    return .{
        .io = io,
        .writer = writer,
    };
}

pub fn flush(self: *const Printer) void {
    self.writer.flush() catch @panic("Could not flush");
}

pub fn print(self: *const Printer, comptime fmt: []const u8, args: anytype) void {
    self.writer.print(fmt, args) catch @panic("Print failed, you have much bigger problems rn\n");
}

pub fn dprint(self: *const Printer, comptime fmt: []const u8, args: anytype) void {
    self.print(fmt, args);
    self.flush();
}

pub fn dprintanyn(self: *const Printer, any: anytype) void {
    self.print("{any}\n", .{any});
    self.flush();
}

pub fn dprintsn(self: *const Printer, any: []const u8) void {
    self.print("{s}\n", .{any});
    self.flush();
}

pub fn printString(self: *const Printer, string: []const u8) void {
    self.print("{s}", .{string});
}

pub fn applyCode(self: *const Printer, code: Ansi.Code) void {
    const istty = std.Io.File.stdout().isTty(self.io) catch unreachable;
    if (istty) {
        self.print("{s}", .{code.code()});
    }
}

pub fn printColor(self: *const Printer, comptime fmt: []const u8, args: anytype) void {
    const istty = std.Io.File.stdout().isTty(self.io) catch unreachable;
    if (istty) {
        self.print(resolveColorFmt(fmt, false), args);
    } else {
        self.print(resolveColorFmt(fmt, true), args);
    }
}

pub fn printCode(self: *const Printer, code: Ansi.Code, comptime fmt: []const u8, args: anytype) void {
    self.applyCode(code);
    self.print(fmt, args);
    self.applyCode(.Reset);
}

pub fn printError(self: *const Printer, comptime fmt: []const u8, args: anytype) void {
    self.applyCode(.Bold);
    self.applyCode(.Red);
    self.printString("error: ");
    self.applyCode(.Reset);
    self.print(fmt, args);
}

pub fn pad(self: *const Printer, count: usize) void {
    for (0..count) |_| {
        self.printString(" ");
    }
}

fn printErrorLocation2(
    self: *const Printer,
    file_path: []const u8,
    line_number: usize,
    column: usize,
    msg: []const u8,
) void {
    self.applyCode(.Yellow);
    self.applyCode(.Bold);
    self.print("{s}:{d}:{d}: ", .{ file_path, line_number, column });
    self.applyCode(.Red);
    self.print("error: ", .{});
    self.applyCode(.Reset);
    self.printColor("{s}", .{msg});
}

fn printErrorUnderline(self: *const Printer, column: usize, token: Token, line: []const u8) void {
    var i: usize = 0;
    while (i < column) : (i += 1) {
        self.print(" ", .{});
    }
    self.printColor("<Red&Bold:^>", .{});
    var j: usize = 1;
    self.applyCode(.Red);
    self.applyCode(.Bold);
    while (j < token.len() and column + j < line.len and line[column + j] != '\n') : (j += 1) {
        self.print("~", .{});
    }
    self.applyCode(.Reset);
    self.print("\n", .{});
}

pub fn printSourceLine2(
    self: *const Printer,
    msg: []const u8,
    file: *const Unit,
    token_: Token,
    offset_token: bool,
) void {
    var token = token_;
    if (offset_token) {
        token.start += token.len();
    }

    var prev_line_number: usize = 1;
    var prev_line_start: usize = 0;

    var err_line_number: usize = 1;
    var err_line_start: usize = 0;
    for (file.buffer[0..token.start], 0..) |c, i| {
        if (c == '\n') {
            prev_line_number = err_line_number;
            prev_line_start = err_line_start;
            err_line_number += 1;
            err_line_start = i + 1;
        }
    }

    var next_line_number: usize = err_line_number;
    var next_line_start: usize = 0;
    for (file.buffer[token.end..], token.end..) |c, i| {
        if (c == '\n') {
            next_line_number += 1;
            next_line_start = i + 1;
            break;
        }
    }

    const prev_line = blk: {
        if (prev_line_number != err_line_number) {
            break :blk Unit.getLine(file.buffer, prev_line_start, file.buffer.len);
        }
        break :blk "";
    };
    const err_line = Unit.getLine(file.buffer, err_line_start, file.buffer.len);
    const next_line = blk: {
        if (next_line_number != err_line_number) {
            break :blk Unit.getLine(file.buffer, next_line_start, file.buffer.len);
        }
        break :blk "";
    };

    const err_column = token.start - err_line_start;
    self.printErrorLocation2(file.path, err_line_number, err_column, msg);

    const max_line = @max(err_line_number, next_line_number);
    const max_digits = std.math.log10_int(max_line | 1) + 1;

    if (prev_line_number != err_line_number) {
        const prev_digits = std.math.log10_int(prev_line_number | 1) + 1;
        self.pad(max_digits - prev_digits);
        self.printColor("<Blue: {} |> {s}\n", .{ prev_line_number, prev_line });
    }

    const err_digits = std.math.log10_int(err_line_number | 1) + 1;
    self.pad(max_digits - err_digits);
    self.printColor("<Blue: {} |> {s}\n", .{ err_line_number, err_line });
    self.pad(max_digits);
    self.printColor("  <Blue:|> ", .{});
    self.printErrorUnderline(err_column, token, err_line);
    if (next_line_number != err_line_number) {
        const next_digits = std.math.log10_int(next_line_number | 1) + 1;
        self.pad(max_digits - next_digits);
        self.printColor("<Blue: {} |> {s}\n", .{ next_line_number, next_line });
    }
    self.print("\n", .{});
}

pub fn printSourceLine(
    self: *const Printer,
    comptime fmt: []const u8,
    args: anytype,
    unit: Unit,
    token_: Token,
    offset_token: bool,
) void {
    const istty = std.Io.File.stdout().isTty(self.io) catch unreachable;
    var buf: [2048]u8 = undefined;
    const message = if (istty)
        std.fmt.bufPrint(&buf, resolveColorFmt(fmt, false), args) catch unreachable
    else
        std.fmt.bufPrint(&buf, resolveColorFmt(fmt, true), args) catch unreachable;

    self.printSourceLine2(message, unit, token_, offset_token);
}

pub fn printDiagnostics(self: *const Printer, unit: *Unit, diagnostics: Diagnostic.Diagnostics) void {
    for (diagnostics.items) |diag| {
        self.printSourceLine2(diag.message, unit, diag.token, diag.offset);
    }
}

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

pub fn printTokens(self: *const Printer, buffer: []const u8, tokens: Token.Tokens) void {
    self.printColor("\n=== TOKENS (<Yellow:{d}>) ===\n", .{tokens.items.len});
    const max_len = std.fmt.count("{d}", .{tokens.items.len});
    for (tokens.items, 0..) |token, i| {
        self.printColor("<Magenta:{d}>: ", .{i});
        const current_len = std.fmt.count("{d}", .{i});
        self.pad(max_len - current_len);
        self.printColor("<Blue:{any}> (start=<Yellow:{d}>) (end=<Yellow:{d}>) (token.string=<Green:\"{s}\">)\n", .{
            token.kind,
            token.start,
            token.end,
            token.string(buffer),
        });
    }
    self.printString("=== TOKENS END ===\n\n");
    self.flush();
}

pub fn printAst(self: *const Printer, allocator: std.mem.Allocator, unit: *const Unit) void {
    self.printColor("\n=== AST (<Yellow:{d}>) ===\n", .{unit.ast.items.len});
    var depth_time: std.ArrayList(usize) = .empty;
    defer depth_time.deinit(allocator);
    for (unit.ast.items) |node| {
        for (depth_time.items, 0..) |remaining, i| {
            if (depth_time.items.len - 1 == i) {
                self.printString(if (remaining > 1) "├─" else "└─");
            } else {
                self.printString(if (remaining > 0) "│  " else "   ");
            }
        }
        const kind_color_code: Printer.Ansi.Code = if (depth_time.items.len % 2 == 1) .Blue else .Magenta;
        self.printCode(kind_color_code, "{any}", .{node.kind});
        self.printColor(" (children=<Yellow:{d}>) (token_index=", .{node.children});
        const token_index_color_code: Printer.Ansi.Code = if (node.token_index) |_| .Yellow else .Red;
        self.printCode(token_index_color_code, "{?d}", .{node.token_index});
        if (node.token(unit)) |token| {
            self.printColor(") (token.kind=<Cyan:{any}>) (token_string=<Green:\"{s}\">", .{
                token.kind,
                token.string(unit.buffer),
            });
        }
        self.printString(")\n");

        if (depth_time.items.len > 0) {
            depth_time.items[depth_time.items.len - 1] -= 1;
        }
        if (node.children > 0) {
            depth_time.append(allocator, node.children) catch @panic("Could not append OutOfMemory");
        }
        while (depth_time.items.len > 0 and depth_time.getLast() == 0) {
            _ = depth_time.pop().?;
        }
    }
    self.printString("=== AST END ===\n");
    self.flush();
}

pub fn printScopes(self: *const Printer, unit: Unit, semantic: *Semantic) void {
    self.printColor("\n=== SCOPES (<Yellow:{d}>) ===\n", .{semantic.all_scopes.items.len + 1});
    self.printColor(" Scope <Yellow:global> {s}:\n", .{unit.path});
    self.printScope(unit.allocator, semantic.global_scope);
    for (semantic.all_scopes.items, 0..) |scope, i| {
        self.printColor(" Scope <Yellow:{d}>:\n", .{i});
        self.printScope(unit.allocator, scope);
    }
    self.printString("=== SCOPES END ===\n\n");
    self.flush();
}

fn printScope(self: *const Printer, allocator: std.mem.Allocator, scope: *std.StringHashMap(Declaration)) void {
    var max_kind_len: usize = 0;
    var max_name_len: usize = 0;
    var max_symbol_len: usize = 0;
    var it = scope.iterator();
    const Entry = struct {
        name: []const u8,
        decl: Declaration,

        fn lessThan(_: void, a: @This(), b: @This()) bool {
            return std.mem.lessThan(u8, a.name, b.name);
        }
    };
    var list = std.ArrayList(Entry).empty;
    defer list.deinit(allocator);

    while (it.next()) |entry| {
        const decl = entry.value_ptr.*;
        const name = entry.key_ptr.*;
        list.append(allocator, .{ .name = name, .decl = decl }) catch @panic("Could not append OutOfMemory");

        const kind_len = std.fmt.count("{any}", .{decl.kind});
        const smbl_len = std.fmt.count("{any}", .{decl.symbol_type});
        if (kind_len > max_kind_len) max_kind_len = kind_len;
        if (name.len > max_name_len) max_name_len = name.len;
        if (smbl_len > max_symbol_len) max_symbol_len = smbl_len;
    }
    std.sort.block(
        Entry,
        list.items,
        {},
        Entry.lessThan,
    );

    for (list.items) |entry| {
        const name = entry.name;
        const declaration = entry.decl;

        self.printColor("  <Blue:{any}>", .{declaration.kind});
        const kind_len = std.fmt.count("{any}", .{declaration.kind});
        self.pad(max_kind_len - kind_len);

        self.printColor(" | <Green:{s}>", .{name});
        self.pad(max_name_len - name.len);

        self.printColor(" | <Cyan:{any}>", .{declaration.symbol_type});
        const symbol_len = std.fmt.count("{any}", .{declaration.symbol_type});
        self.pad(max_symbol_len - symbol_len);
        self.printString(" |\n");
    }
}

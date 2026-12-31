const std = @import("std");

const Args = @import("args.zig");
const Unit = @import("unit.zig");
const Printer = @import("printer.zig");
const Diagnostic = @import("diagnostic.zig");

const Tokenizer = @import("tokenizer.zig");
const Parser = @import("parser.zig");
const Semantic = @import("semantic.zig");

pub const Report = struct {
    processed_loc_total: usize,
    processed_loc_code: usize,
    total_time_taken: std.Io.Duration,
    tokenizer_time_taken: std.Io.Duration,
    parser_time_taken: std.Io.Duration,
    semantic_time_taken: std.Io.Duration,

    pub const PaddedDuration = struct {
        duration: std.Io.Duration,
        width: usize = 10,

        pub fn format(self: PaddedDuration, w: *std.Io.Writer) std.Io.Writer.Error!void {
            var buf: [32]u8 = undefined;
            const text = std.fmt.bufPrint(&buf, "{f}", .{self.duration}) catch unreachable;
            try w.writeAll(text);
            if (text.len < self.width) {
                try w.splatByteAll(' ', self.width - text.len);
            }
        }
    };

    pub fn pad(duration: std.Io.Duration) PaddedDuration {
        return .{ .duration = duration };
    }

    pub const Throughput = struct {
        lines: usize,
        duration: std.Io.Duration,

        pub fn format(self: Throughput, w: *std.Io.Writer) std.Io.Writer.Error!void {
            const ns = self.duration.nanoseconds;
            if (ns == 0) return w.writeAll("0 loc/s");
            if (ns < 0) @panic("Can't go back in time");

            const loc_per_sec = (@as(f64, @floatFromInt(self.lines)) * std.time.ns_per_s) / @as(f64, @floatFromInt(ns));

            inline for (.{
                .{ .magnitude = 1_000_000, .precision = "2", .suffix = "M" },
                .{ .magnitude = 1_000, .precision = "1", .suffix = "k" },
                .{ .magnitude = 1, .precision = "0", .suffix = "" },
            }) |unit| {
                if (loc_per_sec >= unit.magnitude) {
                    return w.print("{d:." ++ unit.precision ++ "}" ++ unit.suffix ++ " loc/s", .{loc_per_sec / unit.magnitude});
                }
            }
            return w.writeAll(" 0 loc/s");
        }
    };

    pub fn totalThroughput(self: Report) Throughput {
        return .{
            .lines = self.processed_loc_code,
            .duration = self.total_time_taken,
        };
    }

    pub fn tokenizerThroughput(self: Report) Throughput {
        return .{
            .lines = self.processed_loc_code,
            .duration = self.tokenizer_time_taken,
        };
    }

    pub fn parserThroughput(self: Report) Throughput {
        return .{
            .lines = self.processed_loc_code,
            .duration = self.parser_time_taken,
        };
    }

    pub fn semanticThroughput(self: Report) Throughput {
        return .{
            .lines = self.processed_loc_code,
            .duration = self.semantic_time_taken,
        };
    }
};

const Compiler = @This();

io: std.Io,
allocator: std.mem.Allocator,
printer: Printer,
args: *const Args,
unit: *Unit,
diagnostics: *Diagnostic.Diagnostics,

pub fn init(io: std.Io, allocator: std.mem.Allocator, printer: Printer, args: *const Args, unit: *Unit, diagnostics: *Diagnostic.Diagnostics) Compiler {
    return .{
        .io = io,
        .allocator = allocator,
        .printer = printer,
        .args = args,
        .unit = unit,
        .diagnostics = diagnostics,
    };
}

const clock: std.Io.Clock = .awake;

pub fn compile(self: *Compiler) !Report {
    const start_time = std.Io.Clock.now(clock, self.io);

    var tokenizer = Tokenizer.init(self.unit.buffer);
    self.unit.tokens = try tokenizer.tokenize(self.allocator, true);
    const end_tokenizer_time = std.Io.Clock.now(clock, self.io);

    var parser = Parser.init(self.allocator, self.unit, self.diagnostics);
    try parser.parse();
    self.unit.ast = try parser.ast.clone(self.allocator); // TODO; remove clone
    const end_parser_time = std.Io.Clock.now(clock, self.io);

    var semantic = try Semantic.init(self.allocator, self.printer, self.unit);
    try semantic.analyze();
    // TODO; this printing could be done outside
    if (self.args.options.debug) {
        self.printer.printScopes(self.unit.*, &semantic);
    }
    const end_semantic_time = std.Io.Clock.now(clock, self.io);

    const end_time = std.Io.Clock.now(.awake, self.io);
    return .{
        .processed_loc_total = tokenizer.processed_loc_total,
        .processed_loc_code = tokenizer.processed_loc_code,
        .total_time_taken = start_time.durationTo(end_time),
        .tokenizer_time_taken = start_time.durationTo(end_tokenizer_time),
        .parser_time_taken = end_tokenizer_time.durationTo(end_parser_time),
        .semantic_time_taken = end_parser_time.durationTo(end_semantic_time),
    };
}

test "Compiles Valid Source Code" {
    const io = std.testing.io;
    // TODO: change when memory leaks in parser addressed
    // const allocator = std.testing.allocator;
    const allocator = std.heap.page_allocator;

    const src =
        \\ fn sqrt(x: u64) u64 {
        \\  // TODO: 
        \\  return x;
        \\ }
        \\ pub fn main() void {
        \\  const a = 1;
        \\  const b = 2;
        \\  const c = 4;
        \\  const delta = sqrt(b * b - 4 * a * c);
        \\  const x1 = (- b + delta) / (2 * a);
        \\  const x2 = (- b - delta) / (2 * a);
        \\  _ = x1;
        \\  _ = x2;
        \\ }
    ;
    var file = try Unit.initFromBuffer(allocator, "does not exist", src);
    defer file.deinit();

    var args = try Args.initFromSlice(allocator, &.{""});
    defer args.deinit();
    var buffer: [128]u8 = undefined;
    var discarding_writer = std.Io.Writer.Discarding.init(&buffer);
    const printer = Printer.init(io, &discarding_writer.writer);

    // TODO:
    var diagnostics: Diagnostic.Diagnostics = .empty;

    var compiler = Compiler.init(io, allocator, printer, &args, &file, &diagnostics);
    // TODO:
    _ = try compiler.compile();
}

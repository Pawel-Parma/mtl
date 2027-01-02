const std = @import("std");

const Unit = @import("unit.zig");
const Diagnostics = @import("diagnostics.zig");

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

pub fn init(io: std.Io, allocator: std.mem.Allocator) Compiler {
    return .{
        .io = io,
        .allocator = allocator,
    };
}

const clock: std.Io.Clock = .awake;

pub fn compile(self: *Compiler, unit: *Unit, diagnostics: *Diagnostics) !Report {
    const start_time = std.Io.Clock.now(clock, self.io);

    var tokenizer = Tokenizer.init(unit.buffer);
    unit.tokens = try tokenizer.tokenize(self.allocator);
    const end_tokenizer_time = std.Io.Clock.now(clock, self.io);

    var parser = Parser.init(self.allocator, unit, diagnostics);
    try parser.parse();
    unit.ast = parser.ast;
    const end_parser_time = std.Io.Clock.now(clock, self.io);

    var semantic = try Semantic.init(self.allocator, unit, diagnostics);
    defer semantic.deinit();
    try semantic.analyze();
    unit.global_scope = semantic.global_scope;
    unit.all_scopes = semantic.all_scopes;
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
    const allocator = std.testing.allocator;

    const src =
        \\ fn lerp(a: f64, b: f64, t: f64) f64 {
        \\     return a + (b - a) * t;
        \\ }
        \\ pub fn main() void {
        \\     const start = 10.0;
        \\     const end = 50.0;
        \\     const mid = lerp(start, end, 0.5);
        \\     var total := mid * 2.0;
        \\     total -= start;
        \\     _ = total;
        \\ }
    ;
    var unit = try Unit.initFromBuffer(allocator, "does not exist", src);
    defer unit.deinit();

    var diagnostics: Diagnostics = try .init(io, allocator);
    defer diagnostics.deinit();

    var compiler = Compiler.init(io, allocator);
    const result = try compiler.compile(&unit, &diagnostics);
    try std.testing.expect(diagnostics.list.items.len == 0);

    try std.testing.expect(result.processed_loc_total >= result.processed_loc_code);
    const total_time_taken = result.total_time_taken.nanoseconds;
    const tokenizer_time_taken = result.tokenizer_time_taken.nanoseconds;
    const parser_time_taken = result.parser_time_taken.nanoseconds;
    const semantic_time_taken = result.semantic_time_taken.nanoseconds;

    try std.testing.expect(total_time_taken > 0);
    try std.testing.expect(tokenizer_time_taken > 0);
    try std.testing.expect(parser_time_taken > 0);
    try std.testing.expect(semantic_time_taken > 0);

    try std.testing.expect(total_time_taken > tokenizer_time_taken);
    try std.testing.expect(total_time_taken > parser_time_taken);
    try std.testing.expect(total_time_taken > semantic_time_taken);
}

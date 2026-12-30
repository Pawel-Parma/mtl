const std = @import("std");

const Args = @import("args.zig");
const Unit = @import("unit.zig");
const Printer = @import("printer.zig");

const Tokenizer = @import("tokenizer.zig");
const Parser = @import("parser.zig");
const Semantic = @import("semantic.zig");

const Compiler = @This();

allocator: std.mem.Allocator,
printer: Printer,
args: *const Args,
unit: *Unit,

pub fn init(allocator: std.mem.Allocator, printer: Printer, args: *const Args, unit: *Unit) Compiler {
    return .{
        .allocator = allocator,
        .printer = printer,
        .args = args,
        .unit = unit,
    };
}

pub fn compile(self: *Compiler) !void {
    var tokenizer = Tokenizer.init(self.unit.buffer);
    self.unit.tokens = try tokenizer.tokenize(self.allocator);
    if (self.args.options.debug) {
        self.printer.printTokens(self.unit.buffer, self.unit.tokens);
    }

    var parser = Parser.init(self.allocator, self.unit.*);
    errdefer self.printer.printDiagnostics(self.unit.*, parser.diagnostics.items);
    try parser.parse();
    self.unit.ast = parser.ast;
    if (self.args.options.debug) {
        self.printer.printAst(self.allocator, self.unit.*);
    }

    var semantic = try Semantic.init(self.allocator, self.printer, self.unit.*);
    try semantic.analyze();
    if (self.args.options.debug) {
        self.printer.printScopes(self.unit.*, &semantic);
    }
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

    var compiler = Compiler.init(allocator, printer, &args, &file);
    try compiler.compile();
}

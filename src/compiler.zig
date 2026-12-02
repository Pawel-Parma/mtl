const std = @import("std");

const Args = @import("args.zig");
const File = @import("file.zig");
const Printer = @import("printer.zig");

const Tokenizer = @import("tokenizer.zig");
const Parser = @import("parser.zig");
const Semantic = @import("semantic.zig");

const Compiler = @This();

allocator: std.mem.Allocator,
args: Args,
file: File,
printer: Printer,

pub fn init(allocator: std.mem.Allocator, args: Args, file: File, printer: Printer) Compiler {
    return .{
        .allocator = allocator,
        .args = args,
        .file = file,
        .printer = printer,
    };
}

pub fn compile(self: *Compiler) !void {
    var tokenizer = Tokenizer.init(self.allocator, self.file.buffer);
    try tokenizer.tokenize();
    self.file.tokens = &tokenizer.tokens;
    if (self.args.options.debug) {
        self.printer.printTokens(self.file.buffer, tokenizer.tokens);
    }

    var parser = Parser.init(self.allocator, self.printer, self.file);
    try parser.parse();
    self.file.ast = &parser.ast;
    if (self.args.options.debug) {
        self.printer.printAst(self.allocator, self.file);
    }

    var semantic = try Semantic.init(self.allocator, self.printer, self.file);
    try semantic.analyze();
    if (self.args.options.debug) {
        self.printer.printScopes(self.file, &semantic);
    }
}

test "Compiles Valid Source Code" {
    const allocator = std.testing.allocator;

    const src =
        \\ pub fn main() void {
        \\  const x = 1;
        \\  _ = x;
        \\ }
    ;
    const file = try File.initFromBuffer(allocator, "does not exist", src);
    defer file.deinit();

    // TODO:
    // const args = Args{ .options = .{ .debug = false } };
    // const printer = Printer{};
    // TODO:
    // var compiler = Compiler.init(allocator, args, file, printer);
    // try compiler.compile();
}

const std = @import("std");

const Args = @import("args.zig");
const Printer = @import("printer.zig");
const Padded = @import("padded.zig");
const Unit = @import("unit.zig");
const Diagnostics = @import("diagnostics.zig");
const Compiler = @import("compiler.zig");

const Code = enum(u8) {
    Success = 0,
    OutOfMemory,
    ReadingFileFailed,
    DiagnosticsInitializationFailed,
    ParsingFailed,
    SemanticAnalysisFailed,

    fn value(self: *const Code) u8 {
        return @backingInt(self.*);
    }
};

pub fn main(init: std.process.Init) u8 {
    const io = init.io;
    // TODO: probably the best if the arena allocator was not passed into init but they should create their own arena when needed
    const arena_allocator = init.arena.allocator();

    var buffer: [2048]u8 = undefined;
    var stdout_file_writer = std.Io.File.stdout().writer(io, &buffer);
    const printer = Printer.init(io, &stdout_file_writer.interface);
    defer printer.flush();

    var args = Args.init(arena_allocator, init.minimal.args) catch |err| {
        printer.printError("Failed to allocate program arguments: {any}\n", .{err});
        return Code.OutOfMemory.value();
    };
    defer args.deinit();
    switch (args.process()) {
        .PrintVersion => {
            printer.printColor(Args.version_text, .{});
        },
        .PrintHelp => {
            printer.printColor(Args.help_text, .{});
        },
        .Compile => {
            const file_path = args.getMainFilePath().?;
            var unit = Unit.init(io, std.Io.Dir.cwd(), arena_allocator, file_path) catch |err| {
                printer.printError("Failed to read file: {any}\n", .{err});
                return Code.ReadingFileFailed.value();
            };
            defer unit.deinit();

            var diagnostics: Diagnostics = Diagnostics.init(io, arena_allocator) catch |err| { // TODO: ?
                printer.printError("Failed to initialize diagnostics: {any}\n", .{err});
                return Code.DiagnosticsInitializationFailed.value();
            };
            defer diagnostics.deinit();
            defer printer.printDiagnostics(&unit, diagnostics);

            var compiler = Compiler.init(io, arena_allocator);
            const report = compiler.compile(&unit, &diagnostics) catch |err| {
                if (args.options.debug) {
                    if (unit.tokens.items.len > 0) printer.printTokens(unit.buffer, unit.tokens);
                    if (unit.ast.items.len > 0) printer.printAst(arena_allocator, &unit);
                    if (unit.global_scope != null) printer.printScopes(&unit);
                }
                switch (err) {
                    error.OutOfMemory => {
                        printer.printError("Out of memory\n", .{});
                        return Code.OutOfMemory.value();
                    },
                    error.ParsingFailed => {
                        printer.printError("Parsing failed\n", .{});
                        return Code.ParsingFailed.value();
                    },
                    error.SemanticAnalysisFailed => {
                        printer.printError("Semantic analysis failed\n", .{});
                        return Code.SemanticAnalysisFailed.value();
                    },
                }
            };

            if (args.options.debug) {
                printer.printTokens(unit.buffer, unit.tokens);
                printer.printAst(arena_allocator, &unit);
                printer.printScopes(&unit);
            }

            printer.printColor(
                \\
                \\Lines processed: <Cyan:{}> code <BrightBlack:({} total)>
                \\Total time:  <Green&Bold:{f}> <BrightBlack:({f})>
                \\  Tokenizer: <Blue:{f}> <BrightBlack:({f})>
                \\  Parser:    <Blue:{f}> <BrightBlack:({f})>
                \\  Semantic:  <Blue:{f}> <BrightBlack:({f})>
                \\
            , .{
                report.processed_loc_code,                report.processed_loc_total,
                Padded.init(report.total_time_taken),     report.totalThroughput(),
                Padded.init(report.tokenizer_time_taken), report.tokenizerThroughput(),
                Padded.init(report.parser_time_taken),    report.parserThroughput(),
                Padded.init(report.semantic_time_taken),  report.semanticThroughput(),
            });
            Padded.clear();

            return Code.Success.value();
        },
    }

    return Code.Success.value();
}

test "force other tests" {
    std.testing.refAllDecls(@This());
}

const std = @import("std");

const Args = @import("args.zig");
const Printer = @import("printer.zig");
const File = @import("file.zig");
const Compiler = @import("compiler.zig");

const Code = struct {
    const Success: u8 = 0;
    const OutOfMemory: u8 = 1;
    const NoFilePathProvided: u8 = 2;
    const ReadingFileFailed: u8 = 3;
    const ParsingFailed: u8 = 4;
    const SemanticAnalysisFailed: u8 = 5;
};

pub fn main(init: std.process.Init) u8 {
    const io = init.io;
    const arena_allocator = init.arena.allocator();

    var buffer: [2048]u8 = undefined;
    var stdout_file_writer = std.Io.File.stdout().writer(io, &buffer);
    const printer = Printer.init(io, &stdout_file_writer);
    defer printer.flush();

    var args = Args.init(arena_allocator, printer, init.minimal.args) catch |err| {
        printer.printError("Failed to allocate program arguments: {any}\n", .{err});
        return Code.OutOfMemory;
    };
    defer args.deinit();
    if (args.process()) {
        return Code.Success;
    }

    const file_path = args.getMainFilePath() orelse {
        printer.printError("Did not provide a file path\n", .{});
        args.printUsage();
        return Code.NoFilePathProvided;
    };

    const file = File.init(io, std.Io.Dir.cwd(), arena_allocator, file_path) catch |err| {
        printer.printError("Failed to read file: {any}\n", .{err});
        return Code.ReadingFileFailed;
    };

    var compiler = Compiler.init(arena_allocator, args, file, printer);
    compiler.compile() catch |err| switch (err) {
        error.OutOfMemory => {
            printer.printError("Out of memort\n", .{});
            return Code.OutOfMemory;
        },
        error.ParsingFailed => {
            printer.printError("Parsing failed\n", .{});
            return Code.ParsingFailed;
        },
        error.SemanticAnalysisFailed => {
            printer.printError("Semantic analysis failed\n", .{});
            return Code.SemanticAnalysisFailed;
        },
    };

    return Code.Success;
}

test "force other tests" {
    std.testing.refAllDecls(@This());
}

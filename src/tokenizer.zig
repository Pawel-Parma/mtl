const std = @import("std");

const Token = @import("token.zig");

const Tokenizer = @This();
allocator: std.mem.Allocator,

buffer: []const u8,
tokens: Token.Tokens,
index: usize,

pub const Error = error{} || std.mem.Allocator.Error;

pub fn init(allocator: std.mem.Allocator, buffer: []const u8) Tokenizer {
    return .{
        .allocator = allocator,
        .buffer = buffer,
        .tokens = .empty,
        .index = 0,
    };
}

pub fn deinit(self: *Tokenizer) void {
    self.tokens.deinit(self.allocator);
}

pub fn tokenize(self: *Tokenizer) Error!void {
    try self.ensureTokensCapacity();
    while (!self.isAtEnd()) {
        const token = self.nextToken();
        switch (token.kind) {
            .Newline, .Whitespace => continue,
            else => {},
        }
        try self.tokens.append(self.allocator, token);
    }

    try self.tokens.append(self.allocator, .{ .kind = .Eof, .start = self.buffer.len, .end = self.buffer.len });
}

pub fn nextToken(self: *Tokenizer) Token {
    std.debug.assert(!self.isAtEnd());
    return switch (self.peek()) {
        '\r', '\n' => self.newlineToken(),
        ' ', '\t' => self.whitespaceToken(),
        '(', ')', '{', '}', ',', '.', ';', '@' => self.charToken(),
        ':', '=', '+', '-', '*', '%', '!', '&', '|', '^', '>', '<' => self.charEqualsToken(),
        '/' => self.slashToken(),
        '_' => self.underscoreToken(),
        'a'...'z', 'A'...'Z' => self.identifierToken(),
        '0'...'9' => self.numberLiteralToken(),
        else => self.invalidByte(),
    };
}

inline fn ensureTokensCapacity(self: *Tokenizer) !void {
    try self.tokens.ensureTotalCapacityPrecise(self.allocator, self.buffer.len / 3);
}

inline fn advance(self: *Tokenizer) void {
    self.index += 1;
}

inline fn advanceGetIndex(self: *Tokenizer) usize {
    self.index += 1;
    return self.index - 1;
}

fn advanceOsNewlineGetIndex(self: *Tokenizer) usize {
    std.debug.assert(!self.isAtEnd());
    var to_advance: u32 = 1;
    if (self.peek() == '\r' and self.peekNext() == '\n') {
        to_advance = 2;
    }

    self.index += to_advance;
    return self.index - to_advance;
}

inline fn advanceDigits(self: *Tokenizer, comptime isDigit: fn (u8) callconv(.@"inline") bool) void {
    std.debug.assert(isDigit(self.peek()));
    while (isDigit(self.peek()) or self.peek() == '_') {
        self.advance();
    }
}

inline fn peekAt(self: *const Tokenizer, offset: usize) u8 {
    return if (self.index + offset < self.buffer.len) self.buffer[self.index + offset] else 0;
}

inline fn peek(self: *const Tokenizer) u8 {
    return self.peekAt(0);
}

inline fn peekNext(self: *const Tokenizer) u8 {
    return self.peekAt(1);
}

inline fn isAtEnd(self: *const Tokenizer) bool {
    return self.index >= self.buffer.len;
}

inline fn isNewlineStartChar(char: u8) bool {
    return switch (char) {
        '\r', '\n' => true,
        else => false,
    };
}

inline fn isIdentifierChar(char: u8) bool {
    return switch (char) {
        'a'...'z', 'A'...'Z', '0'...'9', '_' => true,
        else => false,
    };
}

inline fn isBinaryDigitChar(char: u8) bool {
    return switch (char) {
        '0'...'1' => true,
        else => false,
    };
}

inline fn isOctalDigitChar(char: u8) bool {
    return switch (char) {
        '0'...'7' => true,
        else => false,
    };
}

inline fn isDecimalDigitChar(char: u8) bool {
    return switch (char) {
        '0'...'9' => true,
        else => false,
    };
}

inline fn isDuodecimalDigitChar(char: u8) bool {
    return switch (char) {
        '0'...'9' => true,
        'a'...'b' => true,
        'A'...'B' => true,
        else => false,
    };
}

inline fn isHexadecimalDigitChar(char: u8) bool {
    return switch (char) {
        '0'...'9' => true,
        'a'...'f' => true,
        'A'...'F' => true,
        else => false,
    };
}

fn newlineToken(self: *Tokenizer) Token {
    std.debug.assert(!self.isAtEnd());
    const start = self.advanceOsNewlineGetIndex();
    return .{ .kind = .Newline, .start = start, .end = self.index };
}

fn whitespaceToken(self: *Tokenizer) Token {
    std.debug.assert(!self.isAtEnd());
    const start = self.advanceGetIndex();
    return .{ .kind = .Whitespace, .start = start, .end = self.index };
}

fn charToken(self: *Tokenizer) Token {
    std.debug.assert(!self.isAtEnd());
    const kind = Token.getCorrespondingKind(self.peek());
    const start = self.advanceGetIndex();
    return .{ .kind = kind, .start = start, .end = self.index };
}

fn charEqualsToken(self: *Tokenizer) Token {
    std.debug.assert(!self.isAtEnd());
    const char = self.peek();
    const start = self.advanceGetIndex();
    if (self.peek() == '=') {
        self.advance();
        return .{ .kind = Token.getCorrespondingKindEquals(char), .start = start, .end = self.index };
    }
    return .{ .kind = Token.getCorrespondingKind(char), .start = start, .end = self.index };
}

fn slashToken(self: *Tokenizer) Token {
    std.debug.assert(!self.isAtEnd());
    switch (self.peekNext()) {
        '/' => {
            const start = self.advanceGetIndex();
            const kind: Token.Kind = switch (self.peekNext()) {
                '!' => .TopLevelDocComment,
                '/' => .DocComment,
                else => .Comment,
            };
            while (!self.isAtEnd() and !isNewlineStartChar(self.peek())) {
                self.advance();
            }
            return .{ .kind = kind, .start = start, .end = self.index };
        },
        '=' => {
            return self.charEqualsToken();
        },
        else => {
            return .{ .kind = .Slash, .start = self.advanceGetIndex(), .end = self.index };
        },
    }
}

fn underscoreToken(self: *Tokenizer) Token {
    std.debug.assert(!self.isAtEnd());
    if (!isIdentifierChar(self.peekNext())) {
        const start = self.advanceGetIndex();
        return .{ .kind = .Underscore, .start = start, .end = self.index };
    }
    return self.identifierToken();
}

fn identifierToken(self: *Tokenizer) Token {
    std.debug.assert(!self.isAtEnd());
    const start = self.index;
    while (isIdentifierChar(self.peek())) {
        self.advance();
    }
    const word = self.buffer[start..self.index];
    const kind = Token.keywords.get(word) orelse Token.primitive_values.get(word) orelse .Identifier;
    return .{ .kind = kind, .start = start, .end = self.index };
}

// TODO: modularize more, add hex floating
// What i want to have                 | implemented
// binary, binary float                | yes, no
// octal                               | yes
// decimal                             | yes
// duodecimal                          | yes
// hexadecimal, hexadecimal float      | yes, no
// integer decimal, integer            | yes, yes
// float decimal, float                | yes, yes
// ijk                                 | yes
fn numberLiteralToken(self: *Tokenizer) Token {
    std.debug.assert(!self.isAtEnd());
    if (self.peek() == '0') {
        // TODO: support ijk
        switch (self.peekNext()) {
            // TODO: support float
            'b', 'B' => return self.consumeNumber(isBinaryDigitChar),
            'o', 'O' => return self.consumeNumber(isOctalDigitChar),
            'd', 'D' => return self.consumeNumber(isDecimalDigitChar),
            'z', 'Z' => return self.consumeNumber(isDuodecimalDigitChar),
            // TODO: support float
            'x', 'X' => return self.consumeNumber(isHexadecimalDigitChar),
            else => {},
        }
    }

    var kind: Token.Kind = .IntegerLiteral;
    const start = self.index;
    self.advanceDigits(isDecimalDigitChar);
    kind = self.checkAndAdvanceFloatingSuffix() orelse kind;
    kind = self.checkAndAdvanceExponentSuffix() orelse kind;
    kind = self.checkAndAdvanceComplexOrQuaternion() orelse kind;

    return .{ .kind = kind, .start = start, .end = self.index };
}

fn consumeNumber(self: *Tokenizer, comptime isDigit: fn (u8) callconv(.@"inline") bool) Token {
    const start = self.index;
    self.advance();
    // if (isDigit(self.peekNext()) or self.peekNext() == '_') {
    if (isDigit(self.peekNext())) {
        self.advance();
        self.advanceDigits(isDigit);
    }
    return .{ .kind = .IntegerLiteral, .start = start, .end = self.index };
}

fn checkAndAdvanceFloatingSuffix(self: *Tokenizer) ?Token.Kind {
    // TODO: and (isdecdifitchar or == '_') ?
    if (self.peek() == '.' and isDecimalDigitChar(self.peekNext())) {
        self.advance(); // consume '.'
        self.advanceDigits(isDecimalDigitChar);
        return .FloatLiteral;
    }
    return null;
}

fn checkAndAdvanceExponentSuffix(self: *Tokenizer) ?Token.Kind {
    if (self.peek() == 'e' or self.peek() == 'E') {
        const exp_start = self.index;
        self.advance();

        // TODO: support +
        const has_minus = self.peek() == '-';
        if (has_minus) self.advance();

        if (isDecimalDigitChar(self.peek())) {
            self.advanceDigits(isDecimalDigitChar);
            if (has_minus) return .FloatLiteral;
        } else {
            self.index = exp_start;
        }
    }
    return null;
}

fn checkAndAdvanceComplexOrQuaternion(self: *Tokenizer) ?Token.Kind {
    switch (self.peek()) {
        'i' => {
            self.advance();
            return .ComplexLiteral;
        },
        'j', 'k' => {
            self.advance();
            return .QuaternionLiteral;
        },
        else => return null,
    }
}

fn invalidByte(self: *Tokenizer) Token {
    std.debug.assert(!self.isAtEnd());
    const start = self.advanceGetIndex();
    return .{ .kind = .InvalidByte, .start = start, .end = self.index };
}

test "Empty File" {
    try testTokenize("", &.{});
}

test "Null Byte" {
    try testTokenize("\x00", &.{.InvalidByte});
    try testTokenize("\x00 ", &.{.InvalidByte});
    try testTokenize("\x00\n", &.{.InvalidByte});
    try testTokenize("\x00 \n", &.{.InvalidByte});
    try testTokenize("\x00 asdasd", &.{ .InvalidByte, .Identifier });
}

test "Comments" {
    const infos: []const struct { []const u8, Token.Kind } = &.{
        .{ "", .Comment },
        .{ "/", .DocComment },
        .{ "!", .TopLevelDocComment },
    };
    inline for (infos) |info| {
        const char = info[0];
        const kind = info[1];
        try testTokenize("//" ++ char, &.{kind});
        try testTokenize("//" ++ char ++ " /", &.{kind});
        try testTokenize("//" ++ char ++ " " ++ char, &.{kind});
        try testTokenize("//" ++ char ++ " /" ++ char, &.{kind});
        try testTokenize("//" ++ char ++ " //" ++ char, &.{kind});
        try testTokenize("//" ++ char ++ char, &.{kind});
        try testTokenize("//" ++ char ++ " 113 * 445", &.{kind});
        try testTokenize("//" ++ char ++ " comment", &.{kind});
        try testTokenize("//" ++ char ++ "\x00", &.{kind});
        try testTokenize("//" ++ char ++ " \x00\n", &.{kind});
        try testTokenize("//" ++ char ++ "\x12\xa0", &.{kind});
        try testTokenize("//" ++ char ++ "\x22\x92\x1b\xfa", &.{kind});
        try testTokenize("//" ++ char ++ " comment\n endofcommment", &.{ info[1], .Identifier });
    }
}

test "Keywords" {
    for (Token.keywords.keys(), Token.keywords.values()) |key, value| {
        try testTokenize(key, &.{value});
    }

    try testTokenize("pub const var", &.{ .Pub, .Const, .Var });
    try testTokenize("  fn       pub    and ", &.{ .Fn, .Pub, .And });
    try testTokenize("\nor\n\nfn\nreturn\n", &.{ .Or, .Fn, .Return });
}

test "Operators" {
    const operators: []const u8 = &.{ ':', '=', '+', '-', '*', '/', '%', '!', '&', '|', '^', '>', '<' };
    inline for (operators) |operator| {
        try testTokenize(&.{operator}, &.{Token.getCorrespondingKind(operator)});
        try testTokenize(&.{ operator, '=' }, &.{Token.getCorrespondingKindEquals(operator)});
    }
}

test "Symbols" {
    const operators: []const u8 = &.{ '(', ')', '{', '}', ',', '.', ';', '@', '_' };
    inline for (operators) |operator| {
        try testTokenize(&.{operator}, &.{Token.getCorrespondingKind(operator)});
    }
}

test "Bool Literal" {
    try testTokenize("true", &.{.BoolLiteral});
    try testTokenize("false", &.{.BoolLiteral});
}

test "Integer literals" {
    const infos: []const struct { []const u8, []const u8 } = &.{
        .{ "0b", "01" },
        .{ "0o", "01234567" },
        .{ "0d", "0123456789" },
        .{ "", "0123456789" },
        .{ "0z", "0123456789AB" },
        .{ "0x", "0123456789ABCDEF" },
    };
    inline for (infos) |info| {
        inline for (comptime casePermutations(info[0])) |prefix| {
            inline for (comptime casePermutations(info[1])) |digits| {
                //
                inline for (digits) |digit| {
                    errdefer std.debug.print("ERROR: number: {s}{c}\n", .{ prefix, digit });
                    try testTokenize(prefix ++ .{digit}, &.{.IntegerLiteral});
                }
                //
            }
        }
    }
}

// TODO: check ai, optimize and use bitmask only for isaplha and not all
fn casePermutations(comptime str: []const u8) []const []const u8 {
    comptime {
        @setEvalBranchQuota(8_773);

        var letters: usize = 0;
        for (str) |c| {
            if (std.ascii.isAlphabetic(c)) letters += 1;
        }

        var out: [1 << letters][]const u8 = undefined;
        for (0..out.len) |mask| {
            var buf = str[0..str.len].*;
            var bit: usize = 0;
            for (&buf) |*c| {
                if (std.ascii.isAlphabetic(c.*)) {
                    c.* = if ((mask >> @intCast(bit)) & 1 == 1)
                        std.ascii.toUpper(c.*)
                    else
                        std.ascii.toLower(c.*);
                    bit += 1;
                }
            }
            const copy = buf;
            out[mask] = &copy;
        }

        const res = out;
        return &res;
    }
}

// TODO: move all the normal base litrals into a simple for loop for repeted test cases
// and for more a fuzzing solution
//
test "Integer Base 10 Literal" {
    // 0+...+X
    try testTokenize("1234567890", &.{.IntegerLiteral});
    try testTokenize("0123456789", &.{.IntegerLiteral});

    // leading zeros
    try testTokenize("0001", &.{.IntegerLiteral});
    // leading zeros and _
    try testTokenize("000_1", &.{.IntegerLiteral});
    // separated by _ every 3
    try testTokenize("123_456_789_0", &.{.IntegerLiteral});
    try testTokenize("0_123_456_789", &.{.IntegerLiteral});

    // first 2nd digits
    try testTokenize("0_1", &.{.IntegerLiteral});
    // 0+_+...+_+X
    try testTokenize("1_2_3_4_5_6_7_8_9_0", &.{.IntegerLiteral});
    try testTokenize("0_1_2_3_4_5_6_7_8_9", &.{.IntegerLiteral});

    // suffixes
    try testTokenize("0a", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("9z", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("1u", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("2U", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("3l", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("4L", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("5ul", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("6lu", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("7UL", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("8LU", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("9ull", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("10llu", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("11ULL", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("12LLU", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("13z", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("14Z", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("15uz", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("16zu", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("17UZ", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("18ZU", &.{ .IntegerLiteral, .Identifier });

    // wierd underscore
    try testTokenize("0_", &.{.IntegerLiteral});
    try testTokenize("1_", &.{.IntegerLiteral});
    try testTokenize("0_0_", &.{.IntegerLiteral});
    try testTokenize("0__0", &.{.IntegerLiteral});
    try testTokenize("0_0a", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0_0_l", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0_0_z_00", &.{ .IntegerLiteral, .Identifier });

    // big nums
    try testTokenize("11231232941232456190123023487", &.{.IntegerLiteral});
    try testTokenize("1212331284376", &.{.IntegerLiteral});

    try testTokenize("0d0", &.{.IntegerLiteral});
    try testTokenize("0d1", &.{.IntegerLiteral});
    try testTokenize("0d2", &.{.IntegerLiteral});
    try testTokenize("0d3", &.{.IntegerLiteral});
    try testTokenize("0d4", &.{.IntegerLiteral});
    try testTokenize("0d5", &.{.IntegerLiteral});
    try testTokenize("0d6", &.{.IntegerLiteral});
    try testTokenize("0d7", &.{.IntegerLiteral});
    try testTokenize("0d8", &.{.IntegerLiteral});
    try testTokenize("0d9", &.{.IntegerLiteral});
    try testTokenize("0d1234567890", &.{.IntegerLiteral});
    try testTokenize("0d0123456789", &.{.IntegerLiteral});
    try testTokenize("0D0", &.{.IntegerLiteral});
    try testTokenize("0D1", &.{.IntegerLiteral});
    try testTokenize("0D2", &.{.IntegerLiteral});
    try testTokenize("0D3", &.{.IntegerLiteral});
    try testTokenize("0D4", &.{.IntegerLiteral});
    try testTokenize("0D5", &.{.IntegerLiteral});
    try testTokenize("0D6", &.{.IntegerLiteral});
    try testTokenize("0D7", &.{.IntegerLiteral});
    try testTokenize("0D8", &.{.IntegerLiteral});
    try testTokenize("0D9", &.{.IntegerLiteral});
    try testTokenize("0D1234567890", &.{.IntegerLiteral});
    try testTokenize("0D0123456789", &.{.IntegerLiteral});

    try testTokenize("0d0001", &.{.IntegerLiteral});
    try testTokenize("0d000_1", &.{.IntegerLiteral});
    try testTokenize("0d123_456_789_0", &.{.IntegerLiteral});
    try testTokenize("0d0_123_456_789", &.{.IntegerLiteral});
    try testTokenize("0d0_1", &.{.IntegerLiteral});
    try testTokenize("0d1_2_3_4_5_6_7_8_9_0", &.{.IntegerLiteral});
    try testTokenize("0d0_1_2_3_4_5_6_7_8_9", &.{.IntegerLiteral});
    try testTokenize("0D0001", &.{.IntegerLiteral});
    try testTokenize("0D000_1", &.{.IntegerLiteral});
    try testTokenize("0D123_456_789_0", &.{.IntegerLiteral});
    try testTokenize("0D0_123_456_789", &.{.IntegerLiteral});
    try testTokenize("0D0_1", &.{.IntegerLiteral});
    try testTokenize("0D1_2_3_4_5_6_7_8_9_0", &.{.IntegerLiteral});
    try testTokenize("0D0_1_2_3_4_5_6_7_8_9", &.{.IntegerLiteral});

    try testTokenize("0D0a", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0D9z", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0D1u", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0D2U", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0D3l", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0D4L", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0D5ul", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0D6lu", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0D7UL", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0D8LU", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0D9ull", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0D10llu", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0D11ULL", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0D12LLU", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0D13z", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0D14Z", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0D15uz", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0D16zu", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0D17UZ", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0D18ZU", &.{ .IntegerLiteral, .Identifier });

    try testTokenize("0D0_", &.{.IntegerLiteral});
    try testTokenize("0D1_", &.{.IntegerLiteral});
    try testTokenize("0D0_0_", &.{.IntegerLiteral});
    try testTokenize("0D0__0", &.{.IntegerLiteral});
    try testTokenize("0D0_0a", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0D0_0_l", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0D0_0_z_00", &.{ .IntegerLiteral, .Identifier });

    try testTokenize("0D11231232941232456190123023487", &.{.IntegerLiteral});
    try testTokenize("0D1212331284376", &.{.IntegerLiteral});
}

test "Integer Base 2 Literal" {
    try testTokenize("0b01", &.{.IntegerLiteral});
    try testTokenize("0b10", &.{.IntegerLiteral});

    try testTokenize("0b2", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0b02", &.{ .IntegerLiteral, .IntegerLiteral });
    try testTokenize("0b12", &.{ .IntegerLiteral, .IntegerLiteral });
    try testTokenize("0b3", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0b4", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0b5", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0b6", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0b7", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0b8", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0b9", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0B2", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0B02", &.{ .IntegerLiteral, .IntegerLiteral });
    try testTokenize("0B12", &.{ .IntegerLiteral, .IntegerLiteral });
    try testTokenize("0B3", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0B4", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0B5", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0B6", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0B7", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0B8", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0B9", &.{ .IntegerLiteral, .Identifier });

    try testTokenize("0101001010100", &.{.IntegerLiteral});
    try testTokenize("0101001010100_100101", &.{.IntegerLiteral});
    try testTokenize("0101001010100_100101_101010", &.{.IntegerLiteral});
    try testTokenize("0101001010100_100101_101010_10100", &.{.IntegerLiteral});
    try testTokenize("0101001010100_100101_101010_10100_01010100101010", &.{.IntegerLiteral});

    try testTokenize("0b0_0", &.{.IntegerLiteral});
    try testTokenize("0b0000_0000", &.{.IntegerLiteral});
    try testTokenize("0b1111_1111", &.{.IntegerLiteral});
    try testTokenize("0b10_10_10_10", &.{.IntegerLiteral});
    try testTokenize("0b0_1_0_1_0_1_0_1", &.{.IntegerLiteral});

    try testTokenize("0b_", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0b_1", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0b1_", &.{.IntegerLiteral});
    try testTokenize("0b1__0", &.{.IntegerLiteral});
    try testTokenize("0b1_0_", &.{.IntegerLiteral});
    try testTokenize("0b1e", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0b1p", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0b1e0", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0b1p0", &.{ .IntegerLiteral, .Identifier });
}

test "Integer Base 8 Literal" {
    try testTokenize("0o0", &.{.IntegerLiteral});
    try testTokenize("0o1", &.{.IntegerLiteral});
    try testTokenize("0o2", &.{.IntegerLiteral});
    try testTokenize("0o3", &.{.IntegerLiteral});
    try testTokenize("0o4", &.{.IntegerLiteral});
    try testTokenize("0o5", &.{.IntegerLiteral});
    try testTokenize("0o6", &.{.IntegerLiteral});
    try testTokenize("0o7", &.{.IntegerLiteral});
    try testTokenize("0o01234567", &.{.IntegerLiteral});
    try testTokenize("0o76543210", &.{.IntegerLiteral});
    try testTokenize("0O0", &.{.IntegerLiteral});
    try testTokenize("0O1", &.{.IntegerLiteral});
    try testTokenize("0O2", &.{.IntegerLiteral});
    try testTokenize("0O3", &.{.IntegerLiteral});
    try testTokenize("0O4", &.{.IntegerLiteral});
    try testTokenize("0O5", &.{.IntegerLiteral});
    try testTokenize("0O6", &.{.IntegerLiteral});
    try testTokenize("0O7", &.{.IntegerLiteral});
    try testTokenize("0O01234567", &.{.IntegerLiteral});
    try testTokenize("0O76543210", &.{.IntegerLiteral});

    try testTokenize("0o8", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0o08", &.{ .IntegerLiteral, .IntegerLiteral });
    try testTokenize("0o18", &.{ .IntegerLiteral, .IntegerLiteral });
    try testTokenize("0o9", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0oa", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0ob", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0oc", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0od", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0oe", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0of", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0oA", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0oB", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0oC", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0oD", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0oE", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0oF", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0O8", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0O08", &.{ .IntegerLiteral, .IntegerLiteral });
    try testTokenize("0O18", &.{ .IntegerLiteral, .IntegerLiteral });
    try testTokenize("0O9", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0Oa", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0Ob", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0Oc", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0Od", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0Oe", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0Of", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0OA", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0OB", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0OC", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0OD", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0OE", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0OF", &.{ .IntegerLiteral, .Identifier });

    try testTokenize("0o6712306703127", &.{.IntegerLiteral});
    try testTokenize("0o6712306703127_524365", &.{.IntegerLiteral});
    try testTokenize("0o6712306703127_524365_341275", &.{.IntegerLiteral});
    try testTokenize("0o6712306703127_524365_341275_63125", &.{.IntegerLiteral});
    try testTokenize("0o6712306703127_524365_341275_63125_61273670234763", &.{.IntegerLiteral});
    try testTokenize("0o6712306703127_524365_341275_63125_61273670234763_4526743523612574", &.{.IntegerLiteral});
    try testTokenize("0o6712306703127_524365_341275_63125_61273670234763_4526743523612574_6", &.{.IntegerLiteral});
    try testTokenize("0o6712306703127_524365_341275_63125_61273670234763_4526743523612574_6_2", &.{.IntegerLiteral});

    try testTokenize("0o0_0", &.{.IntegerLiteral});
    try testTokenize("0o0123_4567", &.{.IntegerLiteral});
    try testTokenize("0o01_23_45_67", &.{.IntegerLiteral});
    try testTokenize("0o0_1_2_3_4_5_6_7", &.{.IntegerLiteral});

    try testTokenize("0o_", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0o_7", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0o7_", &.{.IntegerLiteral});
    try testTokenize("0o7__0", &.{.IntegerLiteral});
    try testTokenize("0o7_0_", &.{.IntegerLiteral});
    try testTokenize("0o7e", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0o7p", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0o7e0", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0o7p0", &.{ .IntegerLiteral, .Identifier });
}

test "Integer Base 12 Literal" {}

test "Integer Base 16 Literal" {
    try testTokenize("0x0", &.{.IntegerLiteral});
    try testTokenize("0x1", &.{.IntegerLiteral});
    try testTokenize("0x2", &.{.IntegerLiteral});
    try testTokenize("0x3", &.{.IntegerLiteral});
    try testTokenize("0x4", &.{.IntegerLiteral});
    try testTokenize("0x5", &.{.IntegerLiteral});
    try testTokenize("0x6", &.{.IntegerLiteral});
    try testTokenize("0x7", &.{.IntegerLiteral});
    try testTokenize("0x8", &.{.IntegerLiteral});
    try testTokenize("0x9", &.{.IntegerLiteral});
    try testTokenize("0xa", &.{.IntegerLiteral});
    try testTokenize("0xb", &.{.IntegerLiteral});
    try testTokenize("0xc", &.{.IntegerLiteral});
    try testTokenize("0xd", &.{.IntegerLiteral});
    try testTokenize("0xe", &.{.IntegerLiteral});
    try testTokenize("0xf", &.{.IntegerLiteral});
    try testTokenize("0xA", &.{.IntegerLiteral});
    try testTokenize("0xB", &.{.IntegerLiteral});
    try testTokenize("0xC", &.{.IntegerLiteral});
    try testTokenize("0xD", &.{.IntegerLiteral});
    try testTokenize("0xE", &.{.IntegerLiteral});
    try testTokenize("0xF", &.{.IntegerLiteral});
    try testTokenize("0x0123456789ABCDEF", &.{.IntegerLiteral});
    try testTokenize("0xFEDCAB8976543210", &.{.IntegerLiteral});
    try testTokenize("0X0", &.{.IntegerLiteral});
    try testTokenize("0X1", &.{.IntegerLiteral});
    try testTokenize("0X2", &.{.IntegerLiteral});
    try testTokenize("0X3", &.{.IntegerLiteral});
    try testTokenize("0X4", &.{.IntegerLiteral});
    try testTokenize("0X5", &.{.IntegerLiteral});
    try testTokenize("0X6", &.{.IntegerLiteral});
    try testTokenize("0X7", &.{.IntegerLiteral});
    try testTokenize("0X8", &.{.IntegerLiteral});
    try testTokenize("0X9", &.{.IntegerLiteral});
    try testTokenize("0Xa", &.{.IntegerLiteral});
    try testTokenize("0Xb", &.{.IntegerLiteral});
    try testTokenize("0Xc", &.{.IntegerLiteral});
    try testTokenize("0Xd", &.{.IntegerLiteral});
    try testTokenize("0Xe", &.{.IntegerLiteral});
    try testTokenize("0Xf", &.{.IntegerLiteral});
    try testTokenize("0XA", &.{.IntegerLiteral});
    try testTokenize("0XB", &.{.IntegerLiteral});
    try testTokenize("0XC", &.{.IntegerLiteral});
    try testTokenize("0XD", &.{.IntegerLiteral});
    try testTokenize("0XE", &.{.IntegerLiteral});
    try testTokenize("0XF", &.{.IntegerLiteral});
    try testTokenize("0X0123456789ABCDEF", &.{.IntegerLiteral});
    try testTokenize("0XFEDCAB8976543210", &.{.IntegerLiteral});

    try testTokenize("0xg", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0x0g", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0x1g", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0xh", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0xi", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0xj", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0xk", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0xl", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0xm", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0xn", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0xG", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0xI", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0xJ", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0xK", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0xL", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0xM", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0xN", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0Xg", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0X0g", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0X1g", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0Xh", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0Xi", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0Xj", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0Xk", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0Xl", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0Xm", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0Xn", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0XG", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0XI", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0XJ", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0XK", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0XL", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0XM", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0XN", &.{ .IntegerLiteral, .Identifier });

    try testTokenize("0x1280945384359", &.{.IntegerLiteral});
    try testTokenize("0x1280945384359_0430Aa", &.{.IntegerLiteral});
    try testTokenize("0x1280945384359_0430Aa_DABCde", &.{.IntegerLiteral});
    try testTokenize("0x1280945384359_0430Aa_DABCde_faBd", &.{.IntegerLiteral});
    try testTokenize("0x1280945384359_0430Aa_DABCde_faBd_CefBACDee123", &.{.IntegerLiteral});
    try testTokenize("0x1280945384359_0430Aa_DABCde_faBd_CefBACDee123_2abcfe90148A0a9", &.{.IntegerLiteral});
    try testTokenize("0x1280945384359_0430Aa_DABCde_faBd_CefBACDee123_2abcfe90148A0a9_7", &.{.IntegerLiteral});
    try testTokenize("0x1280945384359_0430Aa_DABCde_faBd_CefBACDee123_2abcfe90148A0a9_7_8", &.{.IntegerLiteral});

    try testTokenize("0x0_0", &.{.IntegerLiteral});
    try testTokenize("0x0123_4567_89AB_CDFE", &.{.IntegerLiteral});
    try testTokenize("0x01_23_45_67_89_AB_CD_FE", &.{.IntegerLiteral});
    try testTokenize("0x0_1_2_3_4_5_6_7_8_9_A_B_C_D_F_E", &.{.IntegerLiteral});

    try testTokenize("0x_", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0x_f", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0xf_", &.{.IntegerLiteral});
    try testTokenize("0xf__0", &.{.IntegerLiteral});
    try testTokenize("0xf_0_", &.{.IntegerLiteral});
    try testTokenize("0xfg", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0xfp", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0xfg0", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0xfp0", &.{ .IntegerLiteral, .Identifier });
}

test "Float Base 10 Literal" {
    try testTokenize("0.9", &.{.FloatLiteral});
    try testTokenize("1.8", &.{.FloatLiteral});
    try testTokenize("2.7", &.{.FloatLiteral});
    try testTokenize("3.6", &.{.FloatLiteral});
    try testTokenize("4.5", &.{.FloatLiteral});
    try testTokenize("5.4", &.{.FloatLiteral});
    try testTokenize("6.3", &.{.FloatLiteral});
    try testTokenize("7.2", &.{.FloatLiteral});
    try testTokenize("8.1", &.{.FloatLiteral});
    try testTokenize("9.0", &.{.FloatLiteral});
    try testTokenize("1234567890.0", &.{.FloatLiteral});
    try testTokenize("0123456789.0", &.{.FloatLiteral});
    try testTokenize("12345.67890", &.{.FloatLiteral});
    try testTokenize("0123.456789", &.{.FloatLiteral});

    try testTokenize("00.00", &.{.FloatLiteral});
    try testTokenize("00.01", &.{.FloatLiteral});
    try testTokenize("00.0_1", &.{.FloatLiteral});
    try testTokenize("123_45.6_789_0", &.{.FloatLiteral});
    try testTokenize("0_123_4.56_789", &.{.FloatLiteral});
    try testTokenize("0_1.1_0", &.{.FloatLiteral});
    try testTokenize("1_2_3_4_0.5_6_7_8_9_0", &.{.FloatLiteral});
    try testTokenize("0_1_2_3_4_5.0_6_7_8_9", &.{.FloatLiteral});

    try testTokenize("0.0f", &.{ .FloatLiteral, .Identifier });
    try testTokenize("9.0F", &.{ .FloatLiteral, .Identifier });
    try testTokenize("1.0l", &.{ .FloatLiteral, .Identifier });
    try testTokenize("2.0L", &.{ .FloatLiteral, .Identifier });

    try testTokenize("1123.1232941232456190123023487", &.{.FloatLiteral});
    try testTokenize("1212331.284376", &.{.FloatLiteral});
}

// TODO: move scienitic literal testing into one for loop, at least floast and int
test "Integer Base 10 Scientific Literal" {
    try testTokenize("0e0", &.{.IntegerLiteral});
    try testTokenize("1e0", &.{.IntegerLiteral});
    try testTokenize("0e1", &.{.IntegerLiteral});
    try testTokenize("1e100", &.{.IntegerLiteral});
    try testTokenize("100e1", &.{.IntegerLiteral});

    try testTokenize("0e0", &.{.IntegerLiteral});
    try testTokenize("1e1", &.{.IntegerLiteral});
    try testTokenize("2e2", &.{.IntegerLiteral});
    try testTokenize("3e3", &.{.IntegerLiteral});
    try testTokenize("4e4", &.{.IntegerLiteral});
    try testTokenize("5e5", &.{.IntegerLiteral});
    try testTokenize("6e6", &.{.IntegerLiteral});
    try testTokenize("7e7", &.{.IntegerLiteral});
    try testTokenize("8e8", &.{.IntegerLiteral});
    try testTokenize("9e9", &.{.IntegerLiteral});

    try testTokenize("1e2", &.{.IntegerLiteral});
    try testTokenize("1e10", &.{.IntegerLiteral});
    try testTokenize("3e10", &.{.IntegerLiteral});

    try testTokenize("12345e67890", &.{.IntegerLiteral});
    try testTokenize("01234e56789", &.{.IntegerLiteral});

    try testTokenize("1e", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("2e", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("3e", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("4e", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("5e", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("6e", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("7e", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("8e", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("9e", &.{ .IntegerLiteral, .Identifier });

    try testTokenize("00e01", &.{.IntegerLiteral});
    try testTokenize("00e0_1", &.{.IntegerLiteral});
    try testTokenize("123_4e56_789_0", &.{.IntegerLiteral});
    try testTokenize("0_123_45e6_789", &.{.IntegerLiteral});
    try testTokenize("0_1e0_1", &.{.IntegerLiteral});
    try testTokenize("1_2_3_4_4e5_6_7_8_9_0", &.{.IntegerLiteral});
    try testTokenize("0_1_2_3_4_5e5_6_7_8_9", &.{.IntegerLiteral});

    try testTokenize("1123e1232941232456190123023487", &.{.IntegerLiteral});
    try testTokenize("1212331e284376", &.{.IntegerLiteral});

    try testTokenize("1e--2", &.{ .IntegerLiteral, .Identifier, .Minus, .Minus, .IntegerLiteral });
}

test "Float Base 10 Scientific Literal" {
    try testTokenize("0e-0", &.{.FloatLiteral});
    try testTokenize("1e-0", &.{.FloatLiteral});
    try testTokenize("0e-1", &.{.FloatLiteral});
    try testTokenize("1.0e100", &.{.FloatLiteral});
    try testTokenize("10.0e1", &.{.FloatLiteral});

    try testTokenize("0.9e0", &.{.FloatLiteral});
    try testTokenize("1.8e1", &.{.FloatLiteral});
    try testTokenize("2.7e2", &.{.FloatLiteral});
    try testTokenize("3.6e3", &.{.FloatLiteral});
    try testTokenize("4.5e4", &.{.FloatLiteral});
    try testTokenize("5.4e5", &.{.FloatLiteral});
    try testTokenize("6.3e6", &.{.FloatLiteral});
    try testTokenize("7.2e7", &.{.FloatLiteral});
    try testTokenize("8.1e8", &.{.FloatLiteral});
    try testTokenize("9.0e9", &.{.FloatLiteral});

    try testTokenize("1.0e-2", &.{.FloatLiteral});
    try testTokenize("1e-10", &.{.FloatLiteral});
    try testTokenize("3.13e10", &.{.FloatLiteral});

    try testTokenize("12345e-67890", &.{.FloatLiteral});
    try testTokenize("012.34e56789", &.{.FloatLiteral});

    try testTokenize("0.9e", &.{ .FloatLiteral, .Identifier });
    try testTokenize("1.8e", &.{ .FloatLiteral, .Identifier });
    try testTokenize("2.7e", &.{ .FloatLiteral, .Identifier });
    try testTokenize("3.6e", &.{ .FloatLiteral, .Identifier });
    try testTokenize("4.5e", &.{ .FloatLiteral, .Identifier });
    try testTokenize("5.4e", &.{ .FloatLiteral, .Identifier });
    try testTokenize("6.3e", &.{ .FloatLiteral, .Identifier });
    try testTokenize("7.2e", &.{ .FloatLiteral, .Identifier });
    try testTokenize("8.1e", &.{ .FloatLiteral, .Identifier });
    try testTokenize("9.0e", &.{ .FloatLiteral, .Identifier });

    try testTokenize("00.00e01", &.{.FloatLiteral});
    try testTokenize("000.0e0_1", &.{.FloatLiteral});
    try testTokenize("123_4e-56_789_0", &.{.FloatLiteral});
    try testTokenize("0_12.3_45e6_789", &.{.FloatLiteral});
    try testTokenize("0_1e-0_1", &.{.FloatLiteral});
    try testTokenize("1_2_3_4_4e-5_6_7_8_9_0", &.{.FloatLiteral});
    try testTokenize("0_1_2_3_4_5e-5_6_7_8_9", &.{.FloatLiteral});

    try testTokenize("1123.1232941232456190123023487e1324", &.{.FloatLiteral});
    try testTokenize("1212331.284376e1920", &.{.FloatLiteral});
    try testTokenize("1123e-1232941232456190123023487", &.{.FloatLiteral});
    try testTokenize("1212331e-284376", &.{.FloatLiteral});
}

// TODO: do test in a for loop for all at onece
test "Float Base2 Literal" {}
test "Float Base16 Literal" {}

// TODO: do tests by adding ijk to all the test for current numbers and they need to change to to complex and quaterion types
test "Complex Literal" {}
test "Quaternion Literal" {}

// TODO: add more invariants to check if possible
fn testTokenize(buffer: []const u8, expected_kinds: []const Token.Kind) !void {
    const allocator = std.testing.allocator;

    var tokenizer = Tokenizer.init(allocator, buffer);
    defer tokenizer.deinit();
    tokenizer.tokenize() catch unreachable;
    const tokens = tokenizer.tokens.items[0 .. tokenizer.tokens.items.len - 1];

    const eof_token = tokenizer.tokens.items[tokenizer.tokens.items.len - 1];
    try std.testing.expect(eof_token.kind == .Eof);
    try std.testing.expect(eof_token.start == buffer.len);
    try std.testing.expect(eof_token.end == buffer.len);

    if (expected_kinds.len != tokens.len) {
        std.debug.print("\nExpected kinds({}): \n", .{expected_kinds.len});
        for (expected_kinds) |expected_kind| {
            std.debug.print("    {any}\n", .{expected_kind});
        }
        std.debug.print("\nTokenized kinds({}): \n", .{tokens.len});
        for (tokens) |token| {
            std.debug.print("    {any}\n", .{token.kind});
        }
        std.debug.print("\n", .{});
    }
    try std.testing.expectEqual(expected_kinds.len, tokens.len);

    for (0.., expected_kinds, tokens) |i, expected_kind, token| {
        std.testing.expectEqual(expected_kind, token.kind) catch |err| {
            std.debug.print("for kind index {}\n", .{i});
            return err;
        };
    }

    var previous_token = tokenizer.tokens.items[0];
    for (tokenizer.tokens.items[1..]) |token| {
        std.testing.expect(previous_token.end <= token.start) catch |err| {
            std.debug.print("previous_token.end = {} !<= token.start = {}\n", .{ previous_token.end, token.start });
            return err;
        };
        previous_token = token;
    }

    for (tokens) |token| {
        std.testing.expect(token.start < token.end) catch |err| {
            std.debug.print("token.start = {} < token.end = {}\n", .{ token.start, token.end });
            return err;
        };
    }

    if (expected_kinds.len == 1) {
        switch (expected_kinds[0]) {
            .Comment, .DocComment, .TopLevelDocComment => {},
            else => {
                const trimmed = std.mem.trim(u8, buffer, " \t\r\n");
                try std.testing.expectEqualStrings(trimmed, tokens[0].string(buffer));
            },
        }
    }
}

// TODO: check fuzz tests
test "fuzz valid integer literals" {
    try std.testing.fuzz({}, fuzzValidIntegerLiterals, .{});
}

test "fuzz entire tokenizer" {
    try std.testing.fuzz({}, fuzzEntireTokenizer, .{
        .corpus = &.{
            "0b1010 0xFF 0z1A 0o77 0d99 12345",
            "fn main() { return 0x0; }",
            "\"unterminated string",
            "// comment at eof",
            "0x 0b2 0zG \x00 \xff",
        },
    });
}

fn fuzzValidIntegerLiterals(_: void, smith: *std.testing.Smith) !void {
    const bases = [_]struct { prefix: []const u8, digits: []const u8 }{
        .{ .prefix = "0b", .digits = "01" },
        .{ .prefix = "0o", .digits = "01234567" },
        .{ .prefix = "0d", .digits = "0123456789" },
        .{ .prefix = "", .digits = "0123456789" },
        .{ .prefix = "0z", .digits = "0123456789ab" },
        .{ .prefix = "0x", .digits = "0123456789abcdef" },
    };

    const base_idx = smith.valueRangeAtMost(u8, 0, bases.len - 1);
    const base = bases[base_idx];

    var buf: [64]u8 = undefined;
    var len: u8 = 0;

    // 1. Write prefix with fuzzer-chosen case (e.g., "0x" or "0X")
    for (base.prefix) |ch| {
        buf[len] = if (smith.value(bool)) std.ascii.toUpper(ch) else std.ascii.toLower(ch);
        len += 1;
    }

    // 2. Write 1..(buf.len - len) valid digits with fuzzer-chosen case
    const digit_count = smith.valueRangeAtMost(u8, 1, @intCast(buf.len - len));
    for (0..digit_count) |_| {
        const d_idx = smith.valueRangeAtMost(u8, 0, @intCast(base.digits.len - 1));
        const d = base.digits[d_idx];
        buf[len] = if (smith.value(bool)) std.ascii.toUpper(d) else std.ascii.toLower(d);
        len += 1;
    }

    const literal = buf[0..len];
    errdefer std.debug.print("FAILED LITERAL: {s}\n", .{literal});
    try testTokenize(literal, &.{.IntegerLiteral});
}

fn fuzzEntireTokenizer(_: void, smith: *std.testing.Smith) !void {
    var buf: [256]u8 = undefined;
    const len = smith.valueRangeAtMost(u8, 0, @intCast(buf.len - 1));
    const input = buf[0..len];
    smith.bytes(input);

    var tokenizer = Tokenizer.init(std.testing.allocator, input);
    var prev_end: usize = 0;
    var token_count: usize = 0;

    try tokenizer.tokenize();
    defer tokenizer.deinit();

    for (tokenizer.tokens.items) |tok| {
        // 1. Span must always stay within input bounds
        std.debug.assert(tok.start <= tok.end);
        std.debug.assert(tok.end <= input.len);

        // 2. Tokens must move forward (no overlapping or infinite loops)
        std.debug.assert(tok.start >= prev_end);

        if (tok.kind == .Eof) break;

        // 3. Every non-EOF token (including .invalid) must consume >= 1 byte
        // (Remove this if your tokenizer stops immediately on .invalid)
        std.debug.assert(tok.end > tok.start);

        prev_end = tok.end;
        token_count += 1;
        std.debug.assert(token_count <= input.len + 1);
    }
}

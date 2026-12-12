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

test "Identifiers" {
    try testTokenize("aasdaj1", &.{.Identifier});
    try testTokenize("somethin", &.{.Identifier});
    try testTokenize("a1", &.{.Identifier});

    try testTokenize("_", &.{.Underscore});
    try testTokenize("_1", &.{.Identifier});
    try testTokenize("_a", &.{.Identifier});
    try testTokenize("__", &.{.Identifier});
}

test "Integer literals" {
    @setEvalBranchQuota(300_000);
    const infos: []const struct { []const u8, []const u8 } = &.{
        .{ "0b", "01" },
        .{ "0o", "01234567" },
        .{ "0d", "0123456789" },
        .{ "", "0123456789" },
        .{ "0z", "0123456789AB" },
        .{ "0x", "0123456789ABCDEF" },
    };
    inline for (infos) |info| {
        inline for (comptime casePermutations(info[1])) |digits| {
            inline for (comptime casePermutations(info[0])) |prefix| {
                const reverse_digits = comptime blk: {
                    @setEvalBranchQuota(15_000);
                    var rev: []const u8 = "";
                    var i = digits.len;
                    while (i > 0) : (i -= 1) {
                        rev = rev ++ .{digits[i - 1]};
                    }
                    break :blk rev;
                };
                const next_no_digit = comptime nextNoDigit(digits[digits.len - 1]).?;
                const next_no_digit_kind: Token.Kind = if (next_no_digit[0] < '9') .IntegerLiteral else .Identifier;

                // all
                try testTokenize(prefix ++ digits, &.{.IntegerLiteral});
                try testTokenize(prefix ++ reverse_digits, &.{.IntegerLiteral});

                // single digit
                inline for (digits) |digit| {
                    const number = prefix ++ .{digit};
                    errdefer std.debug.print("ERROR: number: {s}\n", .{number});
                    try testTokenize(number, &.{.IntegerLiteral});
                }

                // leading zeros
                inline for (digits) |digit| {
                    errdefer std.debug.print("ERROR: number: {s}\n", .{prefix ++ "[000|000_]" ++ .{digit}});
                    try testTokenize(prefix ++ "000" ++ .{digit}, &.{.IntegerLiteral});
                    try testTokenize(prefix ++ "000_" ++ .{digit}, &.{.IntegerLiteral});
                }

                // underscore
                inline for (.{ 1, 2, 3, 4, 5, 13 }) |group_size| {
                    errdefer std.debug.print("ERROR: digits: {s} | group_size: {}\n", .{ digits, group_size });
                    try testTokenize(prefix ++ comptime joinWithUnderscore(digits, group_size), &.{.IntegerLiteral});
                    try testTokenize(prefix ++ comptime joinWithUnderscore(reverse_digits, group_size), &.{.IntegerLiteral});
                }

                // wierd underscore
                inline for (digits) |digit| {
                    const number = prefix ++ .{digit};
                    errdefer std.debug.print("ERROR: prefix: {s} | digit: {c} | next_digit: {s}\n", .{ prefix, digit, next_no_digit });
                    if (prefix.len != 0) {
                        try testTokenize(prefix ++ "_", &.{ .IntegerLiteral, .Identifier });
                        try testTokenize(prefix ++ "_" ++ .{digit}, &.{ .IntegerLiteral, .Identifier });
                    }
                    try testTokenize(number ++ "_", &.{.IntegerLiteral});
                    try testTokenize(number ++ "__", &.{.IntegerLiteral});
                    try testTokenize(number ++ "__0", &.{.IntegerLiteral});
                    try testTokenize(number ++ "_0_", &.{.IntegerLiteral});

                    try testTokenize(number ++ next_no_digit, &.{ .IntegerLiteral, next_no_digit_kind });
                    try testTokenize(number ++ next_no_digit ++ "0", &.{ .IntegerLiteral, next_no_digit_kind });
                }

                // suffixes
                const suffixes: []const []const u8 = &.{
                    "a",   "u",   "l",
                    "z",   "ul",  "lu",
                    "ull", "llu", "uz",
                    "zu",
                };
                inline for (suffixes) |suffix| {
                    inline for (comptime casePermutations(suffix)) |suffix_permutation| {
                        inline for (digits) |digit| {
                            errdefer std.debug.print("ERROR: prefix: {s} | digit: {c} | suffix_permutation: {s}\n", .{ prefix, digit, suffix_permutation });
                            if ((suffix_permutation[0] == 'a' or suffix_permutation[0] == 'A') and prefix.len != 0) {
                                switch (prefix[1]) {
                                    'z', 'Z', 'x', 'X' => continue,
                                    else => {},
                                }
                            }
                            try testTokenize(prefix ++ .{digit} ++ suffix_permutation, &.{ .IntegerLiteral, .Identifier });
                        }
                    }
                }

                // no valid digits
                if (prefix.len != 0) {
                    comptime var prev_next_no_digit = next_no_digit;
                    inline while (comptime nextNoDigit(prev_next_no_digit[0])) |no_digit| {
                        errdefer std.debug.print("ERROR: prefix: {s} | nenondi: {s}\n", .{ prefix, no_digit });
                        const kind = comptime Token.keywords.get(.{prefix[1]} ++ no_digit) orelse .Identifier;
                        try testTokenize(prefix ++ no_digit, &.{ .IntegerLiteral, kind });
                        prev_next_no_digit = no_digit;
                    }
                }
            }
        }
    }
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

fn joinWithUnderscore(comptime str: []const u8, comptime group_size: usize) []const u8 {
    comptime {
        @setEvalBranchQuota(15_000);
        var out: []const u8 = "";
        for (str, 0..) |c, i| {
            if (i > 0 and i % group_size == 0) {
                out = out ++ "_";
            }
            out = out ++ .{c};
        }
        return out;
    }
}

fn nextNoDigit(comptime digit: u8) ?[]const u8 {
    return switch (digit) {
        '9' => "a",
        'z', 'Z' => null,
        else => &.{digit + 1},
    };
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

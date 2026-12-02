const std = @import("std");

const Token = @import("token.zig");

const Tokenizer = @This();
allocator: std.mem.Allocator,

buffer: []const u8,
tokens: Token.Tokens,
position: u32,

pub const Error = error{} || std.mem.Allocator.Error;

pub fn init(allocator: std.mem.Allocator, buffer: []const u8) Tokenizer {
    return .{
        .allocator = allocator,
        .buffer = buffer,
        .tokens = .empty,
        .position = 0,
    };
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
    return switch (self.peek()) {
        '@', '^', ';', ',', '(', ')', '{', '}' => self.charToken(),
        '+', '-', '*', '%', ':', '=', '!', '>', '<' => self.charEqualsToken(),
        ' ', '\t' => self.whitespaceToken(),
        'a'...'z', 'A'...'Z' => self.identifierToken(),
        '_' => self.underscoreToken(),
        '\r', '\n' => self.newlineToken(),
        '/' => self.slashToken(),
        '0'...'9' => self.numberLiteralToken(),
        else => self.invalidByte(),
    };
}

inline fn ensureTokensCapacity(self: *Tokenizer) !void {
    try self.tokens.ensureTotalCapacityPrecise(self.allocator, self.buffer.len / 3);
}

inline fn index(self: *Tokenizer) u32 {
    return self.position;
}

inline fn advance(self: *Tokenizer) void {
    self.position += 1;
}

inline fn advanceGetIndex(self: *Tokenizer) u32 {
    self.position += 1;
    return self.position - 1;
}

fn advanceOsNewlineGetIndex(self: *Tokenizer) u32 {
    std.debug.assert(!self.isAtEnd());
    std.debug.assert(isNewlineStartChar(self.peek()));

    var to_advance: u32 = 1;
    if (self.peek() == '\r' and !self.isNextAtEnd() and self.peekNext() == '\n') {
        to_advance = 2;
    }

    self.position += to_advance;
    return self.position - to_advance;
}

// TODO: should it assert is not at end? or smth to simplify usage? maybe it should return \0 in that case?
inline fn peek(self: *Tokenizer) u8 {
    return self.buffer[self.position];
}

inline fn peekNext(self: *Tokenizer) u8 {
    return self.buffer[self.position + 1];
}

inline fn isAtEnd(self: *Tokenizer) bool {
    return self.position >= self.buffer.len;
}

inline fn isNextAtEnd(self: *Tokenizer) bool {
    return self.position + 1 >= self.buffer.len;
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

inline fn isHexadecimalDigitChar(char: u8) bool {
    return switch (char) {
        '0'...'9' => true,
        'a'...'f' => true,
        'A'...'F' => true,
        else => false,
    };
}

fn charToken(self: *Tokenizer) Token {
    const kind = Token.getCorrespondingKind(self.peek());
    const start = self.advanceGetIndex();
    return .{ .kind = kind, .start = start, .end = self.index() };
}

fn charEqualsToken(self: *Tokenizer) Token {
    const char = self.peek();
    const start = self.advanceGetIndex();
    if (!self.isAtEnd() and self.peek() == '=') {
        const kind = Token.getCorrespondingKindEquals(char);
        self.advance();
        return .{ .kind = kind, .start = start, .end = self.index() };
    }
    const kind = Token.getCorrespondingKind(char);
    return .{ .kind = kind, .start = start, .end = self.index() };
}

fn whitespaceToken(self: *Tokenizer) Token {
    const start = self.advanceGetIndex();
    return .{ .kind = .Whitespace, .start = start, .end = self.index() };
}

fn identifierToken(self: *Tokenizer) Token {
    const start = self.index();
    while (!self.isAtEnd() and isIdentifierChar(self.peek())) {
        self.advance();
    }
    const word = self.buffer[start..self.index()];
    const kind = Token.keywords.get(word) orelse .Identifier;
    return .{ .kind = kind, .start = start, .end = self.index() };
}

fn underscoreToken(self: *Tokenizer) Token {
    if (self.isNextAtEnd() or !isIdentifierChar(self.peekNext())) {
        const start = self.advanceGetIndex();
        return .{ .kind = .Underscore, .start = start, .end = self.index() };
    }
    return self.identifierToken();
}

fn newlineToken(self: *Tokenizer) Token {
    const start = self.advanceOsNewlineGetIndex();
    return .{ .kind = .Newline, .start = start, .end = self.index() };
}

fn slashToken(self: *Tokenizer) Token {
    const start = self.advanceGetIndex();
    var kind: Token.Kind = .Slash;
    if (!self.isAtEnd()) {
        switch (self.peek()) {
            '/' => {
                self.advance();
                if (!self.isAtEnd()) {
                    switch (self.peek()) {
                        '!' => kind = .TopLevelDocComment,
                        '/' => kind = .DocComment,
                        else => kind = .Comment,
                    }
                } else {
                    kind = .Comment;
                }
                while (!self.isAtEnd() and !isNewlineStartChar(self.peek())) {
                    self.advance();
                }
            },
            '=' => {
                self.advance();
                kind = .SlashEquals;
            },
            else => {},
        }
    }
    return .{ .kind = kind, .start = start, .end = self.index() };
}

// TODO: modularize more, add hex floating
fn numberLiteralToken(self: *Tokenizer) Token {
    var previous: u8 = self.peek();
    previous = previous;
    const start = self.advanceGetIndex();

    if (previous == '0' and !self.isAtEnd()) {
        const matched: ?void = switch (self.peek()) {
            'b', 'B' => self.advanceToEndOfNumber(isBinaryDigitChar),
            'o', 'O' => self.advanceToEndOfNumber(isOctalDigitChar),
            'x', 'X' => self.advanceToEndOfNumber(isHexadecimalDigitChar),
            else => null,
        };
        if (matched != null) {
            return .{ .kind = .IntegerLiteral, .start = start, .end = self.index() };
        }
    }

    // self.advanceToEndOfNumber(isDecimalDigitChar);
    // . e -
    // if (!self.isAtEnd() and self.peek() == 'e') {
    //     self.advance();
    //     self.advanceToEndOfNumber(isDecimalDigitChar);
    //     return .{ .kind = .IntScientificLiteral, .start = start, .end = self.index() };
    // } else if (self.peek() == '-' or self.peek() == '.') {
    //     self.advance();
    //     self.advanceToEndOfNumber(isDecimalDigitChar);
    //     return .{ .kind = .FloatScientificLiteral, .start = start, .end = self.index() };
    // } else {
    //     return .{ .kind = .IntegerLiteral, .start = start, .end = self.index() };
    // }

    var has_dot = false;
    var has_e = false;
    var has_minus = false;
    while (!self.isAtEnd()) {
        const char = self.peek();
        switch (char) {
            '0'...'9' => {},
            '_' => {
                if (self.isNextAtEnd()) break;
                const next = self.peekNext();
                if (previous == '_' or next == '_' or previous == 'e' or previous == 'E' or previous == '-' or next == '-') break;
                if (!isDecimalDigitChar(next)) break;
            },
            '.' => {
                if (has_dot or has_e or self.isNextAtEnd()) break;
                if (!isDecimalDigitChar(self.peekNext())) break;
                has_dot = true;
            },
            'e', 'E' => {
                if (has_e or self.isNextAtEnd()) break;
                const next = self.peekNext();
                if (!isDecimalDigitChar(next) and next != '-') break;
                has_e = true;
            },
            '-' => {
                if (has_minus or !has_e or self.isNextAtEnd()) break;
                if (!isDecimalDigitChar(self.peekNext())) break;
                has_minus = true;
            },
            else => break,
        }
        previous = char;
        self.advance();
    }
    const kind: Token.Kind = switch (has_e) {
        false => if (has_dot) .FloatLiteral else .IntegerLiteral,
        true => if (has_minus or has_dot) .FloatScientificLiteral else .IntegerScientificLiteral,
    };

    return .{ .kind = kind, .start = start, .end = self.index() };
}

fn advanceToEndOfNumber(self: *Tokenizer, comptime isDigit: fn (u8) callconv(.@"inline") bool) void {
    if (self.isNextAtEnd() or !isDigit(self.peekNext())) {
        return;
    }

    var previous = self.peek();
    self.advance();

    while (!self.isAtEnd()) {
        const char = self.peek();

        if (isDigit(char)) {
            // Valid digit, comment so zig fmt doesn't colapse is on a one line with the next else if
        } else if (char == '_') {
            if (self.isNextAtEnd()) break;
            const next = self.peekNext();
            if (previous == '_' or next == '_') break;
            if (!isDigit(next)) break;
        } else {
            break;
        }

        previous = char;
        self.advance();
    }
}

fn invalidByte(self: *Tokenizer) Token {
    const start = self.advanceGetIndex();
    return .{ .kind = .InvalidByte, .start = start, .end = self.index() };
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
    try testTokenize("//\x00", &.{.Comment});
    try testTokenize("// \x00\n", &.{.Comment});
    try testTokenize("///\x00\n", &.{.DocComment});
    try testTokenize("/// \x00\n", &.{.DocComment});
    try testTokenize("//!\x00\n", &.{.TopLevelDocComment});
    try testTokenize("//! \x00\n", &.{.TopLevelDocComment});
}

test "Comment" {
    try testTokenize("//", &.{.Comment});
    try testTokenize("// /", &.{.Comment});
    try testTokenize("// //", &.{.Comment});
    try testTokenize("// 113 * 445", &.{.Comment});
    try testTokenize("// comment", &.{.Comment});
    try testTokenize("//\x12\xa0", &.{.Comment});
    try testTokenize("//\x22\x92\x1b\xfa", &.{.Comment});
    try testTokenize(
        \\// comment
        \\ endofcommment
    , &.{ .Comment, .Identifier });
}

test "DocComment" {
    try testTokenize("///", &.{.DocComment});
    try testTokenize("/// /", &.{.DocComment});
    try testTokenize("////", &.{.DocComment});
    try testTokenize("/// 113 * 445", &.{.DocComment});
    try testTokenize("/// comment", &.{.DocComment});
    try testTokenize("///\x12\xa0", &.{.DocComment});
    try testTokenize("///\xff\x9a\x8b\xda", &.{.DocComment});
    try testTokenize(
        \\/// comment
        \\ endofdoccommment
    , &.{ .DocComment, .Identifier });
}

test "TopLevelDocComment" {
    try testTokenize("//!", &.{.TopLevelDocComment});
    try testTokenize("//! !", &.{.TopLevelDocComment});
    try testTokenize("//!!", &.{.TopLevelDocComment});
    try testTokenize("//! /", &.{.TopLevelDocComment});
    try testTokenize("//! //", &.{.TopLevelDocComment});
    try testTokenize("//! 113 * 445", &.{.TopLevelDocComment});
    try testTokenize("//! comment", &.{.TopLevelDocComment});
    try testTokenize("//!\x12\xa0", &.{.TopLevelDocComment});
    try testTokenize("//!\xff\x9a\x8b\xda", &.{.TopLevelDocComment});
    try testTokenize(
        \\//! comment
        \\ endoftopleveldoccommment
    , &.{ .TopLevelDocComment, .Identifier });
}

test "Keywords" {
    try testTokenize(
        \\pub const var
        \\fn pub and 
        \\or not fn 
        \\return const var
        \\true false false 
        \\pub
    ,
        &.{
            .Pub,         .Const,       .Var,
            .Fn,          .Pub,         .And,
            .Or,          .Not,         .Fn,
            .Return,      .Const,       .Var,
            .BoolLiteral, .BoolLiteral, .BoolLiteral,
            .Pub,
        },
    );

    try testTokenize(
        "pub const var",
        &.{ .Pub, .Const, .Var },
    );

    try testTokenize(
        "  fn       pub    and ",
        &.{ .Fn, .Pub, .And },
    );
}

test "Integer Base 10 Literal" {
    try testTokenize("0", &.{.IntegerLiteral});
    try testTokenize("1", &.{.IntegerLiteral});
    try testTokenize("2", &.{.IntegerLiteral});
    try testTokenize("3", &.{.IntegerLiteral});
    try testTokenize("4", &.{.IntegerLiteral});
    try testTokenize("5", &.{.IntegerLiteral});
    try testTokenize("6", &.{.IntegerLiteral});
    try testTokenize("7", &.{.IntegerLiteral});
    try testTokenize("8", &.{.IntegerLiteral});
    try testTokenize("9", &.{.IntegerLiteral});
    try testTokenize("1234567890", &.{.IntegerLiteral});
    try testTokenize("0123456789", &.{.IntegerLiteral});

    try testTokenize("0001", &.{.IntegerLiteral});
    try testTokenize("000_1", &.{.IntegerLiteral});
    try testTokenize("123_456_789_0", &.{.IntegerLiteral});
    try testTokenize("0_123_456_789", &.{.IntegerLiteral});
    try testTokenize("0_1", &.{.IntegerLiteral});
    try testTokenize("1_2_3_4_5_6_7_8_9_0", &.{.IntegerLiteral});
    try testTokenize("0_1_2_3_4_5_6_7_8_9", &.{.IntegerLiteral});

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

    try testTokenize("0_", &.{ .IntegerLiteral, .Underscore });
    try testTokenize("1_", &.{ .IntegerLiteral, .Underscore });
    try testTokenize("0_0_", &.{ .IntegerLiteral, .Underscore });
    try testTokenize("0__0", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0_0a", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0_0_l", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0_0_z_00", &.{ .IntegerLiteral, .Identifier });
}

test "Integer Base 10 Scientific Literal" {
    try testTokenize("0e0", &.{.IntegerScientificLiteral});
    try testTokenize("1e0", &.{.IntegerScientificLiteral});
    try testTokenize("0e1", &.{.IntegerScientificLiteral});
    try testTokenize("1e100", &.{.IntegerScientificLiteral});
    try testTokenize("100e1", &.{.IntegerScientificLiteral});

    try testTokenize("0e0", &.{.IntegerScientificLiteral});
    try testTokenize("1e1", &.{.IntegerScientificLiteral});
    try testTokenize("2e2", &.{.IntegerScientificLiteral});
    try testTokenize("3e3", &.{.IntegerScientificLiteral});
    try testTokenize("4e4", &.{.IntegerScientificLiteral});
    try testTokenize("5e5", &.{.IntegerScientificLiteral});
    try testTokenize("6e6", &.{.IntegerScientificLiteral});
    try testTokenize("7e7", &.{.IntegerScientificLiteral});
    try testTokenize("8e8", &.{.IntegerScientificLiteral});
    try testTokenize("9e9", &.{.IntegerScientificLiteral});

    try testTokenize("1e2", &.{.IntegerScientificLiteral});
    try testTokenize("1e10", &.{.IntegerScientificLiteral});
    try testTokenize("3e10", &.{.IntegerScientificLiteral});

    try testTokenize("12345e67890", &.{.IntegerScientificLiteral});
    try testTokenize("01234e56789", &.{.IntegerScientificLiteral});

    try testTokenize("1e", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("2e", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("3e", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("4e", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("5e", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("6e", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("7e", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("8e", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("9e", &.{ .IntegerLiteral, .Identifier });

    try testTokenize("00e01", &.{.IntegerScientificLiteral});
    try testTokenize("00e0_1", &.{.IntegerScientificLiteral});
    try testTokenize("123_4e56_789_0", &.{.IntegerScientificLiteral});
    try testTokenize("0_123_45e6_789", &.{.IntegerScientificLiteral});
    try testTokenize("0_1e0_1", &.{.IntegerScientificLiteral});
    try testTokenize("1_2_3_4_4e5_6_7_8_9_0", &.{.IntegerScientificLiteral});
    try testTokenize("0_1_2_3_4_5e5_6_7_8_9", &.{.IntegerScientificLiteral});
}

test "Integer Base 2 Literal" {
    try testTokenize("0b0", &.{.IntegerLiteral});
    try testTokenize("0b1", &.{.IntegerLiteral});
    try testTokenize("0B0", &.{.IntegerLiteral});
    try testTokenize("0B1", &.{.IntegerLiteral});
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
    try testTokenize("0b1_", &.{ .IntegerLiteral, .Underscore });
    try testTokenize("0b1__0", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0b1_0_", &.{ .IntegerLiteral, .Underscore });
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
    try testTokenize("0O0", &.{.IntegerLiteral});
    try testTokenize("0O1", &.{.IntegerLiteral});
    try testTokenize("0O2", &.{.IntegerLiteral});
    try testTokenize("0O3", &.{.IntegerLiteral});
    try testTokenize("0O4", &.{.IntegerLiteral});
    try testTokenize("0O5", &.{.IntegerLiteral});
    try testTokenize("0O6", &.{.IntegerLiteral});
    try testTokenize("0O7", &.{.IntegerLiteral});
    try testTokenize("0o01234567", &.{.IntegerLiteral});
    try testTokenize("0o76543210", &.{.IntegerLiteral});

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
    try testTokenize("0o7_", &.{ .IntegerLiteral, .Underscore });
    try testTokenize("0o7__0", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0o7_0_", &.{ .IntegerLiteral, .Underscore });
    try testTokenize("0o7e", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0o7p", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0o7e0", &.{ .IntegerLiteral, .Identifier });
    try testTokenize("0o7p0", &.{ .IntegerLiteral, .Identifier });
}

// TODO:
test "Integer Base 16 Literal" {
    //     try testTokenize("0x0", &.{.number_literal});
    //     try testTokenize("0x1", &.{.number_literal});
    //     try testTokenize("0x2", &.{.number_literal});
    //     try testTokenize("0x3", &.{.number_literal});
    //     try testTokenize("0x4", &.{.number_literal});
    //     try testTokenize("0x5", &.{.number_literal});
    //     try testTokenize("0x6", &.{.number_literal});
    //     try testTokenize("0x7", &.{.number_literal});
    //     try testTokenize("0x8", &.{.number_literal});
    //     try testTokenize("0x9", &.{.number_literal});
    //     try testTokenize("0xa", &.{.number_literal});
    //     try testTokenize("0xb", &.{.number_literal});
    //     try testTokenize("0xc", &.{.number_literal});
    //     try testTokenize("0xd", &.{.number_literal});
    //     try testTokenize("0xe", &.{.number_literal});
    //     try testTokenize("0xf", &.{.number_literal});
    //     try testTokenize("0xA", &.{.number_literal});
    //     try testTokenize("0xB", &.{.number_literal});
    //     try testTokenize("0xC", &.{.number_literal});
    //     try testTokenize("0xD", &.{.number_literal});
    //     try testTokenize("0xE", &.{.number_literal});
    //     try testTokenize("0xF", &.{.number_literal});
    //     try testTokenize("0x0z", &.{.number_literal});
    //     try testTokenize("0xz", &.{.number_literal});
    //
    //     try testTokenize("0x0123456789ABCDEF", &.{.number_literal});
    //     try testTokenize("0x0123_4567_89AB_CDEF", &.{.number_literal});
    //     try testTokenize("0x01_23_45_67_89AB_CDE_F", &.{.number_literal});
    //     try testTokenize("0x0_1_2_3_4_5_6_7_8_9_A_B_C_D_E_F", &.{.number_literal});
    //
    //     try testTokenize("0X0", &.{.number_literal});
    //     try testTokenize("0x_", &.{.number_literal});
    //     try testTokenize("0x_1", &.{.number_literal});
    //     try testTokenize("0x1_", &.{.number_literal});
    //     try testTokenize("0x0__1", &.{.number_literal});
    //     try testTokenize("0x0_1_", &.{.number_literal});
    //     try testTokenize("0x_,", &.{ .number_literal, .comma });
    //
    //     try testTokenize("0x1.0", &.{.number_literal});
    //     try testTokenize("0xF.0", &.{.number_literal});
    //     try testTokenize("0xF.F", &.{.number_literal});
    //     try testTokenize("0xF.Fp0", &.{.number_literal});
    //     try testTokenize("0xF.FP0", &.{.number_literal});
    //     try testTokenize("0x1p0", &.{.number_literal});
    //     try testTokenize("0xfp0", &.{.number_literal});
    //     try testTokenize("0x1.0+0xF.0", &.{ .number_literal, .plus, .number_literal });
    //
    //     try testTokenize("0x1.", &.{ .number_literal, .period });
    //     try testTokenize("0xF.", &.{ .number_literal, .period });
    //     try testTokenize("0x1.+0xF.", &.{ .number_literal, .period, .plus, .number_literal, .period });
}

// TODO:
test "Float Base 10 Literal" {
    try testTokenize("1123.1232941232456190123023487", &.{
        .FloatLiteral,
    });

    try testTokenize("1212331.284376", &.{
        .FloatLiteral,
    });
    // try testTokenize("0.0", &.{.FloatLiteral});
    // try testTokenize("1.0", &.{.FloatLiteral});
    // try testTokenize("10.0", &.{.FloatLiteral});
    // try testTokenize("1.0e100", &.{.FloatScientificLiteral});
    // try testTokenize("1.0e-100", &.{.FloatScientificLiteral});
    // try testTokenize("1_0_0_0.0_0_0_0_0_1e1_0_0_0", &.{.FloatScientificLiteral});
}

// TODO:
test "Float Base 10 Scientific Literal" {
    try testTokenize("1123.1232941232456190123023487e-1324", &.{
        .FloatScientificLiteral,
    });

    try testTokenize("1212331284376e-1920", &.{
        .FloatScientificLiteral,
    });

    //
    // try testTokenize("1.0e1f0", &.{
    //     .FloatScientificLiteral,
    // });
    // try testTokenize("1.0p100", &.{.IntDecimalLiteral});
    // try testTokenize("1.0p-100", &.{.IntDecimalLiteral});
    // try testTokenize("1.0p1f0", &.{.IntDecimalLiteral});
    // try testTokenize("1.0_,", &.{.IntDecimalLiteral});
    // try testTokenize("1_.0", &.{.IntDecimalLiteral});
    // try testTokenize("1._", &.{.IntDecimalLiteral});
    // try testTokenize("1.a", &.{.IntDecimalLiteral});
    // try testTokenize("1.z", &.{.IntDecimalLiteral});
    // try testTokenize("1._0", &.{.IntDecimalLiteral});
    // try testTokenize("1.+", &.{ .IntDecimalLiteral, .Plus });
    // try testTokenize("1._+", &.{ .IntDecimalLiteral, .Plus });
    // try testTokenize("1._e", &.{.IntDecimalLiteral});
    // try testTokenize("1.0e", &.{.IntDecimalLiteral});
    // try testTokenize("1.0e,", &.{ .IntDecimalLiteral, .Comma });
    // try testTokenize("1.0e_", &.{.IntDecimalLiteral});
    // try testTokenize("1.0e+_", &.{.IntDecimalLiteral});
    // try testTokenize("1.0e-_", &.{.IntDecimalLiteral});
    // try testTokenize("1.0e0_+", &.{ .IntDecimalLiteral, .Plus });
}

// TODO:
test "Float Base16 Scientific Literal" {
    //     try testTokenize("0xff.p10", &.{.number_literal});
    //
    //     try testTokenize("0x0123456.789ABCDEF", &.{.number_literal});
    //     try testTokenize("0x0_123_456.789_ABC_DEF", &.{.number_literal});
    //     try testTokenize("0x0_1_2_3_4_5_6.7_8_9_A_B_C_D_E_F", &.{.number_literal});
    //     try testTokenize("0x0p0", &.{.number_literal});
    //     try testTokenize("0x0.0p0", &.{.number_literal});
    //     try testTokenize("0xff.ffp10", &.{.number_literal});
    //     try testTokenize("0xff.ffP10", &.{.number_literal});
    //     try testTokenize("0xffp10", &.{.number_literal});
    //     try testTokenize("0xff_ff.ff_ffp1_0_0_0", &.{.number_literal});
    //     try testTokenize("0xf_f_f_f.f_f_f_fp+1_000", &.{.number_literal});
    //     try testTokenize("0xf_f_f_f.f_f_f_fp-1_00_0", &.{.number_literal});
    //
    //     try testTokenize("0x1e", &.{.number_literal});
    //     try testTokenize("0x1e0", &.{.number_literal});
    //     try testTokenize("0x1p", &.{.number_literal});
    //     try testTokenize("0xfp0z1", &.{.number_literal});
    //     try testTokenize("0xff.ffpff", &.{.number_literal});
    //     try testTokenize("0x0.p", &.{.number_literal});
    //     try testTokenize("0x0.z", &.{.number_literal});
    //     try testTokenize("0x0._", &.{.number_literal});
    //     try testTokenize("0x0_.0", &.{.number_literal});
    //     try testTokenize("0x0_.0.0", &.{ .number_literal, .period, .number_literal });
    //     try testTokenize("0x0._0", &.{.number_literal});
    //     try testTokenize("0x0.0_", &.{.number_literal});
    //     try testTokenize("0x0_p0", &.{.number_literal});
    //     try testTokenize("0x0_.p0", &.{.number_literal});
    //     try testTokenize("0x0._p0", &.{.number_literal});
    //     try testTokenize("0x0.0_p0", &.{.number_literal});
    //     try testTokenize("0x0._0p0", &.{.number_literal});
    //     try testTokenize("0x0.0p_0", &.{.number_literal});
    //     try testTokenize("0x0.0p+_0", &.{.number_literal});
    //     try testTokenize("0x0.0p-_0", &.{.number_literal});
    //     try testTokenize("0x0.0p0_", &.{.number_literal});

}

test "Operators and Operator Keywords" {
    try testTokenize("+", &.{.Plus});
    try testTokenize("+=", &.{.PlusEquals});

    try testTokenize("-", &.{.Minus});
    try testTokenize("-=", &.{.MinusEquals});

    try testTokenize("*", &.{.Star});
    try testTokenize("*=", &.{.StarEquals});

    try testTokenize("/", &.{.Slash});
    try testTokenize("/=", &.{.SlashEquals});

    try testTokenize("%", &.{.Percent});
    try testTokenize("%=", &.{.PercentEquals});

    try testTokenize(":", &.{.Colon});
    try testTokenize(":=", &.{.ColonEquals});

    try testTokenize(">", &.{.GraterThan});
    try testTokenize(">=", &.{.GraterEqualsThan});

    try testTokenize("<", &.{.LesserThan});
    try testTokenize("<=", &.{.LesserEqualsThan});

    try testTokenize("=", &.{.Equals});
    try testTokenize("==", &.{.DoubleEquals});
    try testTokenize("!=", &.{.BangEquals});

    try testTokenize("and", &.{.And});
    try testTokenize("not", &.{.Not});
    try testTokenize("or", &.{.Or});
    try testTokenize("^", &.{.Xor});
}

fn testTokenize(buffer: []const u8, expected_kinds: []const Token.Kind) !void {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    var tokenizer = Tokenizer.init(allocator, buffer);
    tokenizer.tokenize() catch unreachable;
    const tokens = tokenizer.tokens;

    const eof_token = tokens.items[tokens.items.len - 1];
    try std.testing.expect(eof_token.kind == .Eof);
    try std.testing.expect(eof_token.start == buffer.len);
    try std.testing.expect(eof_token.end == buffer.len);

    if (expected_kinds.len != tokens.items.len - 1) {
        std.debug.print("\nExpected kinds({}): \n", .{expected_kinds.len});
        for (expected_kinds) |expected_kind| {
            std.debug.print("    {any}\n", .{expected_kind});
        }
        std.debug.print("\nTokenized kinds({}): \n", .{tokens.items.len});
        for (tokens.items) |token| {
            std.debug.print("    {any}\n", .{token.kind});
        }
        std.debug.print("\n", .{});
    }
    try std.testing.expectEqual(expected_kinds.len, tokens.items.len - 1);

    for (0.., expected_kinds, tokens.items[0 .. tokens.items.len - 1]) |i, expected_kind, token| {
        std.testing.expectEqual(expected_kind, token.kind) catch |err| {
            std.debug.print("for kind index {}\n", .{i});
            return err;
        };
    }

    const previous_token = tokens.items[0];
    for (tokens.items[1..]) |token| {
        std.testing.expect(previous_token.end <= token.start) catch |err| {
            std.debug.print("previous_token.end = {} !< token.start = {}\n", .{ previous_token.end, token.start });
            return err;
        };
    }
}
